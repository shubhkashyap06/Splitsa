import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitsa/data/local/database.dart';
import 'package:splitsa/data/local/local_streams.dart';
import 'package:splitsa/data/remote/session.dart';
import 'package:splitsa/features/home/application/home_providers.dart';

/// The numbers behind the dot calendar, "Where it went" and "Latest".
void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final monthStart = DateTime(now.year, now.month);
  final lastMonth = monthStart.subtract(const Duration(days: 1));

  PersonalExpensesTableData spend(
    String id,
    int paise,
    String category,
    DateTime at,
  ) => PersonalExpensesTableData(
    id: id,
    userId: 'me',
    description: id,
    amountPaise: paise,
    category: category,
    createdAt: at,
    updatedAt: at,
  );

  ExpensesTableData bill(
    String id,
    int paise, {
    String room = 'goa',
    DateTime? deletedAt,
  }) => ExpensesTableData(
    id: id,
    roomId: room,
    paidBy: 'aditi',
    description: id,
    amountPaise: paise,
    category: 'food',
    splitMode: 'equal',
    createdAt: today,
    updatedAt: today,
    deletedAt: deletedAt,
  );

  ExpenseSplitsTableData share(String billId, String user, int paise) =>
      ExpenseSplitsTableData(
        id: '$billId-$user',
        expenseId: billId,
        userId: user,
        amountPaise: paise,
        createdAt: today,
        updatedAt: today,
      );

  Future<ProviderContainer> load({
    List<PersonalExpensesTableData> personal = const [],
    List<ExpensesTableData> bills = const [],
    List<ExpenseSplitsTableData> shares = const [],
  }) async {
    final c = ProviderContainer(
      overrides: [
        currentUserIdProvider.overrideWithValue('me'),
        myPrivateSettingsProvider.overrideWith((ref) => Stream.value(null)),
        allContributionsProvider.overrideWith((ref) => Stream.value(const [])),
        myPersonalExpensesProvider.overrideWith(
          (ref) => Stream.value(personal),
        ),
        allExpensesProvider.overrideWith((ref) => Stream.value(bills)),
        allSplitsProvider.overrideWith((ref) => Stream.value(shares)),
        myRoomsProvider.overrideWith(
          (ref) => Stream.value([
            RoomsTableData(
              id: 'goa',
              name: 'Goa Trip',
              icon: 'trip',
              createdBy: 'me',
              createdAt: today,
              updatedAt: today,
            ),
          ]),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(budgetSnapshotProvider, (_, _) {});
    c.listen(recentSpendsProvider, (_, _) {});
    await pumpEventQueue();
    return c;
  }

  test('days and categories each add up to the month total', () async {
    final c = await load(
      personal: [
        spend('Chai', 2000, 'food', today),
        spend('Cab', 15000, 'travel', monthStart),
        spend('Old', 99900, 'food', lastMonth),
      ],
      bills: [bill('Dinner', 90000)],
      shares: [share('Dinner', 'me', 22500), share('Dinner', 'aditi', 67500)],
    );

    final month = c.read(budgetSnapshotProvider)!;
    expect(month.spentPaise, 39500);
    expect(month.spentByDay.values.fold(0, (a, b) => a + b), 39500);
    expect(month.spentByCategory, {'Food': 24500, 'Travel': 15000});
  });

  test('deleted bills and bills I am not in do not count', () async {
    final c = await load(
      bills: [
        bill('Gone', 1000, deletedAt: today),
        bill('Theirs', 1000),
      ],
      shares: [share('Gone', 'me', 500), share('Theirs', 'aditi', 1000)],
    );
    expect(c.read(budgetSnapshotProvider)!.spentPaise, 0);
    expect(c.read(recentSpendsProvider), isEmpty);
  });

  test('Latest is newest first and shows only my part of a bill', () async {
    final c = await load(
      personal: [spend('Old', 100, 'food', lastMonth)],
      bills: [
        bill('Dinner', 90000),
        bill('Left room', 500, room: 'x'),
      ],
      shares: [share('Dinner', 'me', 22500), share('Left room', 'me', 250)],
    );
    final latest = c.read(recentSpendsProvider)!;
    expect([for (final s in latest) s.title], ['Dinner', 'Old']);
    expect(latest.first.myPaise, 22500);
    expect(latest.first.roomName, 'Goa Trip');
    expect(latest.last.roomName, isNull);
  });
}
