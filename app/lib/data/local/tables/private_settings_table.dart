import 'package:drift/drift.dart';

import 'profiles_table.dart';

/// Local mirror of `private_settings` — owner-only on the server (RLS), so
/// unlike `profiles` nothing here is ever visible to room co-members.
/// One row per user; id = the user's id.
class PrivateSettingsTable extends Table {
  @override
  String get tableName => 'private_settings';

  TextColumn get id => text().references(ProfilesTable, #id)();

  /// Monthly budget for the Home hero card. Null = not set yet.
  IntColumn get monthlyBudgetPaise => integer().nullable()();

  /// Monthly take-home salary. Null = not set yet.
  IntColumn get monthlySalaryPaise => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
