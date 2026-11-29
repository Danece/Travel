// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'trip_stop_entity.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$TripStopEntity {
  String get id;
  String get tripId;
  int get dayIndex; // 第幾天（0 起算）
  String? get plannedTime; // 預計時間，例如 "09:30"
  String get name;
  double get latitude;
  double get longitude;
  String? get category; // 沿用標記分類代碼，例如 'attraction'、'food'
  double? get budget;
  StopStatus get status;
  DateTime? get arrivedAt;
  ArrivalSource? get arrivalSource; // 抵達後建立 / 關聯的標記 id。
// 讀取時若該標記已被刪除，會視為 null（資料庫內容不改）。
  String? get markerId; // 從哪個標記複製而來（「從標記挑選」時寫入），用來避免重複加入
  String? get sourceMarkerId;
  int get sortOrder; // 同一天內的排列順序
  String? get note;

  /// Create a copy of TripStopEntity
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TripStopEntityCopyWith<TripStopEntity> get copyWith =>
      _$TripStopEntityCopyWithImpl<TripStopEntity>(
          this as TripStopEntity, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TripStopEntity &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.dayIndex, dayIndex) ||
                other.dayIndex == dayIndex) &&
            (identical(other.plannedTime, plannedTime) ||
                other.plannedTime == plannedTime) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.latitude, latitude) ||
                other.latitude == latitude) &&
            (identical(other.longitude, longitude) ||
                other.longitude == longitude) &&
            (identical(other.category, category) ||
                other.category == category) &&
            (identical(other.budget, budget) || other.budget == budget) &&
            (identical(other.status, status) || other.status == status) &&
            (identical(other.arrivedAt, arrivedAt) ||
                other.arrivedAt == arrivedAt) &&
            (identical(other.arrivalSource, arrivalSource) ||
                other.arrivalSource == arrivalSource) &&
            (identical(other.markerId, markerId) ||
                other.markerId == markerId) &&
            (identical(other.sourceMarkerId, sourceMarkerId) ||
                other.sourceMarkerId == sourceMarkerId) &&
            (identical(other.sortOrder, sortOrder) ||
                other.sortOrder == sortOrder) &&
            (identical(other.note, note) || other.note == note));
  }

  @override
  int get hashCode => Object.hash(
      runtimeType,
      id,
      tripId,
      dayIndex,
      plannedTime,
      name,
      latitude,
      longitude,
      category,
      budget,
      status,
      arrivedAt,
      arrivalSource,
      markerId,
      sourceMarkerId,
      sortOrder,
      note);

  @override
  String toString() {
    return 'TripStopEntity(id: $id, tripId: $tripId, dayIndex: $dayIndex, plannedTime: $plannedTime, name: $name, latitude: $latitude, longitude: $longitude, category: $category, budget: $budget, status: $status, arrivedAt: $arrivedAt, arrivalSource: $arrivalSource, markerId: $markerId, sourceMarkerId: $sourceMarkerId, sortOrder: $sortOrder, note: $note)';
  }
}

/// @nodoc
abstract mixin class $TripStopEntityCopyWith<$Res> {
  factory $TripStopEntityCopyWith(
          TripStopEntity value, $Res Function(TripStopEntity) _then) =
      _$TripStopEntityCopyWithImpl;
  @useResult
  $Res call(
      {String id,
      String tripId,
      int dayIndex,
      String? plannedTime,
      String name,
      double latitude,
      double longitude,
      String? category,
      double? budget,
      StopStatus status,
      DateTime? arrivedAt,
      ArrivalSource? arrivalSource,
      String? markerId,
      String? sourceMarkerId,
      int sortOrder,
      String? note});
}

/// @nodoc
class _$TripStopEntityCopyWithImpl<$Res>
    implements $TripStopEntityCopyWith<$Res> {
  _$TripStopEntityCopyWithImpl(this._self, this._then);

  final TripStopEntity _self;
  final $Res Function(TripStopEntity) _then;

  /// Create a copy of TripStopEntity
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? dayIndex = null,
    Object? plannedTime = freezed,
    Object? name = null,
    Object? latitude = null,
    Object? longitude = null,
    Object? category = freezed,
    Object? budget = freezed,
    Object? status = null,
    Object? arrivedAt = freezed,
    Object? arrivalSource = freezed,
    Object? markerId = freezed,
    Object? sourceMarkerId = freezed,
    Object? sortOrder = null,
    Object? note = freezed,
  }) {
    return _then(_self.copyWith(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      tripId: null == tripId
          ? _self.tripId
          : tripId // ignore: cast_nullable_to_non_nullable
              as String,
      dayIndex: null == dayIndex
          ? _self.dayIndex
          : dayIndex // ignore: cast_nullable_to_non_nullable
              as int,
      plannedTime: freezed == plannedTime
          ? _self.plannedTime
          : plannedTime // ignore: cast_nullable_to_non_nullable
              as String?,
      name: null == name
          ? _self.name
          : name // ignore: cast_nullable_to_non_nullable
              as String,
      latitude: null == latitude
          ? _self.latitude
          : latitude // ignore: cast_nullable_to_non_nullable
              as double,
      longitude: null == longitude
          ? _self.longitude
          : longitude // ignore: cast_nullable_to_non_nullable
              as double,
      category: freezed == category
          ? _self.category
          : category // ignore: cast_nullable_to_non_nullable
              as String?,
      budget: freezed == budget
          ? _self.budget
          : budget // ignore: cast_nullable_to_non_nullable
              as double?,
      status: null == status
          ? _self.status
          : status // ignore: cast_nullable_to_non_nullable
              as StopStatus,
      arrivedAt: freezed == arrivedAt
          ? _self.arrivedAt
          : arrivedAt // ignore: cast_nullable_to_non_nullable
              as DateTime?,
      arrivalSource: freezed == arrivalSource
          ? _self.arrivalSource
          : arrivalSource // ignore: cast_nullable_to_non_nullable
              as ArrivalSource?,
      markerId: freezed == markerId
          ? _self.markerId
          : markerId // ignore: cast_nullable_to_non_nullable
              as String?,
      sourceMarkerId: freezed == sourceMarkerId
          ? _self.sourceMarkerId
          : sourceMarkerId // ignore: cast_nullable_to_non_nullable
              as String?,
      sortOrder: null == sortOrder
          ? _self.sortOrder
          : sortOrder // ignore: cast_nullable_to_non_nullable
              as int,
      note: freezed == note
          ? _self.note
          : note // ignore: cast_nullable_to_non_nullable
              as String?,
    ));
  }
}

/// Adds pattern-matching-related methods to [TripStopEntity].
extension TripStopEntityPatterns on TripStopEntity {
  /// A variant of `map` that fallback to returning `orElse`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeMap<TResult extends Object?>(
    TResult Function(_TripStopEntity value)? $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _TripStopEntity() when $default != null:
        return $default(_that);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// Callbacks receives the raw object, upcasted.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case final Subclass2 value:
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult map<TResult extends Object?>(
    TResult Function(_TripStopEntity value) $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripStopEntity():
        return $default(_that);
    }
  }

  /// A variant of `map` that fallback to returning `null`.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case final Subclass value:
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? mapOrNull<TResult extends Object?>(
    TResult? Function(_TripStopEntity value)? $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripStopEntity() when $default != null:
        return $default(_that);
      case _:
        return null;
    }
  }

  /// A variant of `when` that fallback to an `orElse` callback.
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return orElse();
  /// }
  /// ```

  @optionalTypeArgs
  TResult maybeWhen<TResult extends Object?>(
    TResult Function(
            String id,
            String tripId,
            int dayIndex,
            String? plannedTime,
            String name,
            double latitude,
            double longitude,
            String? category,
            double? budget,
            StopStatus status,
            DateTime? arrivedAt,
            ArrivalSource? arrivalSource,
            String? markerId,
            String? sourceMarkerId,
            int sortOrder,
            String? note)?
        $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _TripStopEntity() when $default != null:
        return $default(
            _that.id,
            _that.tripId,
            _that.dayIndex,
            _that.plannedTime,
            _that.name,
            _that.latitude,
            _that.longitude,
            _that.category,
            _that.budget,
            _that.status,
            _that.arrivedAt,
            _that.arrivalSource,
            _that.markerId,
            _that.sourceMarkerId,
            _that.sortOrder,
            _that.note);
      case _:
        return orElse();
    }
  }

  /// A `switch`-like method, using callbacks.
  ///
  /// As opposed to `map`, this offers destructuring.
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case Subclass2(:final field2):
  ///     return ...;
  /// }
  /// ```

  @optionalTypeArgs
  TResult when<TResult extends Object?>(
    TResult Function(
            String id,
            String tripId,
            int dayIndex,
            String? plannedTime,
            String name,
            double latitude,
            double longitude,
            String? category,
            double? budget,
            StopStatus status,
            DateTime? arrivedAt,
            ArrivalSource? arrivalSource,
            String? markerId,
            String? sourceMarkerId,
            int sortOrder,
            String? note)
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripStopEntity():
        return $default(
            _that.id,
            _that.tripId,
            _that.dayIndex,
            _that.plannedTime,
            _that.name,
            _that.latitude,
            _that.longitude,
            _that.category,
            _that.budget,
            _that.status,
            _that.arrivedAt,
            _that.arrivalSource,
            _that.markerId,
            _that.sourceMarkerId,
            _that.sortOrder,
            _that.note);
    }
  }

  /// A variant of `when` that fallback to returning `null`
  ///
  /// It is equivalent to doing:
  /// ```dart
  /// switch (sealedClass) {
  ///   case Subclass(:final field):
  ///     return ...;
  ///   case _:
  ///     return null;
  /// }
  /// ```

  @optionalTypeArgs
  TResult? whenOrNull<TResult extends Object?>(
    TResult? Function(
            String id,
            String tripId,
            int dayIndex,
            String? plannedTime,
            String name,
            double latitude,
            double longitude,
            String? category,
            double? budget,
            StopStatus status,
            DateTime? arrivedAt,
            ArrivalSource? arrivalSource,
            String? markerId,
            String? sourceMarkerId,
            int sortOrder,
            String? note)?
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripStopEntity() when $default != null:
        return $default(
            _that.id,
            _that.tripId,
            _that.dayIndex,
            _that.plannedTime,
            _that.name,
            _that.latitude,
            _that.longitude,
            _that.category,
            _that.budget,
            _that.status,
            _that.arrivedAt,
            _that.arrivalSource,
            _that.markerId,
            _that.sourceMarkerId,
            _that.sortOrder,
            _that.note);
      case _:
        return null;
    }
  }
}

/// @nodoc

class _TripStopEntity implements TripStopEntity {
  const _TripStopEntity(
      {required this.id,
      required this.tripId,
      required this.dayIndex,
      this.plannedTime,
      required this.name,
      required this.latitude,
      required this.longitude,
      this.category,
      this.budget,
      this.status = StopStatus.pending,
      this.arrivedAt,
      this.arrivalSource,
      this.markerId,
      this.sourceMarkerId,
      this.sortOrder = 0,
      this.note});

  @override
  final String id;
  @override
  final String tripId;
  @override
  final int dayIndex;
// 第幾天（0 起算）
  @override
  final String? plannedTime;
// 預計時間，例如 "09:30"
  @override
  final String name;
  @override
  final double latitude;
  @override
  final double longitude;
  @override
  final String? category;
// 沿用標記分類代碼，例如 'attraction'、'food'
  @override
  final double? budget;
  @override
  @JsonKey()
  final StopStatus status;
  @override
  final DateTime? arrivedAt;
  @override
  final ArrivalSource? arrivalSource;
// 抵達後建立 / 關聯的標記 id。
// 讀取時若該標記已被刪除，會視為 null（資料庫內容不改）。
  @override
  final String? markerId;
// 從哪個標記複製而來（「從標記挑選」時寫入），用來避免重複加入
  @override
  final String? sourceMarkerId;
  @override
  @JsonKey()
  final int sortOrder;
// 同一天內的排列順序
  @override
  final String? note;

  /// Create a copy of TripStopEntity
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$TripStopEntityCopyWith<_TripStopEntity> get copyWith =>
      __$TripStopEntityCopyWithImpl<_TripStopEntity>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _TripStopEntity &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.dayIndex, dayIndex) ||
                other.dayIndex == dayIndex) &&
            (identical(other.plannedTime, plannedTime) ||
                other.plannedTime == plannedTime) &&
            (identical(other.name, name) || other.name == name) &&
            (identical(other.latitude, latitude) ||
                other.latitude == latitude) &&
            (identical(other.longitude, longitude) ||
                other.longitude == longitude) &&
            (identical(other.category, category) ||
                other.category == category) &&
            (identical(other.budget, budget) || other.budget == budget) &&
            (identical(other.status, status) || other.status == status) &&
            (identical(other.arrivedAt, arrivedAt) ||
                other.arrivedAt == arrivedAt) &&
            (identical(other.arrivalSource, arrivalSource) ||
                other.arrivalSource == arrivalSource) &&
            (identical(other.markerId, markerId) ||
                other.markerId == markerId) &&
            (identical(other.sourceMarkerId, sourceMarkerId) ||
                other.sourceMarkerId == sourceMarkerId) &&
            (identical(other.sortOrder, sortOrder) ||
                other.sortOrder == sortOrder) &&
            (identical(other.note, note) || other.note == note));
  }

  @override
  int get hashCode => Object.hash(
      runtimeType,
      id,
      tripId,
      dayIndex,
      plannedTime,
      name,
      latitude,
      longitude,
      category,
      budget,
      status,
      arrivedAt,
      arrivalSource,
      markerId,
      sourceMarkerId,
      sortOrder,
      note);

  @override
  String toString() {
    return 'TripStopEntity(id: $id, tripId: $tripId, dayIndex: $dayIndex, plannedTime: $plannedTime, name: $name, latitude: $latitude, longitude: $longitude, category: $category, budget: $budget, status: $status, arrivedAt: $arrivedAt, arrivalSource: $arrivalSource, markerId: $markerId, sourceMarkerId: $sourceMarkerId, sortOrder: $sortOrder, note: $note)';
  }
}

/// @nodoc
abstract mixin class _$TripStopEntityCopyWith<$Res>
    implements $TripStopEntityCopyWith<$Res> {
  factory _$TripStopEntityCopyWith(
          _TripStopEntity value, $Res Function(_TripStopEntity) _then) =
      __$TripStopEntityCopyWithImpl;
  @override
  @useResult
  $Res call(
      {String id,
      String tripId,
      int dayIndex,
      String? plannedTime,
      String name,
      double latitude,
      double longitude,
      String? category,
      double? budget,
      StopStatus status,
      DateTime? arrivedAt,
      ArrivalSource? arrivalSource,
      String? markerId,
      String? sourceMarkerId,
      int sortOrder,
      String? note});
}

/// @nodoc
class __$TripStopEntityCopyWithImpl<$Res>
    implements _$TripStopEntityCopyWith<$Res> {
  __$TripStopEntityCopyWithImpl(this._self, this._then);

  final _TripStopEntity _self;
  final $Res Function(_TripStopEntity) _then;

  /// Create a copy of TripStopEntity
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? dayIndex = null,
    Object? plannedTime = freezed,
    Object? name = null,
    Object? latitude = null,
    Object? longitude = null,
    Object? category = freezed,
    Object? budget = freezed,
    Object? status = null,
    Object? arrivedAt = freezed,
    Object? arrivalSource = freezed,
    Object? markerId = freezed,
    Object? sourceMarkerId = freezed,
    Object? sortOrder = null,
    Object? note = freezed,
  }) {
    return _then(_TripStopEntity(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      tripId: null == tripId
          ? _self.tripId
          : tripId // ignore: cast_nullable_to_non_nullable
              as String,
      dayIndex: null == dayIndex
          ? _self.dayIndex
          : dayIndex // ignore: cast_nullable_to_non_nullable
              as int,
      plannedTime: freezed == plannedTime
          ? _self.plannedTime
          : plannedTime // ignore: cast_nullable_to_non_nullable
              as String?,
      name: null == name
          ? _self.name
          : name // ignore: cast_nullable_to_non_nullable
              as String,
      latitude: null == latitude
          ? _self.latitude
          : latitude // ignore: cast_nullable_to_non_nullable
              as double,
      longitude: null == longitude
          ? _self.longitude
          : longitude // ignore: cast_nullable_to_non_nullable
              as double,
      category: freezed == category
          ? _self.category
          : category // ignore: cast_nullable_to_non_nullable
              as String?,
      budget: freezed == budget
          ? _self.budget
          : budget // ignore: cast_nullable_to_non_nullable
              as double?,
      status: null == status
          ? _self.status
          : status // ignore: cast_nullable_to_non_nullable
              as StopStatus,
      arrivedAt: freezed == arrivedAt
          ? _self.arrivedAt
          : arrivedAt // ignore: cast_nullable_to_non_nullable
              as DateTime?,
      arrivalSource: freezed == arrivalSource
          ? _self.arrivalSource
          : arrivalSource // ignore: cast_nullable_to_non_nullable
              as ArrivalSource?,
      markerId: freezed == markerId
          ? _self.markerId
          : markerId // ignore: cast_nullable_to_non_nullable
              as String?,
      sourceMarkerId: freezed == sourceMarkerId
          ? _self.sourceMarkerId
          : sourceMarkerId // ignore: cast_nullable_to_non_nullable
              as String?,
      sortOrder: null == sortOrder
          ? _self.sortOrder
          : sortOrder // ignore: cast_nullable_to_non_nullable
              as int,
      note: freezed == note
          ? _self.note
          : note // ignore: cast_nullable_to_non_nullable
              as String?,
    ));
  }
}

// dart format on
