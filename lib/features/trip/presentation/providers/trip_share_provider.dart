import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/services/trip_share_data.dart';
import 'trip_arrival_coordinator.dart';
import 'trip_provider.dart';

/// 分享資料的參數：旅程、是否含花費、顯示語言（國家名稱用）
typedef TripShareArgs = ({String tripId, bool includeExpenses, bool isEn});

/// 分享預覽用的資料（只讀取）。
///
/// 監看旅程、地點（以及需要時的花費）：在其他頁面修改後回到分享頁會自動更新。
/// 花費開關關閉時不讀取花費，產出的資料也不含任何金額。
final tripShareDataProvider = FutureProvider.autoDispose
    .family<TripShareData?, TripShareArgs>((ref, args) async {
  await ref.watch(tripDetailProvider(args.tripId).future);
  await ref.watch(tripStopsProvider(args.tripId).future);
  if (args.includeExpenses) {
    await ref.watch(tripExpensesProvider(args.tripId).future);
  }
  return TripShareDataBuilder(
    ref.watch(tripRepositoryProvider),
    loadMarkers: ref.read(arrivalMarkerReaderProvider),
  ).build(args.tripId,
      includeExpenses: args.includeExpenses, isEn: args.isEn);
});
