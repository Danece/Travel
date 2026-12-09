// 旅程分享 PDF（TripPdfBuilder）
//
// - 內容（buildTripPdfContent）：規劃版 / 回顧版差異、到達狀態、花費開關、缺字防護
// - 實際產出的 PDF（未壓縮，逐頁還原文字檢查）：
//   花費關閉時不含任何金額、長行程分頁且「Day N」標題不孤立在頁尾、模式差異
// 字型直接讀 assets/fonts 的 Noto Sans TC

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/services/trip_share_data.dart';
import 'package:travel_mark/features/trip/presentation/pdf/trip_pdf_builder.dart';
import 'package:travel_mark/features/trip/presentation/pdf/trip_pdf_fonts.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_share_text.dart';

import 'support/fake_trip_repository.dart';
import 'support/pdf_text.dart';

void main() {
  final l10n = AppLocalizations(const Locale('zh', 'TW'));
  late TripPdfFonts fonts;
  late FakeTripRepository repo;

  setUpAll(() {
    ByteData read(String p) => ByteData.sublistView(File(p).readAsBytesSync());
    fonts = TripPdfFonts.fromBytes(
        read(TripPdfFonts.regularAsset), read(TripPdfFonts.boldAsset));
  });

  setUp(() {
    repo = FakeTripRepository();
    // 12/01 ~ 12/03（3 天），日本，旅程預算 80,000、地點預算 1,500
    repo.trips['t'] = testTrip('t', name: '東京五日遊');
    repo.stops
      ..['a'] = testStop('a', 't', 0, status: StopStatus.arrived, order: 0)
      ..['b'] = testStop('b', 't', 0, status: StopStatus.skipped, order: 1)
      ..['c'] = testStop('c', 't', 1, order: 0);
    repo.expenses
      ..['e1'] = TripExpenseEntity(
          id: 'e1',
          tripId: 't',
          amount: 1200,
          category: 'food',
          spentAt: DateTime(2026, 12, 1, 12))
      ..['e2'] = TripExpenseEntity(
          id: 'e2',
          tripId: 't',
          amount: 800,
          category: 'transport',
          spentAt: DateTime(2026, 12, 2, 9));
  });

  Future<TripShareData> load({bool expenses = false}) async =>
      (await TripShareDataBuilder(repo).build('t', includeExpenses: expenses))!;

  TripPdfContent content(
    TripShareData data, {
    TripShareMode mode = TripShareMode.plan,
    bool arrival = true,
    bool expenses = false,
  }) =>
      buildTripPdfContent(data, l10n,
          mode: mode,
          showArrival: arrival,
          showExpenses: expenses,
          fonts: fonts);

  /// 產生未壓縮的 PDF，回傳（頁數, 每頁文字片段）
  Future<(int, List<List<String>>)> render(
    TripShareData data, {
    TripShareMode mode = TripShareMode.plan,
    bool arrival = true,
    bool expenses = false,
  }) async {
    final r = await TripPdfBuilder(fonts).build(data, l10n,
        mode: mode,
        showArrival: arrival,
        showExpenses: expenses,
        compress: false);
    return (r.pageCount, pdfPageTexts(r.bytes));
  }

  /// 金額相關的字串：幣別符號、千分位、金額數字（含預算）
  final moneyPattern = RegExp(r'[¥$€₩£]|\d,\d{3}|1200|800|80000|1500');

  group('內容', () {
    test('規劃版：封面、Day 標題、停靠點與國家、（未安排）；沒有達成率與狀態', () async {
      final c = content(await load());
      expect(c.title, '東京五日遊');
      expect(c.subtitle, '2026/12/01 – 2026/12/03・共 3 天');
      expect(c.completion, isNull);
      expect([for (final d in c.days) d.title],
          ['Day 1・12/1', 'Day 2・12/2', 'Day 3・12/3']);
      expect([for (final s in c.days[0].stops) (s.order, s.name, s.country)],
          [(1, '地點 a', '日本'), (2, '地點 b', '日本')]);
      expect(c.days[2].emptyLabel, '（未安排）');
      expect(c.days.expand((d) => d.stops).every((s) => s.statusLabel == null),
          isTrue);
      expect(c.brand, 'Travel Mark');
    });

    test('回顧版 + 到達狀態：達成率與 已到達 / 略過 / 未到達', () async {
      final c = content(await load(), mode: TripShareMode.recap);
      // 已到達 1、略過 1、待前往 1 → 1 / 2
      expect(c.completion, '1/2 達成・50%');
      expect([for (final s in c.days.expand((d) => d.stops)) s.statusLabel],
          ['已到達', '略過', '未到達']);
    });

    test('回顧版關閉到達狀態：有達成率，沒有狀態', () async {
      final c =
          content(await load(), mode: TripShareMode.recap, arrival: false);
      expect(c.completion, '1/2 達成・50%');
      expect(
          c.days.expand((d) => d.stops).every((s) => s.status == null), isTrue);
    });

    test('花費關閉：沒有花費區，所有文字不含任何金額（含預算）', () async {
      // 資料有花費但開關關閉、資料沒有花費但開關開啟，兩種都不可出現金額
      for (final c in [
        content(await load(expenses: true), mode: TripShareMode.recap),
        content(await load(), mode: TripShareMode.recap, expenses: true),
      ]) {
        expect(c.expenses, isNull);
        for (final t in c.allText) {
          expect(moneyPattern.hasMatch(t), isFalse, reason: t);
        }
      }
    });

    test('花費開啟：總額與分類', () async {
      final c = content(await load(expenses: true), expenses: true);
      expect(c.expenses!.total, '總花費 ¥2,000');
      expect([for (final r in c.expenses!.rows) (r.name, r.amount, r.percent)],
          [('餐飲', '¥1,200', '60%'), ('交通', '¥800', '40%')]);
    });

    test('缺字：字型沒有的字移除並記錄，不產生方框；整個名稱都缺字時顯示 ?', () async {
      const emoji = 0x1F600; // 😀
      const extB = 0x2A6D6; // CJK 擴充 B 區的罕用字
      expect(fonts.covers(emoji), isFalse, reason: '前提：字型沒有這些字');
      expect(fonts.covers(extB), isFalse);
      expect(fonts.covers('澀'.runes.single), isTrue);

      repo.stops['a'] = repo.stops['a']!.copyWith(
          name:
              '澀谷${String.fromCharCode(extB)}拉麵${String.fromCharCode(emoji)}');
      repo.stops['b'] =
          repo.stops['b']!.copyWith(name: String.fromCharCode(emoji));
      final data = await load();
      final c = content(data);
      expect(c.days[0].stops[0].name, '澀谷拉麵');
      expect(c.days[0].stops[1].name, '?');
      expect(c.missingChars.runes.toSet(), {extB, emoji});

      // 實際產出不失敗，也沒有無法對應的字
      final (_, pages) = await render(data);
      final all = pages.expand((p) => p).join();
      expect(all, contains('拉麵'));
      expect(all, isNot(contains('�')));
      expect(all.runes.any((r) => r == extB || r == emoji), isFalse);
    });
  });

  group('產出的 PDF', () {
    test('花費關閉：PDF 文字不含任何金額；開啟時才出現', () async {
      final (_, off) =
          await render(await load(expenses: true), mode: TripShareMode.recap);
      final offText = off.expand((p) => p).toList();
      for (final t in offText) {
        expect(moneyPattern.hasMatch(t), isFalse, reason: t);
      }
      expect(offText.join(), isNot(contains('花費')));

      final (_, on) = await render(await load(expenses: true), expenses: true);
      final onText = on.expand((p) => p).join();
      expect(onText, contains('¥2,000'));
      expect(onText, contains('¥1,200（60%）'));
    });

    test('規劃版與回顧版的關鍵文字', () async {
      final (_, plan) = await render(await load());
      final planText = plan.expand((p) => p).join();
      expect(planText, contains('東京五日遊'));
      expect(planText, contains('Day1・12/1'));
      expect(planText, contains('（未安排）'));
      expect(planText, contains('TravelMark'));
      expect(planText, isNot(contains('達成')));
      expect(planText, isNot(contains('已到達')));

      final (_, recap) = await render(await load(), mode: TripShareMode.recap);
      final recapText = recap.expand((p) => p).join();
      expect(recapText, contains('1/2達成・50%'));
      expect(recapText, contains('已到達'));
      expect(recapText, contains('略過'));
      expect(recapText, contains('未到達'));
    });

    test('長行程：自動分頁、頁碼正確、停靠點不重不漏，Day 標題不孤立在頁尾', () async {
      repo.trips['t'] = testTrip('t', name: '長行程', end: DateTime(2026, 12, 4));
      var maxPages = 0;
      // 第 1 天的停靠點數逐一增加，讓第 2、3、4 天的標題落在頁面各個位置
      for (var k = 10; k <= 40; k++) {
        repo.stops.clear();
        for (var i = 0; i < k; i++) {
          repo.stops['p$i'] = testStop('p$i', 't', 0, order: i);
        }
        for (var i = 0; i < 3; i++) {
          repo.stops['q$i'] = testStop('q$i', 't', 1, order: i);
        }
        repo.stops['r0'] = testStop('r0', 't', 3, order: 0); // 第 3 天未安排

        final (count, pages) =
            await render(await load(), mode: TripShareMode.recap);
        expect(pages, hasLength(count));
        maxPages = count > maxPages ? count : maxPages;

        final names = <String>[];
        for (final (i, page) in pages.indexed) {
          // 頁尾先畫：Travel / Mark / 頁 / / / 總頁數
          expect(page.take(5).toList(),
              ['Travel', 'Mark', '${i + 1}', '/', '$count'],
              reason: 'k=$k 第 ${i + 1} 頁頁尾');
          final body = page.skip(5).toList();
          // 標題片段「Day」「N・M/D」之後，同一頁至少還有一段內容
          final lastDay = body.lastIndexOf('Day');
          if (lastDay >= 0) {
            expect(body.length, greaterThan(lastDay + 2),
                reason: 'k=$k 第 ${i + 1} 頁的 Day 標題孤立在頁尾');
          }
          for (var j = 0; j + 1 < body.length; j++) {
            if (body[j] == '地點') names.add(body[j + 1]);
          }
        }
        expect(
            names,
            [
              for (var i = 0; i < k; i++) 'p$i',
              for (var i = 0; i < 3; i++) 'q$i',
              'r0',
            ],
            reason: 'k=$k');
      }
      expect(maxPages, greaterThanOrEqualTo(2), reason: '長行程應分頁');
    });
  });
}
