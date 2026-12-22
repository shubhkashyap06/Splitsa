/// Avatar — circular initials avatar, matching the reference prototype's
/// Avatar component (ui.tsx). Also provides AvatarStack for overlapping
/// avatar groups (split member display in expense feed).
library;

import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';

class SplitsaAvatar extends StatelessWidget {
  const SplitsaAvatar({
    super.key,
    required this.name,
    this.tone,
    this.size = 44.0,
    this.ring = false,
    this.ringColor,
  });

  final String name;
  final Color? tone;
  final double size;

  /// Whether to render the double-ring focus indicator (active selection).
  final bool ring;
  final Color? ringColor;

  /// One letter: two don't fit when avatars overlap.
  String get _initial {
    final n = name.trim();
    return n.isEmpty ? '?' : n.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final fill = tone ?? AppColors.card;
    Widget child = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: Border.all(color: AppColors.cardBorder, width: 1.3),
        boxShadow: ring
            ? [
                BoxShadow(
                  color: AppColors.background,
                  spreadRadius: 2,
                  blurRadius: 0,
                ),
                BoxShadow(
                  color: ringColor ?? AppColors.textPrimary,
                  spreadRadius: 3.5,
                  blurRadius: 0,
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: Text(
        _initial,
        style: TextStyle(
          fontSize: size * 0.42,
          fontFamily: AppTextStyles.family(FontWeight.w800),
          fontWeight: FontWeight.w800,
          // Person colours are all light, in Day and in Night.
          color: tone == null ? AppColors.textPrimary : AppColors.ink,
          height: 1,
        ),
      ),
    );

    return child;
  }
}

/// Overlapping avatar stack — used in expense feed rows to show split members.
/// Renders up to [maxVisible] avatars; if more, shows a "+N" overflow badge.
class AvatarStack extends StatelessWidget {
  const AvatarStack({
    super.key,
    required this.names,
    required this.tones,
    this.size = 22.0,
    this.maxVisible = 4,
  });

  final List<String> names;
  final List<Color> tones;
  final double size;
  final int maxVisible;

  @override
  Widget build(BuildContext context) {
    final showCount = names.length.clamp(0, maxVisible);
    final overflow = names.length - showCount;
    final totalWidth =
        size +
        (showCount - 1) * (size * 0.55) +
        (overflow > 0 ? size * 0.55 : 0);

    return SizedBox(
      width: totalWidth,
      height: size,
      child: Stack(
        children: [
          for (int i = 0; i < showCount; i++)
            Positioned(
              left: i * size * 0.55,
              child: SplitsaAvatar(
                name: names[i],
                tone: i < tones.length ? tones[i] : null,
                size: size,
              ),
            ),
          if (overflow > 0)
            Positioned(
              left: showCount * size * 0.55,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.card,
                  border: Border.all(color: AppColors.cardBorder, width: 1.3),
                ),
                alignment: Alignment.center,
                child: Text(
                  '+$overflow',
                  style: TextStyle(
                    fontSize: size * 0.32,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
