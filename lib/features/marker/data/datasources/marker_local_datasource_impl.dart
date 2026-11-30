import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/utils/country_normalizer.dart';
import '../models/marker_model.dart';
import 'marker_local_datasource.dart';
import 'marker_table.dart';

class MarkerLocalDatasourceImpl implements MarkerLocalDatasource {
  const MarkerLocalDatasourceImpl(this._dbHelper);
  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  @override
  Future<List<MarkerModel>> getAll() async {
    final db = await _db;
    final rows = await db.query(
      MarkerTable.tableName,
      orderBy: '${MarkerTable.colCreatedAt} DESC',
    );
    return rows.map(MarkerModel.fromMap).toList();
  }

  @override
  Future<MarkerModel?> getById(String id) async {
    final db = await _db;
    final rows = await db.query(
      MarkerTable.tableName,
      where: '${MarkerTable.colId} = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MarkerModel.fromMap(rows.first);
  }

  @override
  Future<List<MarkerModel>> search({
    String? title,
    List<String>? countries,
    int? minRating,
    DateTime? startDate,
    DateTime? endDate,
    List<String>? categories,
  }) async {
    final db = await _db;

    final conditions = <String>[];
    final args = <dynamic>[];

    if (title != null && title.isNotEmpty) {
      conditions.add('${MarkerTable.colTitle} LIKE ?');
      args.add('%$title%');
    }
    if (countries != null && countries.isNotEmpty) {
      // 資料尚未整合前，同一國家可能有多種寫法（Taiwan / 台灣 / 臺灣…）：
      // 把每個選中的國家展開成所有已知寫法再放進 IN；
      // TRIM + COLLATE NOCASE 額外涵蓋前後空白與英文大小寫的差異
      final names = <String>{
        for (final c in countries) ...CountryNormalizer.aliasesOf(c),
      }.toList();
      final placeholders = List.filled(names.length, '?').join(',');
      conditions.add(
          'TRIM(${MarkerTable.colCountry}) COLLATE NOCASE IN ($placeholders)');
      args.addAll(names);
    }
    if (minRating != null) {
      conditions.add('${MarkerTable.colRating} >= ?');
      args.add(minRating);
    }
    if (startDate != null) {
      conditions.add('${MarkerTable.colCreatedAt} >= ?');
      args.add(startDate.millisecondsSinceEpoch);
    }
    if (endDate != null) {
      conditions.add('${MarkerTable.colCreatedAt} <= ?');
      args.add(endDate.millisecondsSinceEpoch);
    }
    if (categories != null && categories.isNotEmpty) {
      final placeholders = List.filled(categories.length, '?').join(',');
      conditions.add('${MarkerTable.colCategory} IN ($placeholders)');
      args.addAll(categories);
    }

    final rows = await db.query(
      MarkerTable.tableName,
      where: conditions.isEmpty ? null : conditions.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: '${MarkerTable.colCreatedAt} DESC',
    );
    return rows.map(MarkerModel.fromMap).toList();
  }

  /// 寫入資料庫前的共同出口：country 一律正規化為英文鍵
  /// （查不到對照時保留 trim 後的原字串）。所有標記寫入路徑都經過這裡。
  static Map<String, dynamic> _toDbMap(MarkerModel model) {
    final map = model.toMap();
    final raw = map[MarkerTable.colCountry] as String;
    map[MarkerTable.colCountry] = CountryNormalizer.normalize(raw) ?? raw;
    return map;
  }

  @override
  Future<void> insert(MarkerModel model) async {
    final db = await _db;
    await db.insert(
      MarkerTable.tableName,
      _toDbMap(model),
      conflictAlgorithm: ConflictAlgorithm.fail,
    );
  }

  @override
  Future<void> upsert(MarkerModel model) async {
    final db = await _db;
    await db.insert(
      MarkerTable.tableName,
      _toDbMap(model),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> update(MarkerModel model) async {
    final db = await _db;
    await db.update(
      MarkerTable.tableName,
      _toDbMap(model),
      where: '${MarkerTable.colId} = ?',
      whereArgs: [model.id],
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> delete(String id) async {
    final db = await _db;
    await db.delete(
      MarkerTable.tableName,
      where: '${MarkerTable.colId} = ?',
      whereArgs: [id],
    );
  }
}
