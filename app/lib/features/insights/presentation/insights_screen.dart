/// Your money — salary, where this month's money went, and week by week.
/// Everything here is private to the user.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../data/local/device_prefs.dart';
import '../../../shared/widgets/icon_badge.dart';
import '../../../shared/widgets/money_charts.dart';
import '../../../shared/widgets/motion.dart';
import '../../home/application/home_providers.dart';
import '../../profile/presentation/widgets/edit_field_sheets.dart';
import '../../recommendations/recommendation_models.dart';
import '../application/insights_providers.dart';
import 'widgets/nudge_sheet.dart';

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(budgetSnapshotProvider);
    final data = ref.watch(insightsProvider).valueOrNull;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 120),
          children: [
            Text('Your money', style: AppTextStyles.titleLarge),
            Text(
              DateFormat('MMMM y').format(DateTime.now()),
              style: AppTextStyles.bodySmall,
            ),
            const SizedBox(height: AppSpacing.lg),
            if (month != null) ...[
              _SalaryCard(month: month),
              const SizedBox(height: AppSpacing.xl),
              Text('Where it went', style: AppTextStyles.titleSmall),
              const SizedBox(height: 10),
              _Categories(totals: month.spentByCategory),
              const SizedBox(height: AppSpacing.md),
              Text('Week by week', style: AppTextStyles.titleSmall),
              const SizedBox(height: 10),
              _Weeks(byDay: month.spentByDay),
            ],
            if (data?.nudge case final nudge?) ...[
              const SizedBox(height: AppSpacing.xl),
              _NudgeRow(nudge: nudge),
            ],
            if (data != null) ...[
              const SizedBox(height: AppSpacing.xl),
              Text('Your pattern', style: AppTextStyles.titleSmall),
              const SizedBox(height: 4),
              Text(
                '${personaLabel(data.persona)}. '
                '${personaExplainer(data.persona, data.features)}',
                style: AppTextStyles.bodyMedium.copyWith(height: 1.45),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SalaryCard extends ConsumerWidget {
  const _SalaryCard({required this.month});
  final BudgetSnapshot month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salary = ref.watch(salaryProvider);
    final used = month.spentPaise + month.savedInPotsPaise;
    final left = (salary ?? 0) - used;

    return Semantics(
      button: true,
      child: PressSpring(
        onTap: () => EditSalarySheet.show(context),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: AppColors.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      salary == null
                          ? 'Spent this month'
                          : left < 0
                          ? 'Over your salary by'
                          : 'Salary left',
                      style: AppTextStyles.bodySemibold,
                    ),
                  ),
                  Icon(
                    Icons.lock_outline,
                    size: 15,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 4),
                  Text('Only you see this', style: AppTextStyles.bodySmall),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                formatPaise(salary == null ? month.spentPaise : left.abs()),
                style: AppTextStyles.moneyHero(
                  color: salary != null && left < 0 ? AppColors.rust : null,
                ).copyWith(fontSize: 36),
              ),
              const SizedBox(height: 10),
              if (salary == null)
                Text(
                  'Add your salary to see what’s left of it.',
                  style: AppTextStyles.bodySmall.copyWith(
                    decoration: TextDecoration.underline,
                  ),
                )
              else ...[
                _SalaryBar(used: salary == 0 ? 1 : used / salary),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        month.savedInPotsPaise > 0
                            ? 'Spent ${formatPaise(month.spentPaise)}, '
                                  'saved ${formatPaise(month.savedInPotsPaise)}'
                            : 'Spent ${formatPaise(month.spentPaise)}',
                        style: AppTextStyles.bodySmall,
                      ),
                    ),
                    Text(
                      'Salary ${formatPaise(salary)}',
                      style: AppTextStyles.bodySmall,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Black is gone, yellow is what's left.
class _SalaryBar extends StatelessWidget {
  const _SalaryBar({required this.used});
  final double used;

  @override
  Widget build(BuildContext context) => Container(
    height: 22,
    alignment: Alignment.centerLeft,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: AppColors.sun,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: AppColors.cardBorder, width: 1.3),
    ),
    child: FractionallySizedBox(
      widthFactor: used.clamp(0.0, 1.0),
      heightFactor: 1,
      child: const ColoredBox(color: AppColors.ink),
    ),
  );
}

class _Categories extends StatelessWidget {
  const _Categories({required this.totals});
  final Map<String, int> totals;

  @override
  Widget build(BuildContext context) {
    final entries = totals.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          'Nothing spent yet this month.',
          style: AppTextStyles.bodyMedium,
        ),
      );
    }
    return Column(
      children: [
        for (final e in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 84,
                  child: Text(
                    e.key,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: MoneyBar(fraction: e.value / entries.first.value),
                ),
                const SizedBox(width: 11),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 62),
                  child: Text(
                    formatPaise(e.value),
                    textAlign: TextAlign.right,
                    style: AppTextStyles.bodySemibold,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One bar per week of the month so far; the current week is yellow.
class _Weeks extends StatelessWidget {
  const _Weeks({required this.byDay});
  final Map<int, int> byDay;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    final weeks = [
      for (var start = 1; start <= now.day; start += 7)
        (
          start: start,
          end: start + 6 > lastDay ? lastDay : start + 6,
          paise: [
            for (var d = start; d < start + 7; d++) byDay[d] ?? 0,
          ].fold(0, (int a, int b) => a + b),
        ),
    ];
    final most = weeks.map((w) => w.paise).reduce((a, b) => a > b ? a : b);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, w) in weeks.indexed) ...[
          if (i > 0) const SizedBox(width: 9),
          Expanded(
            child: Column(
              children: [
                FittedBox(
                  child: Text(
                    formatPaise(w.paise),
                    style: AppTextStyles.bodySemibold,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  height: most == 0 ? 4 : 4 + 84 * w.paise / most,
                  decoration: BoxDecoration(
                    color: i == weeks.length - 1
                        ? AppColors.sun
                        : AppColors.textPrimary,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(5),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  w.start == w.end ? '${w.start}' : '${w.start}–${w.end}',
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _NudgeRow extends StatelessWidget {
  const _NudgeRow({required this.nudge});
  final SavingsNudge nudge;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: PressSpring(
      onTap: () => NudgeSheet.show(context, nudge),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppColors.cardDecoration(),
        child: Row(
          children: [
            const IconBadge(icon: Icons.savings_outlined, sunny: true),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'You could save ${formatPaise(nudge.recommendedAmountPaise)}',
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
    ),
  );
}
