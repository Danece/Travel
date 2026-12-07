// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'trip_expense_entity.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$TripExpenseEntity {
  String get id;
  String get tripId; // 關聯的地點；地點被刪除時資料庫會自動設為 NULL，花費本身保留
  String? get stopId;
  double get amount;
  String? get category;
  String? get note;
  DateTime get spentAt;

  /// Create a copy of TripExpenseEntity
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  $TripExpenseEntityCopyWith<TripExpenseEntity> get copyWith =>
      _$TripExpenseEntityCopyWithImpl<TripExpenseEntity>(
          this as TripExpenseEntity, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is TripExpenseEntity &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.stopId, stopId) || other.stopId == stopId) &&
            (identical(other.amount, amount) || other.amount == amount) &&
            (identical(other.category, category) ||
                other.category == category) &&
            (identical(other.note, note) || other.note == note) &&
            (identical(other.spentAt, spentAt) || other.spentAt == spentAt));
  }

  @override
  int get hashCode => Object.hash(
      runtimeType, id, tripId, stopId, amount, category, note, spentAt);

  @override
  String toString() {
    return 'TripExpenseEntity(id: $id, tripId: $tripId, stopId: $stopId, amount: $amount, category: $category, note: $note, spentAt: $spentAt)';
  }
}

/// @nodoc
abstract mixin class $TripExpenseEntityCopyWith<$Res> {
  factory $TripExpenseEntityCopyWith(
          TripExpenseEntity value, $Res Function(TripExpenseEntity) _then) =
      _$TripExpenseEntityCopyWithImpl;
  @useResult
  $Res call(
      {String id,
      String tripId,
      String? stopId,
      double amount,
      String? category,
      String? note,
      DateTime spentAt});
}

/// @nodoc
class _$TripExpenseEntityCopyWithImpl<$Res>
    implements $TripExpenseEntityCopyWith<$Res> {
  _$TripExpenseEntityCopyWithImpl(this._self, this._then);

  final TripExpenseEntity _self;
  final $Res Function(TripExpenseEntity) _then;

  /// Create a copy of TripExpenseEntity
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? stopId = freezed,
    Object? amount = null,
    Object? category = freezed,
    Object? note = freezed,
    Object? spentAt = null,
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
      stopId: freezed == stopId
          ? _self.stopId
          : stopId // ignore: cast_nullable_to_non_nullable
              as String?,
      amount: null == amount
          ? _self.amount
          : amount // ignore: cast_nullable_to_non_nullable
              as double,
      category: freezed == category
          ? _self.category
          : category // ignore: cast_nullable_to_non_nullable
              as String?,
      note: freezed == note
          ? _self.note
          : note // ignore: cast_nullable_to_non_nullable
              as String?,
      spentAt: null == spentAt
          ? _self.spentAt
          : spentAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
    ));
  }
}

/// Adds pattern-matching-related methods to [TripExpenseEntity].
extension TripExpenseEntityPatterns on TripExpenseEntity {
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
    TResult Function(_TripExpenseEntity value)? $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _TripExpenseEntity() when $default != null:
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
    TResult Function(_TripExpenseEntity value) $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripExpenseEntity():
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
    TResult? Function(_TripExpenseEntity value)? $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripExpenseEntity() when $default != null:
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
    TResult Function(String id, String tripId, String? stopId, double amount,
            String? category, String? note, DateTime spentAt)?
        $default, {
    required TResult orElse(),
  }) {
    final _that = this;
    switch (_that) {
      case _TripExpenseEntity() when $default != null:
        return $default(_that.id, _that.tripId, _that.stopId, _that.amount,
            _that.category, _that.note, _that.spentAt);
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
    TResult Function(String id, String tripId, String? stopId, double amount,
            String? category, String? note, DateTime spentAt)
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripExpenseEntity():
        return $default(_that.id, _that.tripId, _that.stopId, _that.amount,
            _that.category, _that.note, _that.spentAt);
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
    TResult? Function(String id, String tripId, String? stopId, double amount,
            String? category, String? note, DateTime spentAt)?
        $default,
  ) {
    final _that = this;
    switch (_that) {
      case _TripExpenseEntity() when $default != null:
        return $default(_that.id, _that.tripId, _that.stopId, _that.amount,
            _that.category, _that.note, _that.spentAt);
      case _:
        return null;
    }
  }
}

/// @nodoc

class _TripExpenseEntity implements TripExpenseEntity {
  const _TripExpenseEntity(
      {required this.id,
      required this.tripId,
      this.stopId,
      required this.amount,
      this.category,
      this.note,
      required this.spentAt});

  @override
  final String id;
  @override
  final String tripId;
// 關聯的地點；地點被刪除時資料庫會自動設為 NULL，花費本身保留
  @override
  final String? stopId;
  @override
  final double amount;
  @override
  final String? category;
  @override
  final String? note;
  @override
  final DateTime spentAt;

  /// Create a copy of TripExpenseEntity
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  @pragma('vm:prefer-inline')
  _$TripExpenseEntityCopyWith<_TripExpenseEntity> get copyWith =>
      __$TripExpenseEntityCopyWithImpl<_TripExpenseEntity>(this, _$identity);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _TripExpenseEntity &&
            (identical(other.id, id) || other.id == id) &&
            (identical(other.tripId, tripId) || other.tripId == tripId) &&
            (identical(other.stopId, stopId) || other.stopId == stopId) &&
            (identical(other.amount, amount) || other.amount == amount) &&
            (identical(other.category, category) ||
                other.category == category) &&
            (identical(other.note, note) || other.note == note) &&
            (identical(other.spentAt, spentAt) || other.spentAt == spentAt));
  }

  @override
  int get hashCode => Object.hash(
      runtimeType, id, tripId, stopId, amount, category, note, spentAt);

  @override
  String toString() {
    return 'TripExpenseEntity(id: $id, tripId: $tripId, stopId: $stopId, amount: $amount, category: $category, note: $note, spentAt: $spentAt)';
  }
}

/// @nodoc
abstract mixin class _$TripExpenseEntityCopyWith<$Res>
    implements $TripExpenseEntityCopyWith<$Res> {
  factory _$TripExpenseEntityCopyWith(
          _TripExpenseEntity value, $Res Function(_TripExpenseEntity) _then) =
      __$TripExpenseEntityCopyWithImpl;
  @override
  @useResult
  $Res call(
      {String id,
      String tripId,
      String? stopId,
      double amount,
      String? category,
      String? note,
      DateTime spentAt});
}

/// @nodoc
class __$TripExpenseEntityCopyWithImpl<$Res>
    implements _$TripExpenseEntityCopyWith<$Res> {
  __$TripExpenseEntityCopyWithImpl(this._self, this._then);

  final _TripExpenseEntity _self;
  final $Res Function(_TripExpenseEntity) _then;

  /// Create a copy of TripExpenseEntity
  /// with the given fields replaced by the non-null parameter values.
  @override
  @pragma('vm:prefer-inline')
  $Res call({
    Object? id = null,
    Object? tripId = null,
    Object? stopId = freezed,
    Object? amount = null,
    Object? category = freezed,
    Object? note = freezed,
    Object? spentAt = null,
  }) {
    return _then(_TripExpenseEntity(
      id: null == id
          ? _self.id
          : id // ignore: cast_nullable_to_non_nullable
              as String,
      tripId: null == tripId
          ? _self.tripId
          : tripId // ignore: cast_nullable_to_non_nullable
              as String,
      stopId: freezed == stopId
          ? _self.stopId
          : stopId // ignore: cast_nullable_to_non_nullable
              as String?,
      amount: null == amount
          ? _self.amount
          : amount // ignore: cast_nullable_to_non_nullable
              as double,
      category: freezed == category
          ? _self.category
          : category // ignore: cast_nullable_to_non_nullable
              as String?,
      note: freezed == note
          ? _self.note
          : note // ignore: cast_nullable_to_non_nullable
              as String?,
      spentAt: null == spentAt
          ? _self.spentAt
          : spentAt // ignore: cast_nullable_to_non_nullable
              as DateTime,
    ));
  }
}

// dart format on
