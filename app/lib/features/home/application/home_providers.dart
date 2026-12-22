import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../data/local/local_streams.dart';
import '../../../data/remote/session.dart';
import '../../../core/utils/money.dart';

part 'home_providers.g.dart';

/// Home hero card numbers for the current calendar month.
class BudgetSnapshot {
  const BudgetSnapshot({
    required this.budgetPaise,
    required this.spentPaise,
    required this.savedInPotsPaise,
    required this.daysLeft,
    required this.monthStart,
    this.spentByDay = const {},
    this.spentByCategory = const {},
  });

  /// Null when the user hasn't set a budget yet.
  final int? budgetPaise;

  /// My share of shared expenses + my personal expenses this month.
  final int spentPaise;

  /// What I moved into pots this month.
  final int savedInPotsPaise;
  final int daysLeft;
  final DateTime monthStart;

  /// Day of the month → what I spent that day. Adds up to [spentPaise].
  final Map<int, int> spentByDay;

  /// Category label → what I spent on it. Adds up to [spentPaise].
  final Map<String, int> spentByCategory;

  /// Budget minus what's already allocated (spent + saved). Can go negative
  /// when over budget — the UI shows that honestly rather than clamping.
  int? get spendablePaise =>
      budgetPaise == null ? null : budgetPaise! - spentPaise - savedInPotsPaise;

  double get allocatedFraction {
    final b = budgetPaise;
    if (b == null || b == 0) return 0;
    return ((spentPaise + savedInPotsPaise) / b).clamp(0.0, 1.0);
  }
}

@riverpod
BudgetSnapshot? budgetSnapshot(Ref ref) {
  final me = ref.watch(currentUserIdProvider);
  final private = ref.watch(myPrivateSettingsProvider).valueOrNull;
  final personal = ref.watch(myPersonalExpensesProvider).valueOrNull;
  final expenses = ref.watch(allExpensesProvider).valueOrNull;
  final splits = ref.watch(allSplitsProvider).valueOrNull;
  final contributions = ref.watch(allContributionsProvider).valueOrNull;
  if (me == null ||
      personal == null ||
      expenses == null ||
      splits == null ||
      contributions == null) {
    return null;
  }

  final now = DateTime.now();
  final monthStart = DateTime(now.year, now.month);
  final nextMonth = DateTime(now.year, now.month + 1);
  bool inMonth(DateTime d) => !d.isBefore(monthStart) && d.isBefore(nextMonth);

  var spent = 0;
  final byDay = <int, int>{};
  final byCategory = <String, int>{};
  void add(DateTime when, String category, int paise) {
    spent += paise;
    final label = categoryLabel(category);
    byDay[when.day] = (byDay[when.day] ?? 0) + paise;
    byCategory[label] = (byCategory[label] ?? 0) + paise;
  }

  for (final p in personal) {
    if (inMonth(p.createdAt)) add(p.createdAt, p.category, p.amountPaise);
  }

  final liveExpenses = {
    for (final e in expenses)
      if (e.deletedAt == null && inMonth(e.createdAt)) e.id: e,
  };
  for (final s in splits) {
    final e = s.userId == me ? liveExpenses[s.expenseId] : null;
    if (e != null) add(e.createdAt, e.category, s.amountPaise);
  }

  final saved = contributions
      .where((c) => c.userId == me && inMonth(c.createdAt))
      .fold<int>(0, (s, c) => s + c.amountPaise);

  return BudgetSnapshot(
    budgetPaise: private?.monthlyBudgetPaise,
    spentPaise: spent,
    savedInPotsPaise: saved,
    daysLeft: nextMonth
        .difference(DateTime(now.year, now.month, now.day))
        .inDays,
    monthStart: monthStart,
    spentByDay: byDay,
    spentByCategory: byCategory,
  );
}

/// One line in "Latest": something I spent, alone or as my part of a bill.
class RecentSpend {
  const RecentSpend({
    required this.title,
    required this.category,
    required this.when,
    required this.myPaise,
    this.roomId,
    this.roomName,
  });
  final String title;
  final String category;
  final DateTime when;

  /// My part only, not the whole bill.
  final int myPaise;

  /// Null for a personal spend.
  final String? roomId;
  final String? roomName;
}

/// My latest spends, newest first. Null while loading.
@riverpod
List<RecentSpend>? recentSpends(Ref ref) {
  final me = ref.watch(currentUserIdProvider);
  final personal = ref.watch(myPersonalExpensesProvider).valueOrNull;
  final expenses = ref.watch(allExpensesProvider).valueOrNull;
  final splits = ref.watch(allSplitsProvider).valueOrNull;
  final rooms = ref.watch(myRoomsProvider).valueOrNull;
  if (me == null ||
      personal == null ||
      expenses == null ||
      splits == null ||
      rooms == null) {
    return null;
  }
  final roomNames = {for (final r in rooms) r.id: r.name};
  final myPart = {
    for (final s in splits)
      if (s.userId == me) s.expenseId: s.amountPaise,
  };
  final all = [
    for (final p in personal)
      RecentSpend(
        title: p.description,
        category: p.category,
        when: p.createdAt,
        myPaise: p.amountPaise,
      ),
    for (final e in expenses)
      if (e.deletedAt == null &&
          (myPart[e.id] ?? 0) > 0 &&
          roomNames.containsKey(e.roomId))
        RecentSpend(
          title: e.description,
          category: e.category,
          when: e.createdAt,
          myPaise: myPart[e.id]!,
          roomId: e.roomId,
          roomName: roomNames[e.roomId],
        ),
  ]..sort((a, b) => b.when.compareTo(a.when));
  return all.take(30).toList();
}
