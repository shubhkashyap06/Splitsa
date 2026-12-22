import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// A small square with an icon. [sunny] fills it with the accent.
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    this.tone,
    this.size = 38.0,
    this.sunny = false,
  });

  final IconData icon;
  final Color? tone;
  final double size;
  final bool sunny;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: sunny ? AppColors.sun : AppColors.fog,
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: Icon(
        icon,
        color: sunny ? AppColors.ink : tone ?? AppColors.textPrimary,
        size: size * 0.54,
      ),
    );
  }
}
