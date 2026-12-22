/// PillTabBar — the black tab bar with Potli in the middle.
///
/// Behaviour:
///   • Home / Rooms / Potli / Pots / Insights, icons only (each has a label
///     for screen readers)
///   • A yellow circle slides to the active tab
///   • Potli sits above the bar. He never becomes "active": a tap calls
///     [onAddPressed] (voice assistant), a long press [onAddLongPressed]
library;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import 'motion.dart';
import 'potli_face.dart';

const _tabs = [
  (Icons.home_outlined, Icons.home_rounded, 'Home'),
  (Icons.group_outlined, Icons.group_rounded, 'Rooms'),
  null, // Potli
  (Icons.savings_outlined, Icons.savings_rounded, 'Pots'),
  (Icons.bar_chart_outlined, Icons.bar_chart_rounded, 'Your money'),
];

const _barHeight = 60.0;
const _potliSize = 72.0;

/// How far Potli pokes out above the bar.
const _potliRise = 24.0;

class PillTabBar extends StatelessWidget {
  const PillTabBar({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    required this.onAddPressed,
    this.onAddLongPressed,
  });

  /// 0=Home, 1=Rooms, 2=Potli (never set as active), 3=Pots, 4=Insights
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onAddPressed;

  /// Long-press on Potli (opens the classic add form).
  final VoidCallback? onAddLongPressed;

  @override
  Widget build(BuildContext context) {
    // On a wide window the bar stays pill-sized and centred instead of
    // stretching, which would spread five icons across the whole screen.
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          // The extra height on top keeps all of Potli tappable.
          child: SizedBox(
            height: _barHeight + _potliRise,
            child: LayoutBuilder(
              builder: (context, box) {
                final slot = box.maxWidth / 5;
                return Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: _barHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.ink,
                          borderRadius: BorderRadius.circular(100),
                          border: AppColors.isNight
                              ? Border.all(
                                  color: AppColors.cardBorder,
                                  width: 1.3,
                                )
                              : null,
                        ),
                      ),
                    ),
                    if (currentIndex != 2)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        left: slot * currentIndex + (slot - 44) / 2,
                        bottom: (_barHeight - 44) / 2,
                        width: 44,
                        height: 44,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.sun,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    for (final (i, tab) in _tabs.indexed)
                      if (tab != null)
                        Positioned(
                          left: slot * i,
                          bottom: 0,
                          width: slot,
                          height: _barHeight,
                          child: _TabButton(
                            icon: i == currentIndex ? tab.$2 : tab.$1,
                            label: tab.$3,
                            active: i == currentIndex,
                            onTap: () => onTabSelected(i),
                          ),
                        ),
                    Positioned(
                      left: (box.maxWidth - _potliSize) / 2,
                      top: 0,
                      child: _PotliButton(
                        onTap: onAddPressed,
                        onLongPress: onAddLongPressed,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: active,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Icon(
        icon,
        size: 23,
        color: active ? AppColors.ink : AppColors.paper,
      ),
    ),
  );
}

class _PotliButton extends StatelessWidget {
  const _PotliButton({required this.onTap, this.onLongPress});
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Potli, voice assistant. Long press to add an expense by hand',
    child: PressSpring(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        width: _potliSize,
        height: _potliSize,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.ink, width: 3),
        ),
        alignment: Alignment.center,
        child: const PotliFace(size: 48),
      ),
    ),
  );
}
