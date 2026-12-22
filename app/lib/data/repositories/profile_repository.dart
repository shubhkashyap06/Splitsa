import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../local/database.dart';
import '../sync/outbox.dart';
import '../sync/sync_providers.dart';
import '../sync/synced_tables.dart';

part 'profile_repository.g.dart';

class ProfileValidationError implements Exception {
  const ProfileValidationError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// UPI VPA shape: handle@psp — letters/digits/.-_ then an alpha PSP code.
final _vpaPattern = RegExp(r'^[a-zA-Z0-9.\-_]{2,256}@[a-zA-Z]{2,64}$');

class ProfileRepository {
  ProfileRepository(this._db, {void Function()? onWrite})
    : _outbox = Outbox(_db),
      _onWrite = onWrite ?? _noop;

  final AppDatabase _db;
  final Outbox _outbox;
  final void Function() _onWrite;

  static void _noop() {}

  static String? validateUpi(String? raw) {
    final v = raw?.trim() ?? '';
    if (v.isEmpty) return null;
    return _vpaPattern.hasMatch(v)
        ? null
        : 'That doesn\'t look like a UPI ID (name@bank)';
  }

  Future<void> update(
    String userId, {
    String? displayName,
    String? upiId,
    bool clearUpi = false,
    bool? regularNotifications,
    String? quietStart,
    String? quietEnd,
    bool clearQuietHours = false,
  }) async {
    if (displayName != null && displayName.trim().isEmpty) {
      throw const ProfileValidationError('Name can\'t be empty');
    }
    final upiError = validateUpi(upiId);
    if (upiError != null) throw ProfileValidationError(upiError);

    final now = DateTime.now();
    await _db.transaction(() async {
      await (_db.update(
        _db.profilesTable,
      )..where((t) => t.id.equals(userId))).write(
        ProfilesTableCompanion(
          displayName: displayName == null
              ? const Value.absent()
              : Value(displayName.trim()),
          upiId: clearUpi
              ? const Value(null)
              : (upiId == null ? const Value.absent() : Value(upiId.trim())),
          notificationsRegularEnabled: regularNotifications == null
              ? const Value.absent()
              : Value(regularNotifications),
          quietHoursStart: clearQuietHours
              ? const Value(null)
              : (quietStart == null ? const Value.absent() : Value(quietStart)),
          quietHoursEnd: clearQuietHours
              ? const Value(null)
              : (quietEnd == null ? const Value.absent() : Value(quietEnd)),
          updatedAt: Value(now),
        ),
      );
      final row = await _db.profileDao.getProfile(userId);
      if (row != null) {
        await _outbox.update(
          profilesSync.name,
          userId,
          profilesSync.toRemote(row),
        );
      }
    });
    _onWrite();
  }

  /// Sets (or clears, with null) the monthly budget. Written to the
  /// owner-only `private_settings` row — never to `profiles`, which room
  /// co-members can read.
  Future<void> setBudget(String userId, int? paise) {
    if (paise != null && paise < 0) {
      throw const ProfileValidationError('Budget can\'t be negative');
    }
    return _setPrivate(userId, 'monthly_budget_paise', budget: Value(paise));
  }

  /// Sets (or clears) the monthly salary, in the same owner-only row.
  Future<void> setSalary(String userId, int? paise) {
    if (paise != null && paise < 0) {
      throw const ProfileValidationError('Salary can\'t be negative');
    }
    return _setPrivate(userId, 'monthly_salary_paise', salary: Value(paise));
  }

  /// Writes one field of the private row locally and queues just that field
  /// for the server, so a budget edit on one phone and a salary edit on
  /// another never overwrite each other.
  Future<void> _setPrivate(
    String userId,
    String remoteColumn, {
    Value<int?> budget = const Value.absent(),
    Value<int?> salary = const Value.absent(),
  }) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.privateSettingsTable,
      )..where((t) => t.id.equals(userId))).getSingleOrNull();
      final row = PrivateSettingsTableData(
        id: userId,
        monthlyBudgetPaise: budget.present
            ? budget.value
            : existing?.monthlyBudgetPaise,
        monthlySalaryPaise: salary.present
            ? salary.value
            : existing?.monthlySalaryPaise,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        deletedAt: null,
      );
      await _db.into(_db.privateSettingsTable).insertOnConflictUpdate(row);
      // The server creates this row together with the profile, so an
      // update is always enough (and never races another device's insert).
      final remote = privateSettingsSync.toRemote(row);
      await _outbox.update(privateSettingsSync.name, userId, {
        'id': userId,
        remoteColumn: remote[remoteColumn],
      });
    });
    _onWrite();
  }
}

@Riverpod(keepAlive: true)
ProfileRepository profileRepository(Ref ref) => ProfileRepository(
  ref.watch(appDatabaseProvider),
  onWrite: () => ref.read(syncSchedulerProvider).kick(),
);
