/// The three intro pictures. Each one shows what the app really does, built
/// from the same cards the app uses. Always black and white on yellow, in Day
/// and in Night.
library;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../shared/widgets/icon_badge.dart';
import '../../../../shared/widgets/potli_face.dart';

enum IllustrationType { split, speak, private }

class OnboardingIllustration extends StatelessWidget {
  const OnboardingIllustration({super.key, required this.type});
  final IllustrationType type;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: FittedBox(
      child: SizedBox(
        width: 340,
        height: 376,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: AppColors.ink, fontSize: 14),
          child: switch (type) {
            IllustrationType.split => const _SplitArt(),
            IllustrationType.speak => const _SpeakArt(),
            IllustrationType.private => const _PrivateArt(),
          },
        ),
      ),
    ),
  );
}

final _bold = TextStyle(
  fontFamily: AppTextStyles.family(FontWeight.w700),
  fontWeight: FontWeight.w700,
);
final _big = TextStyle(
  fontFamily: AppTextStyles.family(FontWeight.w800),
  fontSize: 27,
  fontWeight: FontWeight.w800,
  letterSpacing: -0.8,
  height: 1.1,
);
const _muted = TextStyle(fontSize: 13, color: Color(0xFF625E56));

BoxDecoration _paper({Color color = Colors.white, double radius = 12}) =>
    BoxDecoration(
      color: color,
      border: Border.all(color: AppColors.ink, width: 1.4),
      borderRadius: BorderRadius.circular(radius),
    );

/// One bill, torn into four equal shares.
class _SplitArt extends StatelessWidget {
  const _SplitArt();

  static const _shares = [
    ('You', 30.0, 98.0, -4.0),
    ('Aditi', 72.0, 164.0, 3.0),
    ('Kabir', 38.0, 231.0, -3.0),
    ('Meera', 82.0, 298.0, 4.0),
  ];

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned(
        left: 34,
        top: 26,
        width: 272,
        child: Container(
          padding: const EdgeInsets.all(16),
          color: AppColors.ink,
          child: DefaultTextStyle.merge(
            style: _bold.copyWith(fontSize: 16, color: Colors.white),
            child: const Row(
              children: [
                Expanded(child: Text('Beach shack dinner')),
                Text('₹3,800'),
              ],
            ),
          ),
        ),
      ),
      for (final (name, x, y, tilt) in _shares)
        Positioned(
          left: x,
          top: y,
          width: 226,
          child: Transform.rotate(
            angle: tilt * 3.14159 / 180,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: _paper(radius: 0),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.sun,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.ink, width: 1.3),
                    ),
                    child: Text(name[0], style: _bold),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(name, style: _bold.copyWith(fontSize: 15)),
                  ),
                  Text('₹950', style: _bold.copyWith(fontSize: 17)),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

/// Say it, and it becomes a saved expense.
class _SpeakArt extends StatelessWidget {
  const _SpeakArt();

  static const _wave = [
    8.0, 18.0, 30.0, 14.0, 36.0, 22.0, 42.0, 26.0, //
    12.0, 32.0, 20.0, 38.0, 16.0, 26.0, 10.0,
  ];

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 24,
        top: 26,
        width: 262,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: const BoxDecoration(
            color: AppColors.ink,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(22),
              topRight: Radius.circular(22),
              bottomRight: Radius.circular(22),
              bottomLeft: Radius.circular(4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    for (final h in _wave)
                      Container(
                        width: 4,
                        height: h,
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          color: AppColors.sun,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '“Chai twenty rupees”',
                style: _bold.copyWith(fontSize: 20, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
      const Positioned(left: 14, top: 176, child: PotliFace(size: 168)),
      Positioned(
        right: 18,
        top: 200,
        width: 142,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: _paper(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconBadge(icon: Icons.local_cafe_outlined, sunny: true),
              const SizedBox(height: 9),
              Text('Chai', style: _bold.copyWith(fontSize: 16)),
              const Text('Food, today', style: _muted),
              const SizedBox(height: 4),
              Text('₹20', style: _big),
              const SizedBox(height: 2),
              Text('Saved', style: _bold),
            ],
          ),
        ),
      ),
    ],
  );
}

/// The same person, seen by themselves and by a roommate.
class _PrivateArt extends StatelessWidget {
  const _PrivateArt();

  @override
  Widget build(BuildContext context) {
    Widget hidden(double width) => Container(
      width: width,
      height: 20,
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(3),
      ),
    );
    Widget card(double tilt, List<Widget> children) => Transform.rotate(
      angle: tilt * 3.14159 / 180,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: _paper(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );

    return Stack(
      children: [
        Positioned(
          left: 24,
          top: 28,
          width: 236,
          child: card(-2, [
            Text('What you see', style: _bold),
            const SizedBox(height: 10),
            const Text('Salary', style: _muted),
            Text('₹65,000', style: _big),
            const SizedBox(height: 8),
            const Text('Budget', style: _muted),
            Text('₹30,000', style: _big),
          ]),
        ),
        Positioned(
          right: 22,
          top: 206,
          width: 236,
          child: card(3, [
            Row(
              children: [
                Expanded(child: Text('What Aditi sees', style: _bold)),
                const Icon(Icons.lock_outline, size: 20, color: AppColors.ink),
              ],
            ),
            const SizedBox(height: 10),
            const Text('Salary', style: _muted),
            const SizedBox(height: 5),
            hidden(128),
            const SizedBox(height: 8),
            const Text('Budget', style: _muted),
            const SizedBox(height: 5),
            hidden(112),
          ]),
        ),
      ],
    );
  }
}
