// 測試用：從「未壓縮」的 PDF 取回每一頁畫出的文字（依繪製順序）
//
// pdf 套件畫 TTF 文字時，每個字寫成該字型內的 4 位十六進位編號（<0001000A> Tj），
// 對照表放在字型的 ToUnicode CMap（<編號> <Unicode>）。
// 這裡依序解析：字型物件 → ToUnicode → 頁面資源名稱（/F1）→ 頁面內容串流，
// 還原成文字。只支援 TripPdfBuilder(compress: false) 的輸出格式。

import 'dart:convert';
import 'dart:typed_data';

/// 每頁的文字片段（依繪製順序）
List<List<String>> pdfPageTexts(Uint8List bytes) {
  final src = latin1.decode(bytes);

  // 物件編號 → 物件內容（含 stream）
  final objects = <int, String>{};
  for (final m
      in RegExp(r'(\d+) 0 obj(.*?)endobj', dotAll: true).allMatches(src)) {
    objects[int.parse(m.group(1)!)] = m.group(2)!;
  }

  // 字型物件編號 → 對照表（編號 → 字元）
  Map<int, String> cmapOf(int fontObj) {
    final font = objects[fontObj]!;
    final ref = RegExp(r'/ToUnicode (\d+) 0 R').firstMatch(font)!;
    final cmapStream = objects[int.parse(ref.group(1)!)]!;
    return {
      for (final m in RegExp(r'<([0-9A-Fa-f]{4})> <([0-9A-Fa-f]{4,8})>')
          .allMatches(cmapStream))
        int.parse(m.group(1)!, radix: 16):
            String.fromCharCode(int.parse(m.group(2)!, radix: 16)),
    };
  }

  final cmaps = <int, Map<int, String>>{};
  final pages = <List<String>>[];

  // 依 /Kids 的順序走訪頁面
  final pagesObj = objects.values.firstWhere(
      (o) => o.contains('/Type /Pages') || o.contains('/Type/Pages'));
  final kids = RegExp(r'/Kids\s*\[([^\]]*)\]').firstMatch(pagesObj)!.group(1)!;
  for (final k in RegExp(r'(\d+) 0 R').allMatches(kids)) {
    final page = objects[int.parse(k.group(1)!)]!;

    // 頁面資源：/F1 12 0 R → 字型物件
    final fonts = <String, int>{};
    final fontDict =
        RegExp(r'/Font\s*<<(.*?)>>', dotAll: true).firstMatch(page)?.group(1) ??
            '';
    for (final m in RegExp(r'/(\w+)\s+(\d+) 0 R').allMatches(fontDict)) {
      fonts[m.group(1)!] = int.parse(m.group(2)!);
    }

    // 內容串流（可能是單一參照或陣列）
    final contentsRef =
        RegExp(r'/Contents\s*(\[[^\]]*\]|\d+ 0 R)').firstMatch(page)!.group(1)!;
    final texts = <String>[];
    for (final c in RegExp(r'(\d+) 0 R').allMatches(contentsRef)) {
      final stream = objects[int.parse(c.group(1)!)]!;
      Map<int, String>? current;
      // 依序處理「/F6 11 Tf」（換字型）與「[<hex> ...]TJ」/「<hex> Tj」（畫字）
      for (final m in RegExp(
              r'/(\w+)\s+[\d.]+\s+Tf|\[([^\]]*)\]\s*TJ|<([0-9a-fA-F]*)>\s*Tj')
          .allMatches(stream)) {
        if (m.group(1) != null) {
          final obj = fonts[m.group(1)!];
          current =
              obj == null ? null : cmaps.putIfAbsent(obj, () => cmapOf(obj));
          continue;
        }
        if (current == null) continue;
        final hexes = m.group(2) != null
            ? [
                for (final h
                    in RegExp(r'<([0-9a-fA-F]*)>').allMatches(m.group(2)!))
                  h.group(1)!
              ]
            : [m.group(3)!];
        final sb = StringBuffer();
        for (final hex in hexes) {
          for (var i = 0; i + 4 <= hex.length; i += 4) {
            sb.write(
                current[int.parse(hex.substring(i, i + 4), radix: 16)] ?? '�');
          }
        }
        texts.add(sb.toString());
      }
    }
    pages.add(texts);
  }
  return pages;
}
