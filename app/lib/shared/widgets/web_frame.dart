/// WebFrame — keeps the phone-first layout looking right on wide screens.
///
/// On a narrow window (a phone, or a small browser) it does nothing. On a
/// wide one (desktop web, tablets in landscape) the whole app — pages,
/// bottom sheets and dialogs alike, since the Navigator sits inside it —
/// renders in a centred column instead of stretching edge to edge.
/// MediaQuery is narrowed to that column, so anything that sizes itself
/// from the screen width sees the column's width.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Widest the app column gets on large screens.
const double kAppColumnMaxWidth = 600;

/// Windows narrower than this render full-bleed, as on a phone.
const double _frameBreakpoint = 720;

class WebFrame extends StatelessWidget {
  const WebFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (mq.size.width < _frameBreakpoint) return child;

    final column = Size(kAppColumnMaxWidth, mq.size.height);
    return ColoredBox(
      color: AppColors.isNight
          ? Color.lerp(AppColors.background, Colors.black, 0.35)!
          : Color.lerp(AppColors.background, Colors.black, 0.04)!,
      child: Center(
        child: Container(
          width: kAppColumnMaxWidth,
          decoration: BoxDecoration(
            color: AppColors.background,
            border: Border.symmetric(
              vertical: BorderSide(color: AppColors.tabBarBorder),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 40,
                spreadRadius: -8,
              ),
            ],
          ),
          child: MediaQuery(
            data: mq.copyWith(size: column),
            child: ClipRect(child: child),
          ),
        ),
      ),
    );
  }
}

/// Lets a mouse or trackpad drag-scroll lists too (Flutter only lets touch
/// drag by default), so horizontal chip rows are usable on the web.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}
