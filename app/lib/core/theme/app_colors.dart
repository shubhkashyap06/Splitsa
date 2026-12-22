/// Design tokens — colour, for both the Day and Night themes.
///
/// Every colour comes from here; widgets never hard-code a hex value.
/// `AppColors.x` reads from the active [SplitsaPalette], which the app root
/// swaps when the theme changes (and rebuilds the tree), so the same call
/// site paints correctly in both themes. See docs/UI_UX_SPEC.md §1.
///
/// Colour discipline:
///   • [AppColors.sun] — the one accent, only ever a fill (money coming
///     in, the active tab, today)
///   • [rust] — money the user owes, errors, destructive actions
///   • everything else is ink on paper
/// [marigold] and [jade] are older names kept for their call sites; both
/// are plain ink in Day and the accent in Night.
library;

import 'package:flutter/material.dart';

class SplitsaPalette {
  const SplitsaPalette({
    required this.brightness,
    required this.background,
    required this.card,
    required this.cardBorder,
    required this.hairline,
    required this.fog,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.btn,
    required this.onBtn,
    required this.marigold,
    required this.marigoldInk,
    required this.marigoldTint,
    required this.rust,
    required this.rustInk,
    required this.rustTint,
    required this.jade,
    required this.jadeInk,
    required this.jadeTint,
    required this.lilacTint,
    required this.lilacInk,
    required this.skyTint,
    required this.skyInk,
    required this.glass,
    required this.glow,
    required this.cardShadow,
  });

  final Brightness brightness;
  final Color background;
  final Color card;
  final Color cardBorder;
  final Color hairline;
  final Color fog;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color btn;
  final Color onBtn;
  final Color marigold;
  final Color marigoldInk;
  final Color marigoldTint;
  final Color rust;
  final Color rustInk;
  final Color rustTint;
  final Color jade;
  final Color jadeInk;
  final Color jadeTint;
  final Color lilacTint;
  final Color lilacInk;
  final Color skyTint;
  final Color skyInk;
  final Color glass;
  final Color glow;
  final List<BoxShadow> cardShadow;

  /// Day — off-white paper, white cards, thin black outlines.
  static const day = SplitsaPalette(
    brightness: Brightness.light,
    background: Color(0xFFF8F6F1),
    card: Color(0xFFFFFFFF),
    cardBorder: Color(0xFF1D1C1A),
    hairline: Color(0xFFDCD8CE),
    fog: Color(0xFFECE8DD),
    textPrimary: Color(0xFF1D1C1A),
    textSecondary: Color(0xFF625E56),
    textTertiary: Color(0xFF77726A),
    btn: Color(0xFF1D1C1A),
    onBtn: Color(0xFFFFFFFF),
    marigold: Color(0xFF1D1C1A),
    marigoldInk: Color(0xFF1D1C1A),
    marigoldTint: Color(0xFFFFEFC4),
    rust: Color(0xFFB23A1E),
    rustInk: Color(0xFF8A2D17),
    rustTint: Color(0xFFFBE6DE),
    jade: Color(0xFF1D1C1A),
    jadeInk: Color(0xFF1D1C1A),
    jadeTint: Color(0xFFFFEFC4),
    lilacTint: Color(0xFFECE8DD),
    lilacInk: Color(0xFF1D1C1A),
    skyTint: Color(0xFFECE8DD),
    skyInk: Color(0xFF1D1C1A),
    glass: Color(0xC7FFFFFF),
    glow: Color(0xFFFFC233),
    cardShadow: [],
  );

  /// Night — warm charcoal, lifted cards, the same accent.
  static const night = SplitsaPalette(
    brightness: Brightness.dark,
    background: Color(0xFF141311),
    card: Color(0xFF1F1D1A),
    cardBorder: Color(0xFF6F6A60),
    hairline: Color(0xFF35332F),
    fog: Color(0xFF34312C),
    textPrimary: Color(0xFFF8F6F1),
    textSecondary: Color(0xFFB9B4A8),
    textTertiary: Color(0xFF969084),
    btn: Color(0xFFF8F6F1),
    onBtn: Color(0xFF1D1C1A),
    marigold: Color(0xFFFFC233),
    marigoldInk: Color(0xFFFFD676),
    marigoldTint: Color(0x29FFC233),
    rust: Color(0xFFF29A80),
    rustInk: Color(0xFFEBB5A5),
    rustTint: Color(0x24F08A6E),
    jade: Color(0xFFFFC233),
    jadeInk: Color(0xFFFFD676),
    jadeTint: Color(0x29FFC233),
    lilacTint: Color(0xFF34312C),
    lilacInk: Color(0xFFF8F6F1),
    skyTint: Color(0xFF34312C),
    skyInk: Color(0xFFF8F6F1),
    glass: Color(0xB81C1C21),
    glow: Color(0xFFFFC233),
    cardShadow: [],
  );
}

abstract final class AppColors {
  /// Set by the app root before each build of the tree (see main.dart).
  static SplitsaPalette current = SplitsaPalette.day;

  // ── Brand — the same in Day and Night ─────────────────────────────────
  /// The one accent. Always a fill, never text; pair it with [ink].
  static const Color sun = Color(0xFFFFC233);
  static const Color ink = Color(0xFF1D1C1A);
  static const Color paper = Color(0xFFF8F6F1);

  static bool get isNight => current.brightness == Brightness.dark;

  // ── Surfaces ──────────────────────────────────────────────────────────
  static Color get background => current.background;
  static Color get card => current.card;
  static Color get cardBorder => current.cardBorder;
  static Color get fog => current.fog;

  /// Quiet divider between list rows (cards use [cardBorder]).
  static Color get hairline => current.hairline;
  static List<BoxShadow> get cardShadow => current.cardShadow;
  static Color get glow => current.glow;

  // ── Text ──────────────────────────────────────────────────────────────
  static Color get textPrimary => current.textPrimary;
  static Color get textSecondary => current.textSecondary;
  static Color get textTertiary => current.textTertiary;

  // ── Buttons (the one solid pill: ink in Day, cream in Night) ──────────
  static Color get btn => current.btn;
  static Color get onBtn => current.onBtn;

  // ── Money accents (names kept from v1 so call sites stay readable) ────
  static Color get marigold => current.marigold;
  static Color get marigoldInk => current.marigoldInk;
  static Color get marigoldTint => current.marigoldTint;
  static Color get marigoldBorder => current.marigoldTint;
  static Color get rust => current.rust;
  static Color get rustInk => current.rustInk;
  static Color get rustTint => current.rustTint;
  static Color get rustBorder => current.rustTint;
  static Color get jade => current.jade;
  static Color get jadeInk => current.jadeInk;
  static Color get jadeTint => current.jadeTint;

  // ── Decoration only ───────────────────────────────────────────────────
  static Color get lilacTint => current.lilacTint;
  static Color get lilacInk => current.lilacInk;
  static Color get skyTint => current.skyTint;
  static Color get skyInk => current.skyInk;

  // ── Legacy aliases (v1 call sites) ────────────────────────────────────
  static Color get white => current.btn;
  static Color get black => current.onBtn;
  static Color get inputBg => current.card;
  static Color get inputText => current.textPrimary;
  static Color get tabBarBg => current.glass;
  static Color get tabBarBorder => current.cardBorder;

  // ── Pot card gradients (gradients live ONLY on Pot cards) ─────────────
  static const Color potGradientAmberStart = Color(0xFFF4B979);
  static const Color potGradientAmberEnd = Color(0xFFE8925A);
  static const Color potGradientJadeStart = Color(0xFF7FBFAE);
  static const Color potGradientJadeEnd = Color(0xFF2F7D6D);
  static const Color potGradientRustStart = Color(0xFFB9B0EC);
  static const Color potGradientRustEnd = Color(0xFF8E84D6);

  /// The standard card: flat, thin outline, small corners.
  static BoxDecoration cardDecoration({double radius = 12, Color? color}) =>
      BoxDecoration(
        color: color ?? card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: cardBorder),
        boxShadow: cardShadow,
      );
}
