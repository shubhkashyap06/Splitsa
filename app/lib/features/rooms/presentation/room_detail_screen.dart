import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../data/local/database.dart';
import '../../../data/local/local_streams.dart';
import '../../../data/remote/session.dart';
import '../../../data/repositories/expense_repository.dart';
import '../../../data/repositories/settle_repository.dart';
import '../../../shared/widgets/icon_badge.dart';
import '../../../shared/widgets/money_charts.dart';
import '../../../shared/widgets/sheets.dart';
import '../../expenses/presentation/add_flow.dart';
import '../application/room_providers.dart';
import 'widgets/room_invite_sheet.dart';
import 'widgets/settle_list_sheet.dart';
import 'widgets/simplified_sheet.dart';

class RoomDetailScreen extends ConsumerWidget {
  const RoomDetailScreen({super.key, required this.roomId});
  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(roomDetailProvider(roomId));
    final profiles =
        ref.watch(profilesByIdProvider).valueOrNull ??
        const <String, ProfilesTableData>{};
    final me = ref.watch(currentUserIdProvider);
    String name(String id) => nameFor(id, me, profiles);

    if (detail == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(backgroundColor: AppColors.background),
        body: Center(
          child: Text('Loading room…', style: AppTextStyles.bodySmall),
        ),
      );
    }

    final owedToMe = detail.transfers.where((t) => t.payeeId == me).toList();
    final iOwe = detail.transfers.where((t) => t.payerId == me).toList();
    final mine = [...owedToMe, ...iOwe]
      ..sort((x, y) => y.amountPaise.compareTo(x.amountPaise));

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _Header(
            detail: detail,
            getPaise: owedToMe.fold(0, (s, t) => s + t.amountPaise),
            owePaise: iOwe.fold(0, (s, t) => s + t.amountPaise),
            onBack: () =>
                context.canPop() ? context.pop() : context.go('/rooms'),
            onInvite: () => RoomInviteSheet.showInvite(
              context,
              roomId: roomId,
              roomName: detail.room.name,
            ),
            onExplain: () => SimplifiedSheet.show(
              context,
              raw: detail.rawDebts,
              simplified: detail.transfers,
              nameOf: name,
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                for (final t in mine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PersonBar(
                      name: name(t.payeeId == me ? t.payerId : t.payeeId),
                      id: t.payeeId == me ? t.payerId : t.payeeId,
                      paise: t.amountPaise,
                      fraction: t.amountPaise / mine.first.amountPaise,
                      sunny: t.payeeId == me,
                    ),
                  ),
                for (final p in detail.paymentsToMe)
                  _PaymentCard(
                    key: ValueKey(p.id),
                    text:
                        '${name(p.payerId)} paid you ${formatPaise(p.amountPaise)}',
                    when: relativeDay(p.createdAt),
                    onReject: () =>
                        _confirmReject(context, ref, p, name(p.payerId)),
                  ),
                if (detail.feed.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No bills yet',
                      body: detail.memberIds.length < 2
                          ? 'Invite your people with the button up top, then add the first bill.'
                          : 'Add the first one and everyone sees their part.',
                      actionLabel: 'Add a bill',
                      onAction: () =>
                          startAddFlow(context, ref, roomId: roomId),
                    ),
                  )
                else ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Bills', style: AppTextStyles.titleSmall),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            startAddFlow(context, ref, roomId: roomId),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add a bill'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          textStyle: AppTextStyles.bodySemibold,
                        ),
                      ),
                    ],
                  ),
                  for (final item in detail.feed)
                    _BillRow(
                      key: ValueKey(item.expense.id),
                      item: item,
                      payerName: name(item.expense.paidBy),
                      onDelete: canDeleteExpense(item.expense, me)
                          ? () => _confirmDelete(context, ref, item.expense)
                          : null,
                    ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(18, 8, 18, 18),
            child: PillButton(
              label: 'Settle up',
              onPressed: () => SettleListSheet.show(context, roomId: roomId),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmReject(
    BuildContext context,
    WidgetRef ref,
    SettlementsTableData payment,
    String payerName,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: Text('Didn\'t get this money?', style: AppTextStyles.titleSmall),
        content: Text(
          '$payerName will owe ${formatPaise(payment.amountPaise)} again. Everyone in the room will see the new balance.',
          style: AppTextStyles.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Not received',
              style: TextStyle(color: AppColors.rust),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref
          .read(settleRepositoryProvider)
          .rejectPayment(
            payment,
            byUserId: ref.read(currentUserIdProvider) ?? '',
          );
      if (context.mounted) showToast(context, 'Marked as not received');
    } on SettleError catch (err) {
      if (context.mounted) showToast(context, err.message);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ExpensesTableData e,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: Text('Delete this expense?', style: AppTextStyles.titleSmall),
        content: Text(
          '"${e.description}" (${formatPaise(e.amountPaise)}) will be removed for everyone in the room.',
          style: AppTextStyles.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete', style: TextStyle(color: AppColors.rust)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref
          .read(expenseRepositoryProvider)
          .deleteSharedExpense(
            e.id,
            byUserId: ref.read(currentUserIdProvider) ?? '',
          );
    } on ExpenseValidationError catch (err) {
      if (context.mounted) showToast(context, err.message);
    }
  }
}

/// Yellow top: what this room means for me, in one number.
class _Header extends StatelessWidget {
  const _Header({
    required this.detail,
    required this.getPaise,
    required this.owePaise,
    required this.onBack,
    required this.onInvite,
    required this.onExplain,
  });
  final RoomDetail detail;
  final int getPaise;
  final int owePaise;
  final VoidCallback onBack;
  final VoidCallback onInvite;
  final VoidCallback onExplain;

  @override
  Widget build(BuildContext context) {
    final net = getPaise - owePaise;
    final people = detail.memberIds.length;
    const ink = TextStyle(color: AppColors.ink, fontSize: 14);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.sun,
          border: Border(bottom: BorderSide(color: AppColors.ink, width: 1.3)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back, color: AppColors.ink),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            detail.room.name,
                            overflow: TextOverflow.ellipsis,
                            style: ink.copyWith(
                              fontSize: 17,
                              fontFamily: AppTextStyles.family(FontWeight.w700),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            people == 1 ? 'Just you' : '$people people',
                            style: ink.copyWith(fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Invite people',
                      onPressed: onInvite,
                      icon: const Icon(
                        Icons.person_add_alt,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 6, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              net > 0
                                  ? 'You get back'
                                  : net < 0
                                  ? 'You owe'
                                  : 'Nothing to pay, nothing to get',
                              style: ink.copyWith(fontSize: 15),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                net == 0
                                    ? 'All settled'
                                    : formatPaise(net.abs()),
                                style: ink.copyWith(
                                  fontSize: 42,
                                  height: 1.15,
                                  fontFamily: AppTextStyles.family(
                                    FontWeight.w800,
                                  ),
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (detail.transfers.isNotEmpty)
                        TextButton(
                          onPressed: onExplain,
                          child: Text(
                            'See the maths',
                            style: ink.copyWith(
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A payment someone recorded to me, with a way to say it never arrived.
class _PaymentCard extends StatelessWidget {
  const _PaymentCard({
    super.key,
    required this.text,
    required this.when,
    required this.onReject,
  });
  final String text;
  final String when;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Container(
      padding: const EdgeInsets.fromLTRB(13, 8, 4, 8),
      decoration: AppColors.cardDecoration(),
      child: Row(
        children: [
          Icon(Icons.payments_outlined, color: AppColors.textPrimary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: AppTextStyles.bodySemibold),
                const SizedBox(height: 2),
                Text(when, style: AppTextStyles.bodySmall),
              ],
            ),
          ),
          TextButton(
            onPressed: onReject,
            child: Text(
              'Not received?',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textPrimary,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One bill: what it was, who paid, and my part of it.
class _BillRow extends StatelessWidget {
  const _BillRow({
    super.key,
    required this.item,
    required this.payerName,
    required this.onDelete,
  });
  final FeedItem item;
  final String payerName;

  /// Null when I'm not allowed to delete this bill.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final e = item.expense;
    final myPart = item.myPartPaise;
    return Semantics(
      onLongPressHint: onDelete == null ? null : 'Delete this bill',
      child: InkWell(
        onLongPress: onDelete,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.hairline)),
          ),
          child: Row(
            children: [
              IconBadge(icon: categoryIcon(e.category)),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            e.description,
                            style: AppTextStyles.bodySemibold,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (item.pending) ...[
                          const SizedBox(width: 6),
                          const PendingMark(),
                        ],
                      ],
                    ),
                    Text(
                      '$payerName paid ${formatPaise(e.amountPaise)}, ${relativeDay(e.createdAt)}',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    myPart == 0 ? '–' : formatPaise(myPart),
                    style: AppTextStyles.bodySemibold,
                  ),
                  Text(
                    myPart == 0 ? 'not yours' : 'your part',
                    style: AppTextStyles.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
