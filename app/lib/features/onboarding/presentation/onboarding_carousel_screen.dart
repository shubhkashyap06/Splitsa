/// Onboarding — three yellow slides, then email sign-in. Looks the same in
/// Day and Night.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../shared/widgets/motion.dart';
import '../../../shared/widgets/sheets.dart';
import 'widgets/onboarding_illustration.dart';

class OnboardingCarouselScreen extends StatefulWidget {
  const OnboardingCarouselScreen({super.key});

  @override
  State<OnboardingCarouselScreen> createState() =>
      _OnboardingCarouselScreenState();
}

class _Slide {
  const _Slide(this.bold, this.light, this.body, this.type);

  /// First and second line of the headline.
  final String bold;
  final String light;
  final String body;
  final IllustrationType type;
}

class _OnboardingCarouselScreenState extends State<OnboardingCarouselScreen> {
  final _pageController = PageController();
  int _page = 0;

  static const _slides = [
    _Slide(
      'One bill.',
      'Fair shares.',
      'Add a bill and pick the room. Everyone sees what they owe.',
      IllustrationType.split,
    ),
    _Slide(
      'Say it.',
      'It’s saved.',
      'Tell Potli what you spent. Skip the forms.',
      IllustrationType.speak,
    ),
    _Slide(
      'Your salary',
      'stays yours.',
      'Roommates see shared bills. Never your salary or budget.',
      IllustrationType.private,
    ),
  ];

  bool get _last => _page == _slides.length - 1;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToSignIn() =>
      context.pushNamed('auth-otp', queryParameters: {'email': ''});

  void _next() {
    if (_last) {
      _goToSignIn();
    } else {
      _pageController.nextPage(duration: Motion.slow, curve: Motion.settle);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: AppColors.sun,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemCount: _slides.length,
                  itemBuilder: (context, i) => _SlideView(slide: _slides[i]),
                ),
              ),
              Semantics(
                label: 'Page ${_page + 1} of ${_slides.length}',
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _slides.length; i++)
                      AnimatedContainer(
                        duration: Motion.quick,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == _page ? 22 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: i == _page ? AppColors.ink : Colors.white,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                child: PillButton(
                  label: _last ? 'Get started' : 'Next',
                  trailingIcon: Icons.arrow_forward,
                  color: AppColors.ink,
                  foreground: Colors.white,
                  onPressed: _next,
                ),
              ),
              TextButton(
                onPressed: _goToSignIn,
                child: const Text(
                  'I already have an account',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 14,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.slide});
  final _Slide slide;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Center(child: OnboardingIllustration(type: slide.type)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TwoLineTitle(slide.bold, slide.light, color: AppColors.ink),
              const SizedBox(height: 12),
              Text(
                slide.body,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The intro and login headline: one heavy line, one light line.
class TwoLineTitle extends StatelessWidget {
  const TwoLineTitle(this.bold, this.light, {super.key, required this.color});
  final String bold;
  final String light;
  final Color color;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: '$bold\n',
      children: [
        TextSpan(
          text: light,
          style: TextStyle(
            fontFamily: AppTextStyles.family(FontWeight.w400),
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    ),
    style: TextStyle(
      fontSize: 34,
      height: 1.06,
      fontFamily: AppTextStyles.family(FontWeight.w800),
      fontWeight: FontWeight.w800,
      letterSpacing: -0.7,
      color: color,
    ),
  );
}
