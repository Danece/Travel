// 記帳金額
//   a. 金額驗證：0、負數、超出小數位、極大數字、非數字
//   b. 各幣別小數位與加總：0.1 + 0.2 之類不出現浮點誤差；顯示一律經過 formatTripMoney

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/trip/domain/services/trip_money.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_format.dart';

void main() {
  group('a. parseExpenseAmount', () {
    ExpenseAmountError? err(String text, [String currency = 'TWD']) =>
        parseExpenseAmount(text, currency).$2;
    double? val(String text, [String currency = 'TWD']) =>
        parseExpenseAmount(text, currency).$1;

    test('空白 → empty', () {
      expect(err(''), ExpenseAmountError.empty);
      expect(err('   '), ExpenseAmountError.empty);
    });

    test('0 與負數 → notPositive', () {
      expect(err('0'), ExpenseAmountError.notPositive);
      expect(err('0.00'), ExpenseAmountError.notPositive);
      expect(err('-5'), ExpenseAmountError.notPositive);
      expect(err('-0.01'), ExpenseAmountError.notPositive);
    });

    test('超出幣別小數位 → tooManyDecimals', () {
      expect(err('1.5', 'JPY'), ExpenseAmountError.tooManyDecimals);
      expect(err('100.0', 'KRW'), ExpenseAmountError.tooManyDecimals);
      expect(err('1.1', 'VND'), ExpenseAmountError.tooManyDecimals);
      expect(err('1.234', 'TWD'), ExpenseAmountError.tooManyDecimals);
      expect(err('1.234', 'USD'), ExpenseAmountError.tooManyDecimals);
    });

    test('極大數字 → tooLarge', () {
      expect(err('10000000000'), ExpenseAmountError.tooLarge);
      expect(err('99999999999999999999'), ExpenseAmountError.tooLarge);
      expect(val('9999999999.99'), 9999999999.99, reason: '上限內');
    });

    test('非數字、科學記號、多個小數點 → invalid', () {
      for (final s in ['abc', '1e3', '1.2.3', '.', '-', '12a', 'NaN', 'Infinity']) {
        expect(err(s), ExpenseAmountError.invalid, reason: s);
      }
    });

    test('合法輸入：千分位逗號、前後空白、小數位剛好', () {
      expect(val('1,200', 'JPY'), 1200);
      expect(val(' 35.5 '), 35.5);
      expect(val('0.01'), 0.01);
      expect(val('.5'), 0.5);
      expect(val('1200', 'KRW'), 1200);
    });
  });

  group('b. 幣別小數位、四捨五入、加總', () {
    test('小數位：JPY / KRW / VND 為 0，其餘 2（不分大小寫）', () {
      expect(currencyDecimals('JPY'), 0);
      expect(currencyDecimals('krw'), 0);
      expect(currencyDecimals('VND'), 0);
      for (final c in ['TWD', 'USD', 'EUR', 'THB', 'IDR', 'XYZ']) {
        expect(currencyDecimals(c), 2, reason: c);
      }
    });

    test('0.1 + 0.2 = 0.3（不是 0.30000000000000004）', () {
      expect(0.1 + 0.2, isNot(0.3), reason: '原生浮點確實有誤差');
      expect(sumMoney([0.1, 0.2], 'TWD'), 0.3);
      expect(formatTripMoney(sumMoney([0.1, 0.2], 'TWD'), 'TWD'), 'NT\$0.3');
    });

    test('大量小額相加不累積誤差', () {
      final amounts = List.filled(1000, 0.1);
      expect(amounts.fold<double>(0, (a, b) => a + b), isNot(100.0));
      expect(sumMoney(amounts, 'USD'), 100.0);
      expect(formatTripMoney(sumMoney(amounts, 'USD'), 'USD'), 'US\$100');
    });

    test('常見誤差組合', () {
      expect(sumMoney([1.1, 2.2], 'TWD'), 3.3);
      expect(sumMoney([19.99, 0.01], 'EUR'), 20.0);
      expect(sumMoney([0.7, 0.1, 0.2], 'TWD'), 1.0);
      expect(sumMoney([], 'TWD'), 0);
    });

    test('JPY 加總為整數；含小數的舊資料先各自四捨五入再加總', () {
      expect(sumMoney([1200, 350, 980], 'JPY'), 2530);
      expect(sumMoney([100.4, 100.4], 'JPY'), 200);
      expect(formatTripMoney(2530, 'JPY'), '¥2,530');
    });

    test('roundMoney 依幣別位數', () {
      expect(roundMoney(1234.5, 'JPY'), 1235);
      expect(roundMoney(1.005 * 1000 / 1000, 'TWD'), closeTo(1.0, 0.011));
      expect(roundMoney(2.675, 'USD'), closeTo(2.68, 0.011));
      expect(roundMoney(10.123, 'TWD'), 10.12);
    });

    test('格式化：千分位、省略尾端 0、0 位幣別不顯示小數', () {
      expect(formatTripMoney(1200, 'JPY'), '¥1,200');
      expect(formatTripMoney(1200.6, 'JPY'), '¥1,201');
      expect(formatTripMoney(1234567.5, 'TWD'), 'NT\$1,234,567.5');
      expect(formatTripMoney(12.30, 'TWD'), 'NT\$12.3');
      expect(formatTripMoney(50000, 'KRW'), '₩50,000');
      expect(formatTripMoney(25000, 'VND'), '₫25,000');
    });
  });
}
