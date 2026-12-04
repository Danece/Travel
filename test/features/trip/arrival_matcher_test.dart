// b. arrival_matcher：自動判定到達的配對規則（純函式）
//
// 門檻內外、日期在範圍外、source_marker_id 排除、同日優先、距離最近、
// 已綁定的標記不重複、旅程狀態為 done 時不比對、多個地點同距離時依 sort_order，
// 以及「重新比對」逐一配對時地點與標記不重複使用。

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/services/arrival_matcher.dart';

// 基準點（宜蘭）；緯度每 0.001 度約 111 公尺
const _lat = 24.75;
const _lng = 121.75;

TripEntity _trip(String id,
        {TripStatus status = TripStatus.planning,
        DateTime? start,
        DateTime? end}) =>
    TripEntity(
      id: id,
      name: '旅程 $id',
      startDate: start ?? DateTime(2026, 12, 1),
      endDate: end ?? DateTime(2026, 12, 3),
      status: status,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );

TripStopEntity _stop(String id, String tripId,
        {int day = 0,
        double dLat = 0,
        int order = 0,
        StopStatus status = StopStatus.pending,
        String? markerId,
        String? sourceMarkerId}) =>
    TripStopEntity(
      id: id,
      tripId: tripId,
      dayIndex: day,
      name: '地點 $id',
      latitude: _lat + dLat,
      longitude: _lng,
      status: status,
      markerId: markerId,
      sourceMarkerId: sourceMarkerId,
      sortOrder: order,
    );

MarkerEntity _marker(String id, DateTime at, {double dLat = 0}) => MarkerEntity(
      id: id,
      title: '標記 $id',
      country: 'Taiwan',
      createdAt: at,
      latitude: _lat + dLat,
      longitude: _lng,
      rating: 4,
    );

ArrivalCandidateTrip _c(TripEntity trip, List<TripStopEntity> stops) =>
    ArrivalCandidateTrip(trip: trip, stops: stops);

void main() {
  final day0 = DateTime(2026, 12, 1, 10, 30);
  final day1 = DateTime(2026, 12, 2, 23, 59);

  ArrivalMatch? match(MarkerEntity m, List<ArrivalCandidateTrip> trips,
          {double threshold = 150, Set<String> bound = const {}}) =>
      findArrivalMatch(
          marker: m,
          candidateTrips: trips,
          thresholdMeters: threshold,
          boundMarkerIds: bound);

  group('門檻', () {
    final t = _trip('t');
    test('約 111 公尺：門檻 150 內配對、門檻 100 外不配對', () {
      final trips = [_c(t, [_stop('s', 't', dLat: 0.001)])];
      final m = _marker('m', day0);
      final r = match(m, trips);
      expect(r?.stop.id, 's');
      expect(r!.distanceMeters, closeTo(111.2, 1));
      expect(match(m, trips, threshold: 100), isNull);
    });

    test('距離剛好等於門檻 → 配對（≤）', () {
      final trips = [_c(t, [_stop('s', 't', dLat: 0.001)])];
      final m = _marker('m', day0);
      final d = match(m, trips)!.distanceMeters;
      expect(match(m, trips, threshold: d)?.stop.id, 's');
    });
  });

  group('日期', () {
    final t = _trip('t'); // 12/01 ~ 12/03
    final trips = [_c(t, [_stop('s', 't')])];

    test('起訖日（含頭尾，任何時刻）都算在範圍內', () {
      expect(match(_marker('a', DateTime(2026, 12, 1, 0, 0)), trips), isNotNull);
      expect(match(_marker('b', DateTime(2026, 12, 3, 23, 59, 59)), trips),
          isNotNull);
    });

    test('開始前一天、結束後一天 → 不配對', () {
      expect(match(_marker('a', DateTime(2026, 11, 30, 23, 59)), trips), isNull);
      expect(match(_marker('b', DateTime(2026, 12, 4)), trips), isNull);
    });
  });

  test('標記 id 等於地點的 source_marker_id → 排除', () {
    final t = _trip('t');
    final trips = [
      _c(t, [_stop('s', 't', sourceMarkerId: 'm')])
    ];
    expect(match(_marker('m', day0), trips), isNull);
    expect(match(_marker('other', day0), trips)?.stop.id, 's');
  });

  test('地點狀態不是 pending（已到達、略過）→ 不配對', () {
    final t = _trip('t');
    final trips = [
      _c(t, [
        _stop('a', 't', status: StopStatus.arrived),
        _stop('b', 't', status: StopStatus.skipped),
      ])
    ];
    expect(match(_marker('m', day0), trips), isNull);
  });

  test('同日優先：較遠但同一天的地點勝過較近但不同天的地點', () {
    final t = _trip('t');
    final trips = [
      _c(t, [
        _stop('near-day0', 't', day: 0, dLat: 0),
        _stop('far-day1', 't', day: 1, dLat: 0.001),
      ])
    ];
    final r = match(_marker('m', day1), trips); // 標記在 Day 1（12/02）
    expect(r?.stop.id, 'far-day1');
    expect(r!.sameDay, isTrue);
  });

  test('同樣不是同一天時，距離最近者勝出', () {
    final t = _trip('t');
    final trips = [
      _c(t, [
        _stop('far', 't', day: 2, dLat: 0.0008),
        _stop('near', 't', day: 2, dLat: 0.0002, order: 5),
      ])
    ];
    final r = match(_marker('m', day0), trips);
    expect(r?.stop.id, 'near');
    expect(r!.sameDay, isFalse);
  });

  test('多個地點同距離時依 sort_order 較小者', () {
    final t = _trip('t');
    final trips = [
      _c(t, [
        _stop('second', 't', order: 2),
        _stop('first', 't', order: 1),
        _stop('third', 't', order: 3),
      ])
    ];
    expect(match(_marker('m', day0), trips)?.stop.id, 'first');
  });

  group('已綁定的標記不重複', () {
    test('候選地點中已有 marker_id 等於此標記 → 不配對', () {
      final t = _trip('t');
      final trips = [
        _c(t, [
          _stop('bound', 't', status: StopStatus.arrived, markerId: 'm'),
          _stop('free', 't'),
        ])
      ];
      expect(match(_marker('m', day0), trips), isNull);
    });

    test('其他旅程（boundMarkerIds）已綁定 → 不配對', () {
      final trips = [_c(_trip('t'), [_stop('s', 't')])];
      expect(match(_marker('m', day0), trips, bound: {'m'}), isNull);
    });
  });

  group('旅程狀態', () {
    test('done → 不比對', () {
      final trips = [
        _c(_trip('t', status: TripStatus.done), [_stop('s', 't')])
      ];
      expect(match(_marker('m', day0), trips), isNull);
    });

    test('planning、ongoing → 比對', () {
      for (final status in [TripStatus.planning, TripStatus.ongoing]) {
        final trips = [_c(_trip('t', status: status), [_stop('s', 't')])];
        expect(match(_marker('m', day0), trips)?.stop.id, 's',
            reason: status.name);
      }
    });

    test('多個旅程：只在日期範圍內的旅程中找', () {
      final trips = [
        _c(_trip('dec', start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 3)),
            [_stop('dec-s', 'dec', dLat: 0.0005)]),
        _c(_trip('jan', start: DateTime(2027, 1, 1), end: DateTime(2027, 1, 3)),
            [_stop('jan-s', 'jan')]),
      ];
      expect(match(_marker('m', day0), trips)?.stop.id, 'dec-s');
    });
  });

  test('day_index 從 0 起算：旅程開始日為 Day 0', () {
    final t = _trip('t');
    expect(tripDayOffset(t, DateTime(2026, 12, 1, 23)), 0);
    expect(tripDayOffset(t, DateTime(2026, 12, 3, 1)), 2);
  });

  group('planArrivalMatches（重新比對）', () {
    test('依日期由早到晚；配對過的地點與標記不再使用', () {
      final t = _trip('t');
      final trips = [
        _c(t, [
          _stop('a', 't', day: 0, order: 0),
          _stop('b', 't', day: 0, order: 1),
        ])
      ];
      // 三個標記都在同一點：較晚的 late 只剩 b、更晚的 later 沒有地點可配
      final r = planArrivalMatches(
        markers: [
          _marker('later', DateTime(2026, 12, 1, 12)),
          _marker('early', DateTime(2026, 12, 1, 8)),
          _marker('late', DateTime(2026, 12, 1, 10)),
        ],
        candidateTrips: trips,
        thresholdMeters: 150,
      );
      expect([for (final m in r) '${m.marker.id}→${m.stop.id}'],
          ['early→a', 'late→b']);
    });

    test('已綁定的標記與範圍外的標記略過', () {
      final trips = [_c(_trip('t'), [_stop('s', 't')])];
      final r = planArrivalMatches(
        markers: [
          _marker('bound', day0),
          _marker('outside', DateTime(2027, 1, 1)),
          _marker('ok', day1),
        ],
        candidateTrips: trips,
        thresholdMeters: 150,
        boundMarkerIds: {'bound'},
      );
      expect(r.single.marker.id, 'ok');
    });
  });
}
