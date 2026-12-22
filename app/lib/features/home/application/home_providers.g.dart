// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'home_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$budgetSnapshotHash() => r'71b750a1d28fa8440d1274107fca053071000d71';

/// See also [budgetSnapshot].
@ProviderFor(budgetSnapshot)
final budgetSnapshotProvider = AutoDisposeProvider<BudgetSnapshot?>.internal(
  budgetSnapshot,
  name: r'budgetSnapshotProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$budgetSnapshotHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef BudgetSnapshotRef = AutoDisposeProviderRef<BudgetSnapshot?>;
String _$recentSpendsHash() => r'6e7e31d86436971aac867407ca93ad99cfdd4afb';

/// My latest spends, newest first. Null while loading.
///
/// Copied from [recentSpends].
@ProviderFor(recentSpends)
final recentSpendsProvider = AutoDisposeProvider<List<RecentSpend>?>.internal(
  recentSpends,
  name: r'recentSpendsProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$recentSpendsHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef RecentSpendsRef = AutoDisposeProviderRef<List<RecentSpend>?>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
