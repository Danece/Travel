// 到達時間：寫入規則（今天 → 完整時間；過去補記 → 該日 00:00）、
// isDateOnly 判斷與顯示格式（「3/15」/「3/15 14:05」）

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/trip/domain/services/arrival_time.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_format.dart';

void main() {
  group('isDateOnly', () {
    test('時分秒（含毫秒、微秒）全為 0 → 只有日期', () {
      expect(isDateOnly(DateTime(2026, 3, 15)), isTrue);
      expect(isDateOnly(DateTime(2026, 3, 15, 0, 0, 0, 0, 0)), isTrue);
    });

    test('任一部分不為 0 → 有時間', () {
      expect(isDateOnly(DateTime(2026, 3, 15, 14, 5)), isFalse);
      expect(isDateOnly(DateTime(2026, 3, 15, 0, 1)), isFalse);
      expect(isDateOnly(DateTime(2026, 3, 15, 0, 0, 1)), isFalse);
      expect(isDateOnly(DateTime(2026, 3, 15, 0, 0, 0, 1)), isFalse);
      expect(isDateOnly(DateTime(2026, 3, 15, 0, 0, 0, 0, 1)), isFalse,
          reason: '只差 1 微秒也算有時間');
    });
  });

  group('arrivalTimeFor', () {
    final now = DateTime(2026, 3, 15, 14, 5, 30, 123, 456);

    test('今天建立 → 判定當下的完整時間', () {
      final r = arrivalTimeFor(DateTime(2026, 3, 15, 9, 0), now);
      expect(r, now);
      expect(isDateOnly(r), isFalse);
    });

    test('今天、但標記時間是 00:00（例如日期選擇器選了今天）→ 仍用當下時間', () {
      expect(arrivalTimeFor(DateTime(2026, 3, 15), now), now);
    });

    test('過去補記 → 該日期的 00:00，視為只有日期', () {
      final r = arrivalTimeFor(DateTime(2026, 3, 10, 18, 45), now);
      expect(r, DateTime(2026, 3, 10));
      expect(isDateOnly(r), isTrue);
    });

    test('跨年的前一天也算過去補記', () {
      expect(arrivalTimeFor(DateTime(2025, 12, 31, 23, 59),
              DateTime(2026, 1, 1, 0, 0, 5)),
          DateTime(2025, 12, 31));
    });

    test('邊界：即時建立恰好在午夜 00:00:00.000000 判定 → 視為只有日期（可接受）', () {
      // 寫入的是「判定當下」的完整時間，但時分秒全為 0，
      // 依約定會被當成只有日期；日期本身正確，只是不顯示時間。
      final midnight = DateTime(2026, 3, 15);
      final r = arrivalTimeFor(DateTime(2026, 3, 15), midnight);
      expect(r, midnight);
      expect(isDateOnly(r), isTrue);
      expect(formatArrivalTime(r), '3/15');
    });
  });

  group('formatArrivalTime', () {
    test('只有日期 →「3/15」', () {
      expect(formatArrivalTime(DateTime(2026, 3, 15)), '3/15');
      expect(formatArrivalTime(DateTime(2026, 12, 1)), '12/1');
    });

    test('有時間 →「3/15 14:05」', () {
      expect(formatArrivalTime(DateTime(2026, 3, 15, 14, 5)), '3/15 14:05');
      expect(formatArrivalTime(DateTime(2026, 3, 15, 9, 7, 30)), '3/15 09:07');
    });

    test('午夜後幾秒仍有時間資訊 →「3/15 00:00」', () {
      expect(formatArrivalTime(DateTime(2026, 3, 15, 0, 0, 30)), '3/15 00:00');
    });
  });
}
