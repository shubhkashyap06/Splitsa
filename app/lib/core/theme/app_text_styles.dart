/// Design token — typography scale.
///
/// Schibsted Grotesk everywhere (set as the theme font in app_theme.dart, so
/// these styles inherit it). Colours read from the active Day/Night palette.
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

abstract final class AppTextStyles {
  /// The font file for [weight]. google_fonts registers every weight as its
  /// own family; without this, bold text is a smeared version of the regular.
  static String? family(FontWeight weight) =>
      GoogleFonts.schibstedGrotesk(fontWeight: weight).fontFamily;

  // ── Hero money numerals ─────────────────────────────────────────────────
  static TextStyle moneyHero({Color? color}) => TextStyle(
    fontSize: 44,
    fontFamily: family(FontWeight.w800),
    fontWeight: FontWeight.w800,
    letterSpacing: -1,
    color: color ?? AppColors.textPrimary,
    height: 1.0,
  );

  static TextStyle moneyCurrency({Color? color}) => TextStyle(
    fontSize: 28,
    fontFamily: family(FontWeight.w700),
    fontWeight: FontWeight.w700,
    color: color ?? AppColors.textPrimary,
    height: 1.0,
  );

  static TextStyle moneyDecimal({Color? color}) => TextStyle(
    fontSize: 20,
    fontFamily: family(FontWeight.w500),
    fontWeight: FontWeight.w500,
    color: (color ?? AppColors.textSecondary).withValues(alpha: 0.55),
    height: 1.0,
  );

  // ── Money amounts in lists ───────────────────────────────────────────────
  static TextStyle moneyList({Color? color}) => TextStyle(
    fontSize: 16,
    fontFamily: family(FontWeight.w800),
    fontWeight: FontWeight.w800,
    color: color ?? AppColors.marigold,
  );

  // ── Page titles ─────────────────────────────────────────────────────────
  static TextStyle get titleLarge => TextStyle(
    fontSize: 28,
    fontFamily: family(FontWeight.w800),
    fontWeight: FontWeight.w800,
    color: AppColors.textPrimary,
    letterSpacing: -0.5,
  );

  static TextStyle get titleMedium => TextStyle(
    fontSize: 24,
    fontFamily: family(FontWeight.w800),
    fontWeight: FontWeight.w800,
    color: AppColors.textPrimary,
    letterSpacing: -0.3,
  );

  static TextStyle get titleSmall => TextStyle(
    fontSize: 17,
    fontFamily: family(FontWeight.w700),
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
  );

  // ── Body ────────────────────────────────────────────────────────────────
  static TextStyle get bodyLarge => TextStyle(
    fontSize: 16,
    fontFamily: family(FontWeight.w500),
    fontWeight: FontWeight.w500,
    color: AppColors.textPrimary,
  );

  static TextStyle get bodySemibold => TextStyle(
    fontSize: 15,
    fontFamily: family(FontWeight.w600),
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static TextStyle get bodyMedium => TextStyle(
    fontSize: 15,
    fontFamily: family(FontWeight.w400),
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static TextStyle get bodySmall => TextStyle(
    fontSize: 13,
    fontFamily: family(FontWeight.w400),
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  // ── Labels ──────────────────────────────────────────────────────────────
  /// Small-caps / all-caps label above hero numbers
  static TextStyle get labelCaps => TextStyle(
    fontSize: 11,
    fontFamily: family(FontWeight.w600),
    fontWeight: FontWeight.w600,
    color: AppColors.textSecondary,
    letterSpacing: 0.8,
  );

  static TextStyle get labelSmall => TextStyle(
    fontSize: 12,
    fontFamily: family(FontWeight.w600),
    fontWeight: FontWeight.w600,
    color: AppColors.textSecondary,
  );

  // ── Buttons ─────────────────────────────────────────────────────────────
  static TextStyle get button => TextStyle(
    fontSize: 16,
    fontFamily: family(FontWeight.w700),
    fontWeight: FontWeight.w700,
    letterSpacing: 0.1,
  );

  static TextStyle get buttonSmall => TextStyle(
    fontSize: 13,
    fontFamily: family(FontWeight.w600),
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  );
}
