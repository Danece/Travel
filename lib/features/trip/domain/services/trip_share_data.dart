import '../../../../core/utils/country_normalizer.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../entities/trip_entity.dart';
import '../entities/trip_status.dart';
import '../entities/trip_stop_entity.dart';
import '../repositories/trip_repository.dart';
import 'trip_summary.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 旅程分享：資料整理（純資料物件 + 只讀取的組裝器，不依賴 UI）
// ══════════════════════════════════════════════════════════════════════════════
//
// 分享預覽頁、之後的圖片 / PDF 版面都只吃 TripShareData，不直接碰資料庫。
// - 達成率沿用旅後總結的 computeCompletion（已到達 ÷ 非略過總數），不另寫一份
// - 花費只在 includeExpenses 為 true 時填入；false 時 expenses 為 null，
//   整份資料不含任何金額欄位（旅程預算、地點預算一律不帶）

/// 單一停靠點
class TripShareStop {
  const TripShareStop({
    required this.order,
    required this.name,
    required this.countryLabel,
    required this.status,
    this.arrivedAt,
  });

  /// 當天的順序（1 起算）
  final int order;
  final String name;

  /// 國家顯示名稱（CountryNormalizer.displayName）；無法判斷時為 null
  final String? countryLabel;
  final StopStatus status;
  final DateTime? arrivedAt;
}

/// 一天的停靠點
class TripShareDay {
  const TripShareDay({
    required this.dayIndex,
    required this.date,
    required this.stops,
  });

  /// 第幾天（0 起算，顯示時 +1）
  final int dayIndex;

  /// 當天日期；旅程日期未設定時為 null
  final DateTime? date;

  /// 依當天順序排列；沒有安排時為空清單
  final List<TripShareStop> stops;
}

/// 花費（只在 includeExpenses 為 true 時存在）
class TripShareExpenses {
  const TripShareExpenses({
    required this.total,
    required this.currency,
    required this.categories,
  });

  final double total;
  final String currency;

  /// 分類占比（依金額由大到小，百分比加總 100）
  final List<CategoryShare> categories;
}

class TripShareData {
  const TripShareData({
    required this.tripName,
    required this.startDate,
    required this.endDate,
    required this.dayCount,
    required this.tripStatus,
    required this.days,
    required this.completion,
    required this.expenses,
  });

  final String tripName;
  final DateTime startDate;
  final DateTime endDate;

  /// 旅程實際天數（起訖日含頭尾）；日期未設定時為 0
  final int dayCount;
  final TripStatus tripStatus;
  final List<TripShareDay> days;

  /// 達成率：已到達 ÷ 非略過總數（沿用旅後總結的算法）
  final CompletionStats completion;

  /// 花費；未要求時為 null（不含任何金額）
  final TripShareExpenses? expenses;

  /// 全部停靠點數量
  int get stopCount => days.fold(0, (n, d) => n + d.stops.length);

  bool get hasStops => stopCount > 0;
}

/// 由 TripRepository 讀取並組裝 [TripShareData]。
///
/// 只呼叫讀取方法（getTripById / getStopsByTrip / getExpensesByTrip），不寫入任何資料。
/// 停靠點本身沒有國家欄位：取關聯標記（marker_id，否則 source_marker_id）的國家，
/// 都沒有時退回旅程的國家；標記只透過 [loadMarkers] 唯讀取得。
class TripShareDataBuilder {
  TripShareDataBuilder(this._repo, {this.loadMarkers});

  final TripRepository _repo;

  /// 讀取全部標記（唯讀）；未提供時停靠點國家一律使用旅程國家
  final Future<List<MarkerEntity>> Function()? loadMarkers;

  /// 旅程不存在時回傳 null
  Future<TripShareData?> build(
    String tripId, {
    bool includeExpenses = false,
    bool isEn = false,
  }) async {
    final trip = await _repo.getTripById(tripId);
    if (trip == null) return null;
    final stops = await _repo.getStopsByTrip(tripId);

    final markerCountries = <String, String>{};
    if (loadMarkers != null && stops.isNotEmpty) {
      for (final m in await loadMarkers!()) {
        markerCountries[m.id] = m.country;
      }
    }

    String? countryOf(TripStopEntity s) {
      final raw = markerCountries[s.markerId] ??
          markerCountries[s.sourceMarkerId] ??
          trip.country;
      if (raw == null || raw.trim().isEmpty) return null;
      return CountryNormalizer.displayName(raw, isEn: isEn);
    }

    TripShareExpenses? expenses;
    if (includeExpenses) {
      final stats =
          computeExpenseStats(await _repo.getExpensesByTrip(tripId), trip);
      expenses = TripShareExpenses(
        total: stats.total,
        currency: stats.currency,
        categories: stats.categories,
      );
    }

    return TripShareData(
      tripName: trip.name,
      startDate: trip.startDate,
      endDate: trip.endDate,
      dayCount: tripActualDays(trip),
      tripStatus: trip.status,
      days: _groupByDay(trip, stops, countryOf),
      completion: computeCompletion(stops, excludeSkipped: true),
      expenses: expenses,
    );
  }

  /// 依天分組：旅程每一天都列出（沒有停靠點的天為空清單），
  /// 超出旅程天數的停靠點也補上該天；同一天依 sort_order 排序
  static List<TripShareDay> _groupByDay(TripEntity trip,
      List<TripStopEntity> stops, String? Function(TripStopEntity) countryOf) {
    final days = tripActualDays(trip);
    var lastDay = days - 1;
    for (final s in stops) {
      if (s.dayIndex > lastDay) lastDay = s.dayIndex;
    }
    final hasDates = days > 0;
    return [
      for (var d = 0; d <= lastDay; d++)
        TripShareDay(
          dayIndex: d,
          date: hasDates
              ? DateTime(trip.startDate.year, trip.startDate.month,
                  trip.startDate.day + d)
              : null,
          stops: [
            for (final (i, s) in (stops.where((s) => s.dayIndex == d).toList()
                  ..sort((a, b) {
                    final c = a.sortOrder.compareTo(b.sortOrder);
                    return c != 0 ? c : a.id.compareTo(b.id);
                  }))
                .indexed)
              TripShareStop(
                order: i + 1,
                name: s.name,
                countryLabel: countryOf(s),
                status: s.status,
                arrivedAt: s.arrivedAt,
              ),
          ],
        ),
    ];
  }
}
