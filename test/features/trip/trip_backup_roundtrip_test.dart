// g. 備份 → 還原一輪後，旅程、地點、花費的筆數與內容逐筆一致
//
// 以正式的 BackupRepositoryImpl.createBackup 產生 ZIP（假的上傳目標），
// 再以 BackupRestorer 還原到另一個資料庫（假的下載來源），比對原始資料列與 entity。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/utils/photo_path_resolver.dart';
import 'package:travel_mark/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:travel_mark/features/backup/data/restore/backup_restorer.dart';
import 'package:travel_mark/features/backup/domain/entities/backup_file_entity.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_local_datasource_impl.dart';
import 'package:travel_mark/features/marker/data/repositories/marker_repository_impl.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';

class _CaptureUpload implements BackupUploadTarget {
  List<int>? bytes;

  @override
  Future<String> prepareFolder() async => 'folder';

  @override
  Future<BackupFileEntity> upload(
    String folderId,
    String zipPath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    bytes = File(zipPath).readAsBytesSync();
    return BackupFileEntity(
        id: 'id', name: fileName, sizeBytes: bytes!.length, createdTime: DateTime(2026));
  }

  @override
  Future<void> pruneOldBackups(String folderId) async {}
}

class _BytesDownload implements BackupDownloadSource {
  _BytesDownload(this.bytes);
  final List<int> bytes;

  @override
  Future<void> download(String fileId, String destPath) =>
      File(destPath).writeAsBytes(bytes, flush: true);
}

void main() {
  late Directory root;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    root = Directory.systemTemp.createTempSync('travel_mark_trip_roundtrip_');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  Directory dir(String name) =>
      Directory(p.join(root.path, name))..createSync(recursive: true);

  Future<List<Map<String, Object?>>> rows(Database db, String table) =>
      db.query(table, orderBy: 'id');

  test('g. 備份 → 還原後，trips / trip_stops / trip_expenses 逐筆一致', () async {
    // ── 來源裝置：標記 + 兩趟旅程，涵蓋各種欄位與狀態 ─────────────────────
    final source = DatabaseHelper.forPath(
        p.join(root.path, 'source', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final sourceDb = await source.database;
    for (var i = 0; i < 3; i++) {
      await sourceDb.insert('markers', {
        'id': 'm$i',
        'title': '標記 $i',
        'country': 'Japan',
        'created_at': DateTime(2024, 1, 1 + i).millisecondsSinceEpoch,
        'latitude': 35.0 + i,
        'longitude': 139.0 + i,
        'rating': 4,
        'category': 'food',
      });
    }
    final repo = TripRepositoryImpl(TripLocalDatasourceImpl(source));
    final markers =
        await MarkerRepositoryImpl(MarkerLocalDatasourceImpl(source))
            .getAllMarkers();

    await repo.createTrip(TripEntity(
      id: 'tokyo',
      name: '東京五日遊',
      country: 'Japan',
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 5),
      budget: 80000.5,
      currency: 'JPY',
      status: TripStatus.ongoing,
      note: '第一次自由行',
      createdAt: DateTime(2026, 11, 1, 9, 0, 0, 1, 2),
      updatedAt: DateTime(2026, 11, 2, 9),
    ));
    await repo.createTrip(TripEntity(
      id: 'seoul',
      name: '首爾',
      startDate: DateTime(2027, 3, 1),
      endDate: DateTime(2027, 3, 1),
      createdAt: DateTime(2026, 11, 3),
      updatedAt: DateTime(2026, 11, 3),
    ));
    await repo.addStopsFromMarkers('tokyo', 0, markers);
    final manual = await repo.addStop(TripStopEntity(
      id: 'manual',
      tripId: 'tokyo',
      dayIndex: 1,
      plannedTime: '14:00',
      name: '晴空塔',
      latitude: 35.71,
      longitude: 139.81,
      budget: 3100,
      note: '下午去',
    ));
    await repo.updateStop(manual.copyWith(
      status: StopStatus.arrived,
      arrivedAt: DateTime(2026, 12, 2, 14, 5),
      arrivalSource: ArrivalSource.auto,
      markerId: 'm0',
    ));
    await repo.addStop(TripStopEntity(
        id: 'skip',
        tripId: 'seoul',
        dayIndex: 0,
        name: '景福宮',
        latitude: 37.57,
        longitude: 126.97,
        status: StopStatus.skipped));
    await repo.addExpense(TripExpenseEntity(
        id: 'e1',
        tripId: 'tokyo',
        stopId: 'manual',
        amount: 3100,
        category: 'ticket',
        note: '門票',
        spentAt: DateTime(2026, 12, 2, 14, 10)));
    await repo.addExpense(TripExpenseEntity(
        id: 'e2',
        tripId: 'tokyo',
        amount: 980.25,
        spentAt: DateTime(2026, 12, 1, 12)));
    await repo.addExpense(TripExpenseEntity(
        id: 'e3', tripId: 'seoul', amount: 15000, spentAt: DateTime(2027, 3, 1)));

    final expected = {
      for (final t in ['trips', 'trip_stops', 'trip_expenses'])
        t: await rows(sourceDb, t),
    };
    final expectedStops = await repo.getStopsByTrip('tokyo');
    final expectedExpenses = await repo.getExpensesByTrip('tokyo');
    expect(expected['trips'], hasLength(2));
    expect(expected['trip_stops'], hasLength(5));
    expect(expected['trip_expenses'], hasLength(3));

    // ── 備份 ──────────────────────────────────────────────────────────────
    final upload = _CaptureUpload();
    await BackupRepositoryImpl(
      databaseHelper: source,
      uploadTargetFactory: () => upload,
      temporaryDirectory: () async => dir('source_tmp'),
      documentsDirectory: () async => dir('source_docs'),
      downloadsDirectory: () async => dir('source_downloads'),
      appVersion: () async => '1.5.1+16',
      // 1.9.0：地圖標記樣式隨備份帶走
      backupSettings: () async => {'map_marker_style': 'scroll'},
    ).createBackup();
    await source.closeDatabase();

    // ── 目標裝置：原本有另一趟旅程，還原後應完全被取代 ──────────────────
    final target = DatabaseHelper.forPath(
        p.join(root.path, 'target', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final targetRepo = TripRepositoryImpl(TripLocalDatasourceImpl(target));
    await targetRepo.createTrip(TripEntity(
        id: 'old-trip',
        name: '舊旅程',
        startDate: DateTime(2025, 1, 1),
        endDate: DateTime(2025, 1, 2),
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025)));

    final targetDocs = dir('target_docs');
    PhotoPathResolver.initForTest(p.join(targetDocs.path, 'photos'));
    final restorer = BackupRestorer(
      database: target,
      temporaryDirectory: () async => dir('target_tmp'),
      documentsDirectory: () async => targetDocs,
      downloadSource: _BytesDownload(upload.bytes!),
    );
    final prepared = await restorer.prepare('backup');
    expect(prepared.backupTripCount, 2);
    expect(prepared.currentTripCount, 1);
    // manifest 的設定一併讀出，還原後由 BackupNotifier 套用
    expect(prepared.settings, {'map_marker_style': 'scroll'});
    await restorer.apply(prepared);

    // ── 比對：原始資料列逐筆逐欄一致 ──────────────────────────────────────
    final targetDb = await target.database;
    for (final t in ['trips', 'trip_stops', 'trip_expenses']) {
      expect(await rows(targetDb, t), equals(expected[t]), reason: t);
    }
    // entity 層也一致（含 marker 關聯：m0 一併還原，所以關聯仍在）
    expect(await targetRepo.getStopsByTrip('tokyo'), equals(expectedStops));
    expect(await targetRepo.getExpensesByTrip('tokyo'), equals(expectedExpenses));
    expect((await targetRepo.getStopsByTrip('tokyo'))
        .singleWhere((s) => s.id == 'manual')
        .markerId, 'm0');
    expect(await targetRepo.getTripById('old-trip'), isNull);

    await target.closeDatabase();
  });

  test('i. 自動 / 手動已到達的地點（含 marker_id、arrived_at）還原後逐欄一致', () async {
    final source = DatabaseHelper.forPath(
        p.join(root.path, 'source', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final sourceDb = await source.database;
    await sourceDb.insert('markers', {
      'id': 'm0',
      'title': '早餐',
      'country': 'Taiwan',
      'created_at': DateTime(2026, 12, 1, 8, 30).millisecondsSinceEpoch,
      'latitude': 24.75,
      'longitude': 121.75,
      'rating': 4,
      'category': 'food',
    });
    final repo = TripRepositoryImpl(TripLocalDatasourceImpl(source),
        clock: () => DateTime(2026, 12, 1, 15, 45, 30, 123, 456));
    await repo.createTrip(TripEntity(
      id: 't',
      name: '宜蘭',
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 2),
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    ));
    for (final id in ['auto', 'manual', 'skip', 'todo']) {
      await repo.addStop(TripStopEntity(
          id: id,
          tripId: 't',
          dayIndex: 0,
          name: '地點 $id',
          latitude: 24.75,
          longitude: 121.75));
    }
    // 以正式的寫入方法產生各種狀態
    await repo.markStopArrived(
        'auto', 'm0', DateTime(2026, 12, 1, 8, 30, 0, 7, 8), ArrivalSource.auto);
    await repo.setStopStatus('manual', StopStatus.arrived);
    await repo.setStopStatus('skip', StopStatus.skipped);

    final expectedRows = await rows(sourceDb, 'trip_stops');
    final expectedStops = await repo.getStopsByTrip('t');
    final auto = expectedStops.singleWhere((s) => s.id == 'auto');
    expect(auto.markerId, 'm0');
    expect(auto.arrivedAt, DateTime(2026, 12, 1, 8, 30, 0, 7, 8));
    expect(auto.arrivalSource, ArrivalSource.auto);

    // ── 備份 → 還原到另一個資料庫 ────────────────────────────────────────
    final upload = _CaptureUpload();
    await BackupRepositoryImpl(
      databaseHelper: source,
      uploadTargetFactory: () => upload,
      temporaryDirectory: () async => dir('source_tmp'),
      documentsDirectory: () async => dir('source_docs'),
      downloadsDirectory: () async => dir('source_downloads'),
      appVersion: () async => '1.5.1+16',
    ).createBackup();
    await source.closeDatabase();

    final target = DatabaseHelper.forPath(
        p.join(root.path, 'target', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final targetDocs = dir('target_docs');
    PhotoPathResolver.initForTest(p.join(targetDocs.path, 'photos'));
    final restorer = BackupRestorer(
      database: target,
      temporaryDirectory: () async => dir('target_tmp'),
      documentsDirectory: () async => targetDocs,
      downloadSource: _BytesDownload(upload.bytes!),
    );
    await restorer.apply(await restorer.prepare('backup'));

    // ── 比對：資料列逐欄一致、entity 一致 ────────────────────────────────
    final targetDb = await target.database;
    expect(await rows(targetDb, 'trip_stops'), equals(expectedRows));
    final restored =
        await TripRepositoryImpl(TripLocalDatasourceImpl(target)).getStopsByTrip('t');
    expect(restored, equals(expectedStops));
    final restoredAuto = restored.singleWhere((s) => s.id == 'auto');
    expect(restoredAuto.markerId, 'm0', reason: '標記一併還原，關聯仍在');
    expect(restoredAuto.arrivedAt, DateTime(2026, 12, 1, 8, 30, 0, 7, 8));
    final restoredManual = restored.singleWhere((s) => s.id == 'manual');
    expect(restoredManual.arrivalSource, ArrivalSource.manual);
    expect(restoredManual.arrivedAt, DateTime(2026, 12, 1, 15, 45, 30, 123, 456));

    await target.closeDatabase();
  });

  test('j. 跨天移動、重排、刪除後備份還原：各天順序連續、狀態與標記關聯不變', () async {
    final source = DatabaseHelper.forPath(
        p.join(root.path, 'source', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final sourceDb = await source.database;
    await sourceDb.insert('markers', {
      'id': 'm0',
      'title': '早餐',
      'country': 'Taiwan',
      'created_at': DateTime(2026, 12, 1, 8, 30).millisecondsSinceEpoch,
      'latitude': 24.75,
      'longitude': 121.75,
      'rating': 4,
    });
    final repo = TripRepositoryImpl(TripLocalDatasourceImpl(source),
        clock: () => DateTime(2026, 12, 1, 15, 45, 30, 123, 456));
    await repo.createTrip(TripEntity(
      id: 't',
      name: '宜蘭',
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 3),
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    ));
    for (final (id, d) in [('a', 0), ('b', 0), ('c', 0), ('x', 1), ('y', 1)]) {
      await repo.addStop(TripStopEntity(
          id: id,
          tripId: 't',
          dayIndex: d,
          name: '地點 $id',
          latitude: 24.75,
          longitude: 121.75));
    }
    await repo.markStopArrived(
        'b', 'm0', DateTime(2026, 12, 1, 8, 30, 0, 7, 8), ArrivalSource.auto);
    await repo.setStopStatus('c', StopStatus.skipped);
    // b（已到達）移到 Day 2、Day 2 重排、刪除 a
    final b = (await repo.getStopsByTrip('t')).singleWhere((s) => s.id == 'b');
    await repo.updateStopMovingDay(b.copyWith(dayIndex: 1));
    await repo.reorderStops('t', 1, ['b', 'y', 'x']);
    await repo.deleteStop('a');

    final expectedRows = await rows(sourceDb, 'trip_stops');
    final expectedStops = await repo.getStopsByTrip('t');
    expect([for (final s in expectedStops) (s.id, s.dayIndex, s.sortOrder)], [
      ('c', 0, 0),
      ('b', 1, 0),
      ('y', 1, 1),
      ('x', 1, 2),
    ]);

    // ── 備份 → 還原到另一個資料庫 ────────────────────────────────────────
    final upload = _CaptureUpload();
    await BackupRepositoryImpl(
      databaseHelper: source,
      uploadTargetFactory: () => upload,
      temporaryDirectory: () async => dir('source_tmp'),
      documentsDirectory: () async => dir('source_docs'),
      downloadsDirectory: () async => dir('source_downloads'),
      appVersion: () async => '1.7.2+20',
    ).createBackup();
    await source.closeDatabase();

    final target = DatabaseHelper.forPath(
        p.join(root.path, 'target', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final targetDocs = dir('target_docs');
    PhotoPathResolver.initForTest(p.join(targetDocs.path, 'photos'));
    final restorer = BackupRestorer(
      database: target,
      temporaryDirectory: () async => dir('target_tmp'),
      documentsDirectory: () async => targetDocs,
      downloadSource: _BytesDownload(upload.bytes!),
    );
    await restorer.apply(await restorer.prepare('backup'));

    // ── 比對：資料列逐欄一致、順序與狀態一致 ──────────────────────────────
    final targetDb = await target.database;
    expect(await rows(targetDb, 'trip_stops'), equals(expectedRows));
    final restored =
        await TripRepositoryImpl(TripLocalDatasourceImpl(target)).getStopsByTrip('t');
    expect(restored, equals(expectedStops));
    final restoredB = restored.singleWhere((s) => s.id == 'b');
    expect(restoredB.status, StopStatus.arrived);
    expect(restoredB.markerId, 'm0');
    expect(restoredB.arrivedAt, DateTime(2026, 12, 1, 8, 30, 0, 7, 8));
    expect(restored.singleWhere((s) => s.id == 'c').status, StopStatus.skipped);

    await target.closeDatabase();
  });

  test('f. 記帳：備份往返後花費逐筆一致（含小數、關聯清空、各分類）', () async {
    final source = DatabaseHelper.forPath(
        p.join(root.path, 'source', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final sourceDb = await source.database;
    final repo = TripRepositoryImpl(TripLocalDatasourceImpl(source));
    for (final (id, currency) in [('tw', 'TWD'), ('jp', 'JPY')]) {
      await repo.createTrip(TripEntity(
        id: id,
        name: id,
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 3),
        currency: currency,
        budget: 1000,
        createdAt: DateTime(2026, 11, 1),
        updatedAt: DateTime(2026, 11, 1),
      ));
    }
    for (final id in ['keep', 'gone']) {
      await repo.addStop(TripStopEntity(
          id: id, tripId: 'tw', dayIndex: 0, name: id,
          latitude: 25.03, longitude: 121.56));
    }
    final expenses = [
      TripExpenseEntity(id: 'e1', tripId: 'tw', stopId: 'keep', amount: 0.1,
          category: 'food', note: '豆漿', spentAt: DateTime(2026, 12, 1, 7, 5)),
      TripExpenseEntity(id: 'e2', tripId: 'tw', stopId: 'gone', amount: 0.2,
          category: 'transport', spentAt: DateTime(2026, 12, 1, 8, 30, 15, 250)),
      TripExpenseEntity(id: 'e3', tripId: 'tw', amount: 1234567.89,
          category: 'shopping', note: '', spentAt: DateTime(2026, 12, 2, 21)),
      TripExpenseEntity(id: 'e4', tripId: 'jp', amount: 1200,
          category: 'ticket', spentAt: DateTime(2026, 12, 3, 10)),
      // 未知分類字串也要原樣往返
      TripExpenseEntity(id: 'e5', tripId: 'jp', amount: 980,
          category: 'future-category', spentAt: DateTime(2026, 12, 3, 11)),
    ];
    for (final e in expenses) {
      await repo.addExpense(e);
    }
    await repo.deleteStop('gone'); // e2 的關聯被 SET NULL

    final expectedRows = await rows(sourceDb, 'trip_expenses');
    final expectedTw = await repo.getExpensesByTrip('tw');
    final expectedJp = await repo.getExpensesByTrip('jp');
    expect(expectedTw.firstWhere((e) => e.id == 'e2').stopId, isNull);

    // ── 備份 → 還原到另一個資料庫 ────────────────────────────────────────
    final upload = _CaptureUpload();
    await BackupRepositoryImpl(
      databaseHelper: source,
      uploadTargetFactory: () => upload,
      temporaryDirectory: () async => dir('source_tmp'),
      documentsDirectory: () async => dir('source_docs'),
      downloadsDirectory: () async => dir('source_downloads'),
      appVersion: () async => '1.5.1+16',
    ).createBackup();
    await source.closeDatabase();

    final target = DatabaseHelper.forPath(
        p.join(root.path, 'target', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final targetDocs = dir('target_docs');
    PhotoPathResolver.initForTest(p.join(targetDocs.path, 'photos'));
    final restorer = BackupRestorer(
      database: target,
      temporaryDirectory: () async => dir('target_tmp'),
      documentsDirectory: () async => targetDocs,
      downloadSource: _BytesDownload(upload.bytes!),
    );
    await restorer.apply(await restorer.prepare('backup'));

    final targetDb = await target.database;
    final targetRepo = TripRepositoryImpl(TripLocalDatasourceImpl(target));
    expect(await rows(targetDb, 'trip_expenses'), equals(expectedRows));
    expect(await targetRepo.getExpensesByTrip('tw'), equals(expectedTw));
    expect(await targetRepo.getExpensesByTrip('jp'), equals(expectedJp));
    expect((await targetRepo.getExpensesByTrip('tw'))
        .firstWhere((e) => e.id == 'e3')
        .amount, 1234567.89);

    await target.closeDatabase();
  });
}
