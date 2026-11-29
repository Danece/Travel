// ── 旅程資料表共用的日期轉換 ──────────────────────────────────────────────────
//
// 資料庫中日期一律存 TEXT：
//   - 純日期（旅程起訖）：'yyyy-MM-dd'
//   - 時間點（建立 / 更新 / 抵達 / 花費時間）：ISO 8601（DateTime.toIso8601String）
// 讀取到無法解析的字串時不拋例外：必填欄位退回 1970-01-01，選填欄位回傳 null，
// 避免一筆異常資料讓整個清單無法讀取。

final _epoch = DateTime.fromMillisecondsSinceEpoch(0);

/// DateTime → 'yyyy-MM-dd'
String encodeDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// DateTime → ISO 8601
String encodeDateTime(DateTime d) => d.toIso8601String();

/// 必填的日期 / 時間欄位
DateTime decodeRequiredDateTime(Object? value) =>
    (value is String ? DateTime.tryParse(value) : null) ?? _epoch;

/// 選填的日期 / 時間欄位
DateTime? decodeOptionalDateTime(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// REAL 欄位：SQLite 可能回傳 int（例如寫入 1200），統一轉成 double
double? decodeDouble(Object? value) => (value as num?)?.toDouble();
