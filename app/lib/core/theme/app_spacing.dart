/// Design token — spacing scale.
library;

abstract final class AppSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
  static const double xxxl = 32.0;

  // Screen horizontal padding
  static const double screenPadding = 20.0;

  // Corners stay small so cards read as paper, not bubbles.
  static const double radiusCard = 12.0;
  static const double radiusLarge = 20.0; // top of sheets
  static const double radiusMedium = 10.0;
  static const double radiusSmall = 9.0;
  static const double radiusPill = 100.0; // fully rounded
}
