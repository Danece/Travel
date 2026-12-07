// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'trip_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$tripRepositoryHash() => r'ff37a006adbc8b9dd13c19ffc8799fe01c1af074';

/// 測試時可用 overrideWithValue 換成指向暫存資料庫的 repository
///
/// Copied from [tripRepository].
@ProviderFor(tripRepository)
final tripRepositoryProvider = Provider<TripRepository>.internal(
  tripRepository,
  name: r'tripRepositoryProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$tripRepositoryHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef TripRepositoryRef = ProviderRef<TripRepository>;
String _$tripListHash() => r'c2b43c994ade80b96a3ac0873210546beb4c303c';

/// 全部旅程（依開始日期新到舊）
///
/// Copied from [tripList].
@ProviderFor(tripList)
final tripListProvider = AutoDisposeFutureProvider<List<TripEntity>>.internal(
  tripList,
  name: r'tripListProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$tripListHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef TripListRef = AutoDisposeFutureProviderRef<List<TripEntity>>;
String _$tripDetailHash() => r'efe4bd624156c8f158ebfadd5b4f8208cadc47e6';

/// Copied from Dart SDK
class _SystemHash {
  _SystemHash._();

  static int combine(int hash, int value) {
    // ignore: parameter_assignments
    hash = 0x1fffffff & (hash + value);
    // ignore: parameter_assignments
    hash = 0x1fffffff & (hash + ((0x0007ffff & hash) << 10));
    return hash ^ (hash >> 6);
  }

  static int finish(int hash) {
    // ignore: parameter_assignments
    hash = 0x1fffffff & (hash + ((0x03ffffff & hash) << 3));
    // ignore: parameter_assignments
    hash = hash ^ (hash >> 11);
    return 0x1fffffff & (hash + ((0x00003fff & hash) << 15));
  }
}

/// 單一旅程；找不到時為 null
///
/// Copied from [tripDetail].
@ProviderFor(tripDetail)
const tripDetailProvider = TripDetailFamily();

/// 單一旅程；找不到時為 null
///
/// Copied from [tripDetail].
class TripDetailFamily extends Family<AsyncValue<TripEntity?>> {
  /// 單一旅程；找不到時為 null
  ///
  /// Copied from [tripDetail].
  const TripDetailFamily();

  /// 單一旅程；找不到時為 null
  ///
  /// Copied from [tripDetail].
  TripDetailProvider call(
    String tripId,
  ) {
    return TripDetailProvider(
      tripId,
    );
  }

  @override
  TripDetailProvider getProviderOverride(
    covariant TripDetailProvider provider,
  ) {
    return call(
      provider.tripId,
    );
  }

  static const Iterable<ProviderOrFamily>? _dependencies = null;

  @override
  Iterable<ProviderOrFamily>? get dependencies => _dependencies;

  static const Iterable<ProviderOrFamily>? _allTransitiveDependencies = null;

  @override
  Iterable<ProviderOrFamily>? get allTransitiveDependencies =>
      _allTransitiveDependencies;

  @override
  String? get name => r'tripDetailProvider';
}

/// 單一旅程；找不到時為 null
///
/// Copied from [tripDetail].
class TripDetailProvider extends AutoDisposeFutureProvider<TripEntity?> {
  /// 單一旅程；找不到時為 null
  ///
  /// Copied from [tripDetail].
  TripDetailProvider(
    String tripId,
  ) : this._internal(
          (ref) => tripDetail(
            ref as TripDetailRef,
            tripId,
          ),
          from: tripDetailProvider,
          name: r'tripDetailProvider',
          debugGetCreateSourceHash:
              const bool.fromEnvironment('dart.vm.product')
                  ? null
                  : _$tripDetailHash,
          dependencies: TripDetailFamily._dependencies,
          allTransitiveDependencies:
              TripDetailFamily._allTransitiveDependencies,
          tripId: tripId,
        );

  TripDetailProvider._internal(
    super._createNotifier, {
    required super.name,
    required super.dependencies,
    required super.allTransitiveDependencies,
    required super.debugGetCreateSourceHash,
    required super.from,
    required this.tripId,
  }) : super.internal();

  final String tripId;

  @override
  Override overrideWith(
    FutureOr<TripEntity?> Function(TripDetailRef provider) create,
  ) {
    return ProviderOverride(
      origin: this,
      override: TripDetailProvider._internal(
        (ref) => create(ref as TripDetailRef),
        from: from,
        name: null,
        dependencies: null,
        allTransitiveDependencies: null,
        debugGetCreateSourceHash: null,
        tripId: tripId,
      ),
    );
  }

  @override
  AutoDisposeFutureProviderElement<TripEntity?> createElement() {
    return _TripDetailProviderElement(this);
  }

  @override
  bool operator ==(Object other) {
    return other is TripDetailProvider && other.tripId == tripId;
  }

  @override
  int get hashCode {
    var hash = _SystemHash.combine(0, runtimeType.hashCode);
    hash = _SystemHash.combine(hash, tripId.hashCode);

    return _SystemHash.finish(hash);
  }
}

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
mixin TripDetailRef on AutoDisposeFutureProviderRef<TripEntity?> {
  /// The parameter `tripId` of this provider.
  String get tripId;
}

class _TripDetailProviderElement
    extends AutoDisposeFutureProviderElement<TripEntity?> with TripDetailRef {
  _TripDetailProviderElement(super.provider);

  @override
  String get tripId => (origin as TripDetailProvider).tripId;
}

String _$tripStopsHash() => r'db754ff861641987d57ac85b85366879a77fdc0e';

/// 某旅程的全部地點（依天數、順序）
///
/// Copied from [tripStops].
@ProviderFor(tripStops)
const tripStopsProvider = TripStopsFamily();

/// 某旅程的全部地點（依天數、順序）
///
/// Copied from [tripStops].
class TripStopsFamily extends Family<AsyncValue<List<TripStopEntity>>> {
  /// 某旅程的全部地點（依天數、順序）
  ///
  /// Copied from [tripStops].
  const TripStopsFamily();

  /// 某旅程的全部地點（依天數、順序）
  ///
  /// Copied from [tripStops].
  TripStopsProvider call(
    String tripId,
  ) {
    return TripStopsProvider(
      tripId,
    );
  }

  @override
  TripStopsProvider getProviderOverride(
    covariant TripStopsProvider provider,
  ) {
    return call(
      provider.tripId,
    );
  }

  static const Iterable<ProviderOrFamily>? _dependencies = null;

  @override
  Iterable<ProviderOrFamily>? get dependencies => _dependencies;

  static const Iterable<ProviderOrFamily>? _allTransitiveDependencies = null;

  @override
  Iterable<ProviderOrFamily>? get allTransitiveDependencies =>
      _allTransitiveDependencies;

  @override
  String? get name => r'tripStopsProvider';
}

/// 某旅程的全部地點（依天數、順序）
///
/// Copied from [tripStops].
class TripStopsProvider
    extends AutoDisposeFutureProvider<List<TripStopEntity>> {
  /// 某旅程的全部地點（依天數、順序）
  ///
  /// Copied from [tripStops].
  TripStopsProvider(
    String tripId,
  ) : this._internal(
          (ref) => tripStops(
            ref as TripStopsRef,
            tripId,
          ),
          from: tripStopsProvider,
          name: r'tripStopsProvider',
          debugGetCreateSourceHash:
              const bool.fromEnvironment('dart.vm.product')
                  ? null
                  : _$tripStopsHash,
          dependencies: TripStopsFamily._dependencies,
          allTransitiveDependencies: TripStopsFamily._allTransitiveDependencies,
          tripId: tripId,
        );

  TripStopsProvider._internal(
    super._createNotifier, {
    required super.name,
    required super.dependencies,
    required super.allTransitiveDependencies,
    required super.debugGetCreateSourceHash,
    required super.from,
    required this.tripId,
  }) : super.internal();

  final String tripId;

  @override
  Override overrideWith(
    FutureOr<List<TripStopEntity>> Function(TripStopsRef provider) create,
  ) {
    return ProviderOverride(
      origin: this,
      override: TripStopsProvider._internal(
        (ref) => create(ref as TripStopsRef),
        from: from,
        name: null,
        dependencies: null,
        allTransitiveDependencies: null,
        debugGetCreateSourceHash: null,
        tripId: tripId,
      ),
    );
  }

  @override
  AutoDisposeFutureProviderElement<List<TripStopEntity>> createElement() {
    return _TripStopsProviderElement(this);
  }

  @override
  bool operator ==(Object other) {
    return other is TripStopsProvider && other.tripId == tripId;
  }

  @override
  int get hashCode {
    var hash = _SystemHash.combine(0, runtimeType.hashCode);
    hash = _SystemHash.combine(hash, tripId.hashCode);

    return _SystemHash.finish(hash);
  }
}

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
mixin TripStopsRef on AutoDisposeFutureProviderRef<List<TripStopEntity>> {
  /// The parameter `tripId` of this provider.
  String get tripId;
}

class _TripStopsProviderElement
    extends AutoDisposeFutureProviderElement<List<TripStopEntity>>
    with TripStopsRef {
  _TripStopsProviderElement(super.provider);

  @override
  String get tripId => (origin as TripStopsProvider).tripId;
}

String _$tripExpensesHash() => r'598d32ddaab995d388cbc020bde22768e32967f0';

/// 某旅程的全部花費（依時間）
///
/// Copied from [tripExpenses].
@ProviderFor(tripExpenses)
const tripExpensesProvider = TripExpensesFamily();

/// 某旅程的全部花費（依時間）
///
/// Copied from [tripExpenses].
class TripExpensesFamily extends Family<AsyncValue<List<TripExpenseEntity>>> {
  /// 某旅程的全部花費（依時間）
  ///
  /// Copied from [tripExpenses].
  const TripExpensesFamily();

  /// 某旅程的全部花費（依時間）
  ///
  /// Copied from [tripExpenses].
  TripExpensesProvider call(
    String tripId,
  ) {
    return TripExpensesProvider(
      tripId,
    );
  }

  @override
  TripExpensesProvider getProviderOverride(
    covariant TripExpensesProvider provider,
  ) {
    return call(
      provider.tripId,
    );
  }

  static const Iterable<ProviderOrFamily>? _dependencies = null;

  @override
  Iterable<ProviderOrFamily>? get dependencies => _dependencies;

  static const Iterable<ProviderOrFamily>? _allTransitiveDependencies = null;

  @override
  Iterable<ProviderOrFamily>? get allTransitiveDependencies =>
      _allTransitiveDependencies;

  @override
  String? get name => r'tripExpensesProvider';
}

/// 某旅程的全部花費（依時間）
///
/// Copied from [tripExpenses].
class TripExpensesProvider
    extends AutoDisposeFutureProvider<List<TripExpenseEntity>> {
  /// 某旅程的全部花費（依時間）
  ///
  /// Copied from [tripExpenses].
  TripExpensesProvider(
    String tripId,
  ) : this._internal(
          (ref) => tripExpenses(
            ref as TripExpensesRef,
            tripId,
          ),
          from: tripExpensesProvider,
          name: r'tripExpensesProvider',
          debugGetCreateSourceHash:
              const bool.fromEnvironment('dart.vm.product')
                  ? null
                  : _$tripExpensesHash,
          dependencies: TripExpensesFamily._dependencies,
          allTransitiveDependencies:
              TripExpensesFamily._allTransitiveDependencies,
          tripId: tripId,
        );

  TripExpensesProvider._internal(
    super._createNotifier, {
    required super.name,
    required super.dependencies,
    required super.allTransitiveDependencies,
    required super.debugGetCreateSourceHash,
    required super.from,
    required this.tripId,
  }) : super.internal();

  final String tripId;

  @override
  Override overrideWith(
    FutureOr<List<TripExpenseEntity>> Function(TripExpensesRef provider) create,
  ) {
    return ProviderOverride(
      origin: this,
      override: TripExpensesProvider._internal(
        (ref) => create(ref as TripExpensesRef),
        from: from,
        name: null,
        dependencies: null,
        allTransitiveDependencies: null,
        debugGetCreateSourceHash: null,
        tripId: tripId,
      ),
    );
  }

  @override
  AutoDisposeFutureProviderElement<List<TripExpenseEntity>> createElement() {
    return _TripExpensesProviderElement(this);
  }

  @override
  bool operator ==(Object other) {
    return other is TripExpensesProvider && other.tripId == tripId;
  }

  @override
  int get hashCode {
    var hash = _SystemHash.combine(0, runtimeType.hashCode);
    hash = _SystemHash.combine(hash, tripId.hashCode);

    return _SystemHash.finish(hash);
  }
}

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
mixin TripExpensesRef on AutoDisposeFutureProviderRef<List<TripExpenseEntity>> {
  /// The parameter `tripId` of this provider.
  String get tripId;
}

class _TripExpensesProviderElement
    extends AutoDisposeFutureProviderElement<List<TripExpenseEntity>>
    with TripExpensesRef {
  _TripExpensesProviderElement(super.provider);

  @override
  String get tripId => (origin as TripExpensesProvider).tripId;
}

String _$tripNotifierHash() => r'6c3b9f8cf4f755b62e10d4262e5fd7f9a8ec9ff5';

/// See also [TripNotifier].
@ProviderFor(TripNotifier)
final tripNotifierProvider = NotifierProvider<TripNotifier, void>.internal(
  TripNotifier.new,
  name: r'tripNotifierProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$tripNotifierHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

typedef _$TripNotifier = Notifier<void>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
