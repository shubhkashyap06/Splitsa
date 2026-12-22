/// Private per-user values kept outside the shared `profiles` row.
///
///  • Monthly salary — stored in the owner-only `private_settings` row so it
///    syncs between your devices but is never visible to room co-members.
///    Older versions kept it only in SharedPreferences; that copy is moved
///    into `private_settings` once and then deleted from the phone.
///  • Which bank SMS were already imported or dismissed (device-only), so
///    the importer never offers the same transaction twice.
///
/// The device-only values are keyed by user id and wiped on sign-out.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../remote/session.dart';
import '../repositories/profile_repository.dart';
import 'local_streams.dart';

String _legacySalaryKey(String uid) => 'salary_paise_$uid';
String _smsKey(String uid) => 'sms_handled_$uid';
const _maxHandled = 2000;

/// Monthly salary in paise for the signed-in user, or null if not set.
final salaryProvider = NotifierProvider<SalaryNotifier, int?>(
  SalaryNotifier.new,
);

class SalaryNotifier extends Notifier<int?> {
  /// Users whose on-phone salary was already checked this app run.
  static final _migrated = <String>{};

  @override
  int? build() {
    final uid = ref.watch(currentUserIdProvider);
    final settings = ref.watch(myPrivateSettingsProvider);
    if (uid != null && settings.hasValue && _migrated.add(uid)) {
      _moveLegacySalary(uid, settings.value?.monthlySalaryPaise);
    }
    return settings.valueOrNull?.monthlySalaryPaise;
  }

  /// One-time move of a salary saved by an older version (phone only).
  Future<void> _moveLegacySalary(String uid, int? synced) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _legacySalaryKey(uid);
      final legacy = prefs.getInt(key);
      if (legacy == null) return;
      // A salary already synced from another device wins.
      if (synced == null && legacy >= 0) {
        await ref.read(profileRepositoryProvider).setSalary(uid, legacy);
      }
      await prefs.remove(key);
    } catch (_) {
      // Storage unavailable — nothing to move.
    }
  }

  Future<void> set(int? paise) async {
    final uid = ref.read(currentUserIdProvider);
    if (uid == null) return;
    await ref.read(profileRepositoryProvider).setSalary(uid, paise);
  }
}

/// Fingerprints of SMS already imported or dismissed.
final handledSmsProvider = NotifierProvider<HandledSmsNotifier, Set<String>>(
  HandledSmsNotifier.new,
);

class HandledSmsNotifier extends Notifier<Set<String>> {
  String? _uid;

  @override
  Set<String> build() {
    _uid = ref.watch(currentUserIdProvider);
    _load();
    return const {};
  }

  Future<void> _load() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_smsKey(uid)) ?? const [];
      if (uid == _uid) state = {...list};
    } catch (_) {}
  }

  Future<void> mark(String fingerprint) async {
    final uid = _uid;
    if (uid == null) return;
    final next = [...state, fingerprint];
    // Keep the newest entries only; old SMS fall out of the scan window anyway.
    final trimmed = next.length > _maxHandled
        ? next.sublist(next.length - _maxHandled)
        : next;
    state = {...trimmed};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_smsKey(uid), trimmed);
    } catch (_) {}
  }
}

/// Removes every private per-device value (all users). Called on sign-out.
Future<void> clearPrivateDevicePrefs() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().toList()) {
      if (k.startsWith('salary_paise_') || k.startsWith('sms_handled_')) {
        await prefs.remove(k);
      }
    }
  } catch (_) {}
}
