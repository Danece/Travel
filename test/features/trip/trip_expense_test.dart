// 記帳資料行為（sqflite_common_ffi 暫存資料庫）
//   e. 刪除地點後花費仍在、關聯為空
//   新增 / 修改 / 刪除成功後設定備份旗標；更新或刪除不存在的花費拋 StateError 且不設旗標

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

void main() {
  late Directory root;
  late DatabaseHelper helper;
  late Database db;
  late TripRepositoryImpl repo;
  late ProviderContainer container;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('travel_mark_expense_');
    helper = DatabaseHelper.forPath(p.join(root.path, 'travel_mark.db'),
        factory: databaseFactoryFfi);
    db = await helper.database;
    repo = TripRepositoryImpl(TripLocalDatasourceImpl(helper));
    container = ProviderContainer(
        overrides: [tripRepositoryProvider.overrideWithValue(repo)]);

    await repo.createTrip(TripEntity(
      id: 't',
      name: '東京',
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 3),
      currency: 'JPY',
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    ));
    await repo.addStop(const TripStopEntity(
        id: 's', tripId: 't', dayIndex: 0, name: '淺草寺',
        latitude: 35.71, longitude: 139.79));
  });

  tearDown(() async {
    container.dispose();
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  TripNotifier notifier() => container.read(tripNotifierProvider.notifier);
  Future<bool> flag() => PreferencesService.instance.getHasUnbackedChanges();
  Future<void> resetFlag() =>
      PreferencesService.instance.setHasUnbackedChanges(false);

  test('e. 刪除地點後花費仍在、關聯為空（其他欄位不變）', () async {
    final linked = await notifier().addExpense(
        tripId: 't', amount: 1200, spentAt: DateTime(2026, 12, 1, 12),
        stopId: 's', category: 'food', note: '拉麵');
    final other = await notifier().addExpense(
        tripId: 't', amount: 500, spentAt: DateTime(2026, 12, 1, 15));

    await notifier().deleteStop(tripId: 't', stopId: 's');

    final rows = await db.query('trip_expenses', orderBy: 'amount');
    expect(rows, hasLength(2));
    final after = await repo.getExpensesByTrip('t');
    expect(after.firstWhere((e) => e.id == linked.id),
        linked.copyWith(stopId: null));
    expect(after.firstWhere((e) => e.id == other.id), other);
    expect(await repo.getStopsByTrip('t'), isEmpty);
  });

  test('新增、修改、刪除成功後設定備份旗標', () async {
    final e = await notifier().addExpense(
        tripId: 't', amount: 1200, spentAt: DateTime(2026, 12, 1, 12));
    expect(await flag(), isTrue);

    await resetFlag();
    await notifier().updateExpense(e.copyWith(amount: 1500));
    expect(await flag(), isTrue);
    expect((await repo.getExpensesByTrip('t')).single.amount, 1500);

    await resetFlag();
    await notifier().deleteExpense(tripId: 't', expenseId: e.id);
    expect(await flag(), isTrue);
    expect(await repo.getExpensesByTrip('t'), isEmpty);
  });

  test('更新或刪除不存在的花費 → StateError，不寫入、不設備份旗標', () async {
    final ghost = TripExpenseEntity(
        id: 'ghost', tripId: 't', amount: 1, spentAt: DateTime(2026, 12, 1));
    await notifier().addExpense(
        tripId: 't', amount: 300, spentAt: DateTime(2026, 12, 1, 8));
    final before = await db.query('trip_expenses');
    await resetFlag();

    await expectLater(notifier().updateExpense(ghost), throwsStateError);
    await expectLater(
        notifier().deleteExpense(tripId: 't', expenseId: 'ghost'),
        throwsStateError);
    expect(await db.query('trip_expenses'), before);
    expect(await flag(), isFalse);
  });

  test('金額寫入後讀回一致（REAL 欄位、含小數）', () async {
    await notifier().addExpense(
        tripId: 't', amount: 0.1, spentAt: DateTime(2026, 12, 1, 8));
    await notifier().addExpense(
        tripId: 't', amount: 0.2, spentAt: DateTime(2026, 12, 1, 9));
    final amounts = [for (final e in await repo.getExpensesByTrip('t')) e.amount];
    expect(amounts, [0.1, 0.2]);
  });
}
