import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../marker/domain/entities/marker_entity.dart';
import '../../domain/services/trip_summary.dart';
import 'trip_arrival_coordinator.dart';
import 'trip_provider.dart';

/// 總結頁「計畫外到訪」：旅程起訖日內建立、沒有綁定任何地點的標記。
///
/// 只讀取標記（arrivalMarkerReaderProvider）與已綁定的標記 id，不寫入任何資料。
/// 監看地點清單：地點狀態改變（綁定 / 解除綁定）時重新計算。
final tripUnplannedVisitsProvider = FutureProvider.autoDispose
    .family<List<MarkerEntity>, String>((ref, tripId) async {
  await ref.watch(tripStopsProvider(tripId).future);
  final repo = ref.watch(tripRepositoryProvider);
  final trip = await repo.getTripById(tripId);
  if (trip == null) return const [];
  final markers = await ref.read(arrivalMarkerReaderProvider)();
  return unplannedVisits(markers, trip, await repo.getBoundMarkerIds());
});
