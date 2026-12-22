import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../data/local/database.dart';
import '../../../data/local/local_streams.dart';
import '../../../data/remote/session.dart';
import '../../../data/sync/sync_engine.dart';
import '../../../data/sync/sync_providers.dart';
import '../../../shared/widgets/avatar_widget.dart';
import '../../../shared/widgets/icon_badge.dart';
import '../../../shared/widgets/money_charts.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/sheets.dart';
import '../../expenses/presentation/add_flow.dart';
import '../../insights/application/insights_providers.dart';
import '../../insights/presentation/widgets/nudge_sheet.dart';
import '../../profile/presentation/widgets/edit_field_sheets.dart';
import '../../rooms/application/room_providers.dart';
import '../../rooms/presentation/widgets/room_invite_sheet.dart';
import '../../rooms/presentation/widgets/settle_list_sheet.dart';
import '../application/home_providers.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.quickAddType});

  /// Set by the `/quick-add?type=…` deep link (already allow-listed).
  final String? quickAddType;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String? _handledQuickAdd;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeLaunchQuickAdd();
  }

  @override
  void didUpdateWidget(HomeScreen old) {
    super.didUpdateWidget(old);
    _maybeLaunchQuickAdd();
  }

  void _maybeLaunchQuickAdd() {
    final type = widget.quickAddType;
    if (type == null || type == _handledQuickAdd) return;
    _handledQuickAdd = type;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.go('/home'); // clear the query so a rebuild doesn't relaunch
      startAddFlow(context, ref, quickAddType: type);
    });
  }

  @override
  Widget build(BuildContext context) {
    final rooms = ref.watch(roomSummariesProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.ink,
          backgroundColor: AppColors.sun,
          onRefresh: () => ref.read(syncSchedulerProvider).syncNow(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 120),
            children: [
              const _Header(),
              const SizedBox(height: AppSpacing.md),
              const _MonthCards(),
              const SizedBox(height: AppSpacing.xl),
              Text('Who owes who', style: AppTextStyles.titleSmall),
              const SizedBox(height: 10),
              if (rooms != null && rooms.isEmpty)
                EmptyState(
                  icon: Icons.group_add_outlined,
                  title: 'No rooms yet',
                  body:
                      'Make one for your flat or trip, or join with a code from a friend.',
                  actionLabel: 'Create or join a room',
                  onAction: () => RoomInviteSheet.showCreateOrJoin(context),
                )
              else
                const _DebtCards(),
              const _SavingsTip(),
              const SizedBox(height: AppSpacing.xl),
              const _Latest(),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Header ────────────────────────────────────────────────────────────────

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(myProfileProvider).valueOrNull;
    final firstName = (profile?.displayName ?? '').split(' ').first;
    final pending = ref.watch(pendingRowIdsProvider).valueOrNull?.length ?? 0;
    final offline =
        ref.watch(syncStatusProvider).valueOrNull?.phase == SyncPhase.offline;
    // Only say something about syncing when there is something to say.
    final sync = offline
        ? (pending > 0 ? 'Offline, $pending to sync' : 'Offline')
        : (pending > 0 ? '$pending syncing' : null);

    return Row(
      children: [
        Semantics(
          button: true,
          label: 'Your profile',
          child: GestureDetector(
            onTap: () => context.push('/profile'),
            child: SplitsaAvatar(
              name: firstName.isEmpty ? '?' : firstName,
              tone: AppColors.sun,
              size: 44,
            ),
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                firstName.isEmpty ? 'Hi' : 'Hi, $firstName',
                style: AppTextStyles.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                sync ?? DateFormat('EEEE d MMM').format(DateTime.now()),
                style: AppTextStyles.bodySmall,
              ),
            ],
          ),
        ),
        Tooltip(
          message: 'Add from bank messages',
          child: GestureDetector(
            onTap: () => context.push('/messages'),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.card,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.cardBorder, width: 1.3),
              ),
              child: Icon(
                Icons.sms_outlined,
                size: 20,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── This month ────────────────────────────────────────────────────────────

class _MonthCards extends ConsumerWidget {
  const _MonthCards();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(budgetSnapshotProvider);
    if (snap == null) return const SizedBox(height: 210);
    final now = DateTime.now();

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _Card(
              onTap: () => context.go('/insights'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${DateFormat('MMMM').format(now)} so far',
                    style: AppTextStyles.bodySemibold,
                  ),
                  const SizedBox(height: 10),
                  SpendDots(byDay: snap.spentByDay, today: now),
                  const SizedBox(height: 8),
                  Text('Big dot, big spend', style: AppTextStyles.bodySmall),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Card(
              onTap: () => EditBudgetSheet.show(context),
              child: snap.budgetPaise == null
                  ? _NoBudget(spentPaise: snap.spentPaise)
                  : _BudgetLeft(snap: snap),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoBudget extends StatelessWidget {
  const _NoBudget({required this.spentPaise});
  final int spentPaise;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Spent', style: AppTextStyles.bodySemibold),
      const SizedBox(height: 10),
      _Amount(spentPaise),
      const SizedBox(height: 4),
      Text('Set a budget to see what’s left.', style: AppTextStyles.bodySmall),
      const Spacer(),
      const SizedBox(height: 10),
      const _Pill('Set budget', solid: true),
    ],
  );
}

class _BudgetLeft extends StatelessWidget {
  const _BudgetLeft({required this.snap});
  final BudgetSnapshot snap;

  @override
  Widget build(BuildContext context) {
    final left = snap.spendablePaise!;
    final over = left < 0;
    final days = '${snap.daysLeft} day${snap.daysLeft == 1 ? '' : 's'}';
    // Whole rupees: nobody plans a day to the paisa.
    final perDay = over ? 0 : left ~/ snap.daysLeft ~/ 100 * 100;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          over ? 'Over budget' : 'Left to spend',
          style: AppTextStyles.bodySemibold,
        ),
        const SizedBox(height: 10),
        _Amount(left.abs(), color: over ? AppColors.rust : null),
        const SizedBox(height: 2),
        Text(
          'of ${formatPaise(snap.budgetPaise!)}',
          style: AppTextStyles.bodySmall,
        ),
        if (snap.savedInPotsPaise > 0)
          Text(
            '${formatPaise(snap.savedInPotsPaise)} saved in pots',
            style: AppTextStyles.bodySmall,
          ),
        const Spacer(),
        const SizedBox(height: 10),
        MoneyBar(
          fraction: snap.allocatedFraction,
          height: 12,
          color: over ? AppColors.rust : null,
        ),
        const SizedBox(height: 8),
        if (over)
          Text('$days to go', style: AppTextStyles.bodySemibold)
        else ...[
          Text(
            '${formatPaise(perDay)} a day',
            style: AppTextStyles.bodySemibold,
          ),
          Text('for the next $days', style: AppTextStyles.bodySmall),
        ],
      ],
    );
  }
}

// ── Who owes who ──────────────────────────────────────────────────────────

class _DebtCards extends ConsumerWidget {
  const _DebtCards();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debts = ref.watch(myDebtsProvider);
    if (debts == null) return const SizedBox(height: 150);
    final me = ref.watch(currentUserIdProvider);
    final profiles =
        ref.watch(profilesByIdProvider).valueOrNull ??
        const <String, ProfilesTableData>{};
    final roomNames = {
      for (final r in ref.watch(roomSummariesProvider) ?? const <RoomSummary>[])
        r.room.id: r.room.name,
    };
    String first(String id) => nameFor(id, me, profiles).split(' ').first;
    String where(Iterable<String> roomIds) {
      final ids = roomIds.toSet();
      return ids.length == 1
          ? roomNames[ids.first] ?? ''
          : '${ids.length} rooms';
    }

    final payers = debts.owedToMe.map((d) => d.$2.payerId).toSet();
    final payees = debts.iOwe.map((d) => d.$2.payeeId).toSet();

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _DebtCard(
              title: 'You get',
              paise: debts.totalOwedToMe,
              sunny: payers.isNotEmpty,
              who: payers.isEmpty
                  ? 'Nobody owes you'
                  : payers.length == 1
                  ? 'from ${first(payers.first)}'
                  : 'from ${payers.length} people',
              where: payers.isEmpty
                  ? null
                  : where(debts.owedToMe.map((d) => d.$1)),
              action: 'See who',
              onTap: payers.isEmpty
                  ? null
                  : () => showAppSheet(context, (_) => const _WhoOwesMeSheet()),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _DebtCard(
              title: 'You owe',
              paise: debts.totalIOwe,
              who: payees.isEmpty
                  ? 'You’re all paid up'
                  : payees.length == 1
                  ? 'to ${first(payees.first)}'
                  : 'to ${payees.length} people',
              where: payees.isEmpty ? null : where(debts.iOwe.map((d) => d.$1)),
              action: payees.length == 1 ? 'Pay ${first(payees.first)}' : 'Pay',
              solidAction: true,
              // One room: straight to paying. Several: pick the room first.
              onTap: payees.isEmpty
                  ? null
                  : () {
                      final ids = debts.iOwe.map((d) => d.$1).toSet();
                      if (ids.length == 1) {
                        SettleListSheet.show(context, roomId: ids.first);
                      } else {
                        context.go('/rooms');
                      }
                    },
            ),
          ),
        ],
      ),
    );
  }
}

class _DebtCard extends StatelessWidget {
  const _DebtCard({
    required this.title,
    required this.paise,
    required this.who,
    required this.where,
    required this.action,
    required this.onTap,
    this.sunny = false,
    this.solidAction = false,
  });
  final String title;
  final int paise;
  final String who;
  final String? where;
  final String action;
  final VoidCallback? onTap;
  final bool sunny;
  final bool solidAction;

  @override
  Widget build(BuildContext context) {
    final ink = sunny ? AppColors.ink : AppColors.textPrimary;
    final small = AppTextStyles.bodySmall.copyWith(
      color: sunny ? AppColors.ink : null,
    );
    return _Card(
      color: sunny ? AppColors.sun : null,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTextStyles.bodySemibold.copyWith(color: ink)),
          const SizedBox(height: 4),
          _Amount(paise, color: ink),
          const SizedBox(height: 4),
          Text(who, style: small, overflow: TextOverflow.ellipsis),
          if (where != null)
            Text(where!, style: small, overflow: TextOverflow.ellipsis),
          if (onTap != null) ...[
            const Spacer(),
            const SizedBox(height: 10),
            _Pill(action, solid: solidAction),
          ],
        ],
      ),
    );
  }
}

/// Who owes me what, with a reminder to paste into the group chat. Push
/// notifications aren't set up yet, so this copies text instead of pretending
/// something was sent.
class _WhoOwesMeSheet extends ConsumerWidget {
  const _WhoOwesMeSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owed = [...?ref.watch(myDebtsProvider)?.owedToMe]
      ..sort((a, b) => b.$2.amountPaise.compareTo(a.$2.amountPaise));
    final profiles =
        ref.watch(profilesByIdProvider).valueOrNull ??
        const <String, ProfilesTableData>{};
    final upi = ref.watch(myProfileProvider).valueOrNull?.upiId;
    String name(String id) => profiles[id]?.displayName ?? 'Someone';
    final most = owed.isEmpty ? 1 : owed.first.$2.amountPaise;

    return DarkSheet(
      title: 'Who owes you',
      child: Column(
        children: [
          for (final (roomId, t) in owed)
            Semantics(
              button: true,
              child: InkWell(
                onTap: () {
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  router.go('/rooms/$roomId');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: PersonBar(
                    name: name(t.payerId),
                    id: t.payerId,
                    paise: t.amountPaise,
                    fraction: t.amountPaise / most,
                    sunny: true,
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          PillButton(
            label: 'Copy a reminder',
            icon: Icons.copy,
            onPressed: () async {
              final text = [
                'Hi! A small reminder from Splitsa:',
                for (final (_, t) in owed)
                  '${name(t.payerId)}: ${formatPaise(t.amountPaise)}',
                if (upi != null) 'UPI: $upi',
              ].join('\n');
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) {
                Navigator.of(context).pop();
                showToast(context, 'Copied. Paste it in your group chat.');
              }
            },
          ),
        ],
      ),
    );
  }
}

// ── Savings tip — only when there is a real one ───────────────────────────

class _SavingsTip extends ConsumerWidget {
  const _SavingsTip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nudge = ref.watch(insightsProvider).valueOrNull?.nudge;
    if (nudge == null) return const SizedBox.shrink();
    final pot = ref.watch(nudgeTargetPotProvider)?.name ?? 'savings';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: _Card(
        onTap: () => NudgeSheet.show(context, nudge),
        child: Row(
          children: [
            const IconBadge(icon: Icons.savings_outlined, sunny: true),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Move ${formatPaise(nudge.recommendedAmountPaise)} to $pot?',
                    style: AppTextStyles.bodySemibold,
                  ),
                  Text(nudge.headline, style: AppTextStyles.bodySmall),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: AppColors.textPrimary),
          ],
        ),
      ),
    );
  }
}

// ── Latest ────────────────────────────────────────────────────────────────

class _Latest extends ConsumerWidget {
  const _Latest();

  static const _shown = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spends = ref.watch(recentSpendsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Latest', style: AppTextStyles.titleSmall)),
            if (spends != null && spends.length > _shown)
              TextButton(
                onPressed: () => showAppSheet(
                  context,
                  (_) => DarkSheet(
                    title: 'Latest',
                    child: Column(
                      children: [for (final s in spends) _SpendRow(spend: s)],
                    ),
                  ),
                ),
                child: Text(
                  'See all',
                  style: AppTextStyles.bodySmall.copyWith(
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
          ],
        ),
        if (spends != null && spends.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Nothing yet. Tap Potli and say “Chai 20”.',
              style: AppTextStyles.bodyMedium,
            ),
          )
        else
          for (final s in (spends ?? const <RecentSpend>[]).take(_shown))
            _SpendRow(spend: s),
      ],
    );
  }
}

class _SpendRow extends StatelessWidget {
  const _SpendRow({required this.spend});
  final RecentSpend spend;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.hairline)),
    ),
    child: Row(
      children: [
        IconBadge(icon: categoryIcon(spend.category)),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                spend.title,
                style: AppTextStyles.bodySemibold,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${spend.roomName ?? 'Just you'}, ${relativeDay(spend.when)}',
                style: AppTextStyles.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Text(formatPaise(spend.myPaise), style: AppTextStyles.bodySemibold),
      ],
    ),
  );
}

// ── Small pieces ──────────────────────────────────────────────────────────

class _Card extends StatelessWidget {
  const _Card({required this.child, this.color, this.onTap});
  final Widget child;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: AppColors.cardDecoration(color: color),
      child: child,
    );
    return onTap == null
        ? card
        : Semantics(
            button: true,
            child: PressSpring(onTap: onTap, child: card),
          );
  }
}

class _Amount extends StatelessWidget {
  const _Amount(this.paise, {this.color});
  final int paise;
  final Color? color;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: MoneyText(
      valueInPaise: paise,
      color: color,
      heroSize: 27,
      showDecimals: false,
    ),
  );
}

/// Looks like a button; the whole card around it is what you tap.
class _Pill extends StatelessWidget {
  const _Pill(this.label, {this.solid = false});
  final String label;
  final bool solid;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
    decoration: BoxDecoration(
      color: solid ? AppColors.btn : Colors.white,
      borderRadius: BorderRadius.circular(100),
      border: Border.all(
        color: solid ? AppColors.btn : AppColors.ink,
        width: 1.3,
      ),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        fontFamily: AppTextStyles.family(FontWeight.w700),
        fontWeight: FontWeight.w700,
        color: solid ? AppColors.onBtn : AppColors.ink,
      ),
    ),
  );
}
