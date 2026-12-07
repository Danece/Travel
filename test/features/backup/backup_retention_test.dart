// 備份保留規則：selectBackupsToPrune

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/backup/domain/backup_retention.dart';

void main() {
  /// 第 [day] 天建立的備份，id 為 'b<day>'
  BackupRecord b(int day, {int hour = 0}) =>
      (id: 'b$day', createdTime: DateTime.utc(2026, 11, day, hour));

  group('selectBackupsToPrune（保留 5 份）', () {
    test('清單 ≤ 5 份：不刪除', () {
      for (var n = 0; n <= 5; n++) {
        final list = [for (var d = 1; d <= n; d++) b(d)];
        expect(selectBackupsToPrune(list, keep: 5), isEmpty,
            reason: '$n 份不應刪除');
      }
    });

    test('清單 7 份：刪除最舊的 2 份', () {
      // 與 Drive 回傳順序相同：由新到舊
      final list = [for (var d = 7; d >= 1; d--) b(d)];
      expect(selectBackupsToPrune(list, keep: 5), ['b2', 'b1']);
    });

    test('清單亂序：仍以時間排序，保留最新 5 份', () {
      final list = [b(3), b(7), b(1), b(5), b(2), b(6), b(4)];
      expect(selectBackupsToPrune(list, keep: 5).toSet(), {'b1', 'b2'});
    });

    test('時間相同：仍以時間排序保留最新 5 份，同時間者依輸入順序', () {
      final t = DateTime.utc(2026, 11, 10);
      final list = <BackupRecord>[
        (id: 'old', createdTime: DateTime.utc(2026, 11, 1)),
        (id: 'same-a', createdTime: t),
        (id: 'newest', createdTime: DateTime.utc(2026, 11, 20)),
        (id: 'same-b', createdTime: t),
        (id: 'same-c', createdTime: t),
        (id: 'same-d', createdTime: t),
        (id: 'same-e', createdTime: t),
      ];

      final toDelete = selectBackupsToPrune(list, keep: 5);

      // 最舊的一定刪；同時間的 5 份只能留 4 份，輸入順序最後的 same-e 被刪
      expect(toDelete, ['same-e', 'old']);
      // 最新的一定保留
      expect(toDelete, isNot(contains('newest')));
    });

    test('同一天不同時刻也正確比較（不是只比日期）', () {
      final records = <BackupRecord>[
        (id: 'night', createdTime: DateTime.utc(2026, 11, 1, 23)),
        (id: 'morning', createdTime: DateTime.utc(2026, 11, 1, 9)),
        for (var d = 2; d <= 5; d++) b(d),
      ];
      expect(selectBackupsToPrune(records, keep: 5), ['morning']);
    });

    test('結果不受輸入順序影響', () {
      final sorted = [for (var d = 1; d <= 9; d++) b(d)];
      final reversed = sorted.reversed.toList();
      final shuffled = [b(5), b(9), b(1), b(7), b(3), b(8), b(2), b(6), b(4)];

      final expected = {'b1', 'b2', 'b3', 'b4'};
      expect(selectBackupsToPrune(sorted, keep: 5).toSet(), expected);
      expect(selectBackupsToPrune(reversed, keep: 5).toSet(), expected);
      expect(selectBackupsToPrune(shuffled, keep: 5).toSet(), expected);
    });

    test('沒有建立時間的備份不刪除，也不佔保留名額', () {
      final list = <BackupRecord>[
        (id: 'unknown', createdTime: null),
        for (var d = 6; d >= 1; d--) b(d),
      ];
      expect(selectBackupsToPrune(list, keep: 5), ['b1']);
    });
  });

  group('保留數量邊界', () {
    test('keep = 0：全部刪除', () {
      expect(selectBackupsToPrune([b(1), b(2)], keep: 0).toSet(), {'b1', 'b2'});
    });

    test('keep 為負數：拋出 ArgumentError', () {
      expect(() => selectBackupsToPrune([b(1)], keep: -1),
          throwsArgumentError);
    });
  });
}
