// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'backup_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$lastBackupAtHash() => r'82910b7a01e3f152cc28cee81d058cb89771ddb2';

/// See also [lastBackupAt].
@ProviderFor(lastBackupAt)
final lastBackupAtProvider = AutoDisposeFutureProvider<DateTime?>.internal(
  lastBackupAt,
  name: r'lastBackupAtProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$lastBackupAtHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef LastBackupAtRef = AutoDisposeFutureProviderRef<DateTime?>;
String _$backupNotifierHash() => r'415d4997c550e1a5caeecea43970aafaf5b39035';

/// See also [BackupNotifier].
@ProviderFor(BackupNotifier)
final backupNotifierProvider = AutoDisposeAsyncNotifierProvider<BackupNotifier,
    List<BackupFileEntity>>.internal(
  BackupNotifier.new,
  name: r'backupNotifierProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$backupNotifierHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

typedef _$BackupNotifier = AutoDisposeAsyncNotifier<List<BackupFileEntity>>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
