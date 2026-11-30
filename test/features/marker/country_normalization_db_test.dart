// 國家正規化：資料庫層測試（sqflite_common_ffi + 暫存資料夾）
//
// - 標記與旅程的寫入出口（datasource insert / upsert / update）都會正規化 country
// - 篩選：資料同時含「台灣」與「Taiwan」時，選台灣兩批都找得到（且不會改動既有資料）
// - 首頁國家數：兩種寫法只算一個國家
// - Excel/CSV 匯入：「台灣」「Taiwan」「臺灣」匯入後都是 Taiwan，其他欄位不受影響
// - Excel/CSV 匯出：國家欄寫中文名稱

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/features/excel/data/repositories/excel_repository_impl.dart';
import 'package:travel_mark/features/home/data/repositories/home_repository_impl.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_local_datasource_impl.dart';
import 'package:travel_mark/features/marker/data/models/marker_model.dart';
import 'package:travel_mark/features/marker/data/repositories/marker_repository_impl.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';

void main() {
  late Directory root;
  late DatabaseHelper helper;
  late Database db;
  late MarkerLocalDatasourceImpl datasource;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('travel_mark_country_');
    helper = DatabaseHelper.forPath(p.join(root.path, 'travel_mark.db'),
        factory: databaseFactoryFfi);
    db = await helper.database;
    datasource = MarkerLocalDatasourceImpl(helper);
  });

  tearDown(() async {
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  MarkerModel model(String id, String country) => MarkerModel(
        id: id,
        title: '標記 $id',
        country: country,
        createdAt: DateTime(2024, 1, 1),
        latitude: 25.0,
        longitude: 121.5,
        rating: 4,
      );

  /// 直接以 SQL 寫入（模擬整合前就存在的舊資料，不經過正規化）
  Future<void> rawInsert(String id, String country) => db.insert('markers', {
        'id': id,
        'title': '舊資料 $id',
        'country': country,
        'created_at': DateTime(2019, 5, 1).millisecondsSinceEpoch,
        'latitude': 24.7,
        'longitude': 120.9,
        'rating': 3,
      });

  Future<String> storedCountry(String id) async =>
      (await db.query('markers', columns: ['country'], where: 'id = ?', whereArgs: [id]))
          .single['country']! as String;

  // ══════════════════════════════════════════════════════════════════════════

  group('寫入出口正規化', () {
    test('標記 insert / upsert / update 都存英文鍵', () async {
      await datasource.insert(model('a', '臺灣'));
      await datasource.upsert(model('b', '南韓'));
      await datasource.insert(model('c', ' 日本 '));
      await datasource.insert(model('d', 'Atlantis  '));

      expect(await storedCountry('a'), 'Taiwan');
      expect(await storedCountry('b'), 'South Korea');
      expect(await storedCountry('c'), 'Japan');
      expect(await storedCountry('d'), 'Atlantis', reason: '查不到時保留 trim 後原字串');

      await datasource.update(model('a', 'USA'));
      expect(await storedCountry('a'), 'United States');
    });

    test('旅程 create / update 的 country 存英文鍵；null 維持 null', () async {
      final repo = TripRepositoryImpl(TripLocalDatasourceImpl(helper));
      TripEntity trip(String id, String? country) => TripEntity(
            id: id,
            name: id,
            country: country,
            startDate: DateTime(2026, 12, 1),
            endDate: DateTime(2026, 12, 2),
            createdAt: DateTime(2026, 11, 30),
            updatedAt: DateTime(2026, 11, 30),
          );

      await repo.createTrip(trip('t1', '臺灣'));
      await repo.createTrip(trip('t2', null));
      await repo.createTrip(trip('t3', '   '));
      expect((await repo.getTripById('t1'))!.country, 'Taiwan');
      expect((await repo.getTripById('t2'))!.country, isNull);
      expect((await repo.getTripById('t3'))!.country, isNull, reason: '空白視為未設定');

      await repo.updateTrip(trip('t2', 'UK'));
      expect((await repo.getTripById('t2'))!.country, 'United Kingdom');
    });
  });

  test('篩選：資料同時含「台灣」「Taiwan」等寫法，選 Taiwan 全部找到，且不改動資料', () async {
    await rawInsert('zh', '台灣');
    await rawInsert('en', 'Taiwan');
    await rawInsert('variant', '臺灣');
    await rawInsert('spaced', ' taiwan ');
    await rawInsert('jp', '日本');
    final before = await db.query('markers', orderBy: 'id');

    final found = await datasource.search(countries: ['Taiwan']);
    expect(found.map((m) => m.id).toSet(), {'zh', 'en', 'variant', 'spaced'});

    final japan = await datasource.search(countries: ['Japan']);
    expect(japan.map((m) => m.id), ['jp']);

    // 多國：Taiwan + Japan
    final both = await datasource.search(countries: ['Taiwan', 'Japan']);
    expect(both, hasLength(5));

    expect(await db.query('markers', orderBy: 'id'), equals(before),
        reason: '篩選只讀取，不改動既有資料');
  });

  test('首頁造訪國家數：不同寫法只算一個國家', () async {
    for (final (id, c) in [
      ('1', '台灣'), ('2', 'Taiwan'), ('3', '臺灣'), ('4', 'Japan'), ('5', '日本'),
      ('6', '南韓'), ('7', 'South Korea'),
    ]) {
      await rawInsert(id, c);
    }
    final summary = await HomeRepositoryImpl(helper).getTravelSummary();
    expect(summary.totalMarkers, 7);
    expect(summary.totalCountries, 3);
  });

  group('Excel / CSV', () {
    late ExcelRepositoryImpl excel;

    setUp(() {
      excel = ExcelRepositoryImpl(MarkerRepositoryImpl(datasource));
    });

    test('匯入「台灣」「Taiwan」「臺灣」後資料庫內都是 Taiwan，其他欄位不受影響', () async {
      const csv = 'ID,標題,國家,建立日期,緯度,經度,評分,心得內容,照片數量,種類\n'
          'r1,貓球,台灣,2019-05-01,24.736,120.89,3,好玩,0,attraction\n'
          'r2,東京鐵塔,Taiwan,2024-03-15,35.6586,139.7454,5,"夜景, 很美",3,food\n'
          'r3,士林夜市,臺灣,2020-01-27,25.0878,121.524,4,,0,shopping\n'
          'r4,淺草寺,日本,2024-03-16,35.7148,139.7967,2,人很多,1,culture\n';
      final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);

      final result = await excel.importMarkersFromBytes(bytes);
      expect(result.successCount, 4);

      final rows = {for (final r in await db.query('markers')) r['id']: r};
      expect(rows['r1']!['country'], 'Taiwan');
      expect(rows['r2']!['country'], 'Taiwan');
      expect(rows['r3']!['country'], 'Taiwan');
      expect(rows['r4']!['country'], 'Japan');

      // 其他欄位原樣保留
      expect(rows['r1']!['title'], '貓球');
      expect(rows['r1']!['latitude'], 24.736);
      expect(rows['r1']!['longitude'], 120.89);
      expect(rows['r1']!['rating'], 3);
      expect(rows['r1']!['note'], '好玩');
      expect(rows['r1']!['category'], 'attraction');
      expect(rows['r1']!['created_at'], DateTime(2019, 5, 1).millisecondsSinceEpoch);
      expect(rows['r2']!['note'], '夜景, 很美');
      expect(rows['r2']!['rating'], 5);
      expect(rows['r2']!['category'], 'food');
      expect(rows['r3']!['note'], '');
      expect(rows['r4']!['category'], 'culture');
      expect(rows['r4']!['rating'], 2);
    });

    test('國家欄空白 → 該列失敗，不寫入', () async {
      const csv = 'ID,標題,國家,建立日期,緯度,經度,評分,心得內容,照片數量,種類\n'
          'e1,無國家,   ,2024-01-01,25,121,3,,0,attraction\n';
      final result = await excel
          .importMarkersFromBytes(Uint8List.fromList(utf8.encode(csv)));
      expect(result.successCount, 0);
      expect(result.failedRows, [2]);
      expect(await db.query('markers'), isEmpty);
    });

    test('匯出：國家欄寫中文名稱（查不到的保留原字串），可再匯入回英文鍵', () async {
      MarkerEntity m(String id, String country) => MarkerEntity(
            id: id,
            title: id,
            country: country,
            createdAt: DateTime(2024, 3, 15),
            latitude: 35,
            longitude: 139,
            rating: 4,
          );
      final csv = excel.buildCsvForTesting([
        m('a', 'Japan'),
        m('b', 'South Korea'),
        m('c', '台灣'),
        m('d', 'Atlantis'),
      ]);
      final countries = [
        for (final line in const LineSplitter().convert(csv).skip(1))
          line.split(',')[2],
      ];
      expect(countries, ['日本', '韓國', '台灣', 'Atlantis']);

      // 匯出的檔案再匯入：國家回到英文鍵
      await excel.importMarkersFromBytes(Uint8List.fromList(utf8.encode(csv)));
      expect(await storedCountry('a'), 'Japan');
      expect(await storedCountry('b'), 'South Korea');
      expect(await storedCountry('c'), 'Taiwan');
      expect(await storedCountry('d'), 'Atlantis');
    });
  });
}
