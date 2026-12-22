/// The charts the app uses everywhere: a month of spending as dots, and plain
/// bars for "how much of this".
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/money.dart';
import 'avatar_widget.dart';

/// One dot per day of the month. The bigger the dot, the bigger the spend;
/// today is ringed and the days still to come are outlines.
class SpendDots extends StatelessWidget {
  const SpendDots({super.key, required this.byDay, required this.today});

  /// Day of the month (1-based) → paise spent.
  final Map<int, int> byDay;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final days = DateTime(today.year, today.month + 1, 0).day;
    final biggest = byDay.values.fold<int>(0, math.max);
    final spentDays = byDay.values.where((v) => v > 0).length;

    return Semantics(
      label: 'You spent money on $spentDays of ${today.day} days so far',
      // Plain rows, not a grid view: this sits in cards that match heights.
      child: Column(
        children: [
          for (var start = 1; start <= days; start += 7) ...[
            if (start > 1) const SizedBox(height: 5),
            Row(
              children: [
                for (var day = start; day < start + 7; day++) ...[
                  if (day > start) const SizedBox(width: 5),
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: day > days
                          ? null
                          : _Dot(
                              // Square root, so the dot's area matches the
                              // amount.
                              size: (byDay[day] ?? 0) == 0
                                  ? 0
                                  : 0.26 +
                                        0.74 * math.sqrt(byDay[day]! / biggest),
                              isToday: day == today.day,
                              isAhead: day > today.day,
                            ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({
    required this.size,
    required this.isToday,
    required this.isAhead,
  });
  final double size;
  final bool isToday;
  final bool isAhead;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: isAhead ? null : AppColors.fog,
      border: isAhead
          ? Border.all(color: AppColors.hairline, width: 1.2)
          : null,
      boxShadow: isToday
          ? [
              const BoxShadow(color: AppColors.sun, spreadRadius: 3),
              BoxShadow(color: AppColors.card, spreadRadius: 1),
            ]
          : null,
    ),
    alignment: Alignment.center,
    child: size == 0
        ? null
        : FractionallySizedBox(
            widthFactor: size,
            heightFactor: size,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.textPrimary,
              ),
            ),
          ),
  );
}

/// A flat horizontal bar. [sunny] is money coming to you.
class MoneyBar extends StatelessWidget {
  const MoneyBar({
    super.key,
    required this.fraction,
    this.height = 20,
    this.sunny = false,
    this.color,
  });
  final double fraction;
  final double height;
  final bool sunny;
  final Color? color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: Container(
      height: height,
      color: AppColors.fog,
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        builder: (context, f, _) => FractionallySizedBox(
          widthFactor: f,
          heightFactor: 1,
          child: ColoredBox(
            color: color ?? (sunny ? AppColors.sun : AppColors.textPrimary),
          ),
        ),
      ),
    ),
  );
}

/// A person, a bar and an amount: "Kabir ▬▬▬▬ ₹3,960".
class PersonBar extends StatelessWidget {
  const PersonBar({
    super.key,
    required this.name,
    required this.id,
    required this.paise,
    required this.fraction,
    this.sunny = false,
  });
  final String name;
  final String id;
  final int paise;
  final double fraction;
  final bool sunny;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SplitsaAvatar(name: name, tone: toneFor(id), size: 36),
      const SizedBox(width: 11),
      SizedBox(
        width: 58,
        child: Text(
          name.split(' ').first,
          style: AppTextStyles.bodySemibold,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: MoneyBar(fraction: fraction, sunny: sunny),
      ),
      const SizedBox(width: 11),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 56),
        child: Text(
          formatPaise(paise),
          textAlign: TextAlign.right,
          style: AppTextStyles.bodySemibold,
        ),
      ),
    ],
  );
}
