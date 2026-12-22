/// Email OTP entry screen — two stages:
///   1. Email entry (no +91 chip — this is email, not phone)
///   2. 6-digit OTP boxes with auto-advance and "Resend in 0:30" countdown
///
/// Auth wired to Supabase email OTP via [AuthNotifier].
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_durations.dart';
import '../../../shared/widgets/potli_face.dart';
import '../../../shared/widgets/sheets.dart';
import '../../auth/application/auth_provider.dart';
import 'onboarding_carousel_screen.dart';

class EmailOtpScreen extends ConsumerStatefulWidget {
  const EmailOtpScreen({super.key, required this.email});
  final String email; // pre-filled if coming back to this screen

  @override
  ConsumerState<EmailOtpScreen> createState() => _EmailOtpScreenState();
}

class _EmailOtpScreenState extends ConsumerState<EmailOtpScreen> {
  final _emailController = TextEditingController();
  bool _otpSent = false;
  String _email = '';

  // OTP entry
  final _otpControllers = List.generate(6, (_) => TextEditingController());
  final _otpFocusNodes = List.generate(6, (_) => FocusNode());

  // Countdown timer
  Timer? _resendTimer;
  int _secondsLeft = 30;
  bool _canResend = false;

  @override
  void initState() {
    super.initState();
    _emailController.text = widget.email;
  }

  @override
  void dispose() {
    _emailController.dispose();
    for (final c in _otpControllers) {
      c.dispose();
    }
    for (final f in _otpFocusNodes) {
      f.dispose();
    }
    _resendTimer?.cancel();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid email address')),
      );
      return;
    }
    _email = email;

    await ref.read(authNotifierProvider.notifier).sendEmailOtp(email);

    final state = ref.read(authNotifierProvider);
    if (state is AsyncError) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Couldn't send the code — check your connection and try again",
            ),
          ),
        );
      }
      return;
    }

    setState(() {
      _otpSent = true;
      _startCountdown();
    });
    // Auto-focus first OTP box
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted) _otpFocusNodes[0].requestFocus();
    });
  }

  void _startCountdown() {
    _secondsLeft = 30;
    _canResend = false;
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_secondsLeft <= 1) {
        t.cancel();
        if (mounted) setState(() => _canResend = true);
      } else {
        if (mounted) setState(() => _secondsLeft--);
      }
    });
  }

  Future<void> _verifyOtp() async {
    final otp = _otpControllers.map((c) => c.text).join();
    if (otp.length < 6) return;

    final ok = await ref
        .read(authNotifierProvider.notifier)
        .verifyEmailOtp(_email, otp);
    if (ok && mounted) {
      context.go('/home');
    } else if (mounted) {
      // Shake OTP boxes on wrong code
      _clearOtp();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Wrong code — check your email and try again'),
        ),
      );
    }
  }

  void _clearOtp() {
    for (final c in _otpControllers) {
      c.clear();
    }
    _otpFocusNodes[0].requestFocus();
  }

  void _onOtpChanged(int index, String value) {
    if (value.isNotEmpty && index < 5) {
      _otpFocusNodes[index + 1].requestFocus();
    }
    if (value.isEmpty && index > 0) {
      _otpFocusNodes[index - 1].requestFocus();
    }
    // Auto-submit when all 6 filled
    final full = _otpControllers.every((c) => c.text.isNotEmpty);
    if (full) _verifyOtp();
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(authNotifierProvider).isLoading;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // White clock and battery on the black header.
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Header(
                onBack: _otpSent
                    ? () => setState(() {
                        _otpSent = false;
                        _resendTimer?.cancel();
                      })
                    : () => context.canPop()
                          ? context.pop()
                          : context.go('/onboarding'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                child: AnimatedSwitcher(
                  duration: AppDurations.normal,
                  child: _otpSent ? _otpView(isLoading) : _emailView(isLoading),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emailView(bool isLoading) {
    return Column(
      key: const ValueKey('email'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('What’s your email?', style: AppTextStyles.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'We’ll send you a code. No password to remember.',
          style: AppTextStyles.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.xxxl),

        // Email field
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          style: AppTextStyles.bodyLarge,
          decoration: InputDecoration(
            hintText: 'you@example.com',
            hintStyle: AppTextStyles.bodyMedium,
            prefixIcon: Icon(
              Icons.mail_outline,
              size: 20,
              color: AppColors.textSecondary,
            ),
          ),
          onSubmitted: (_) => _sendOtp(),
        ),

        const SizedBox(height: AppSpacing.xl),

        // CTA
        _FullWidthButton(
          label: 'Send me a code',
          onTap: isLoading ? null : _sendOtp,
          isLoading: isLoading,
        ),
        const SizedBox(height: AppSpacing.xl),
        Center(
          child: Text(
            'New here? The same code creates your account.',
            style: AppTextStyles.bodySmall,
          ),
        ),
      ],
    );
  }

  Widget _otpView(bool isLoading) {
    return Column(
      key: const ValueKey('otp'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Check your email', style: AppTextStyles.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        RichText(
          text: TextSpan(
            style: AppTextStyles.bodyMedium,
            children: [
              const TextSpan(text: 'We sent a 6-digit code to '),
              TextSpan(
                text: _email,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xxxl),

        // 6 OTP boxes
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(
            6,
            (i) => _OtpBox(
              controller: _otpControllers[i],
              focusNode: _otpFocusNodes[i],
              onChanged: (v) => _onOtpChanged(i, v),
            ),
          ),
        ),

        const SizedBox(height: AppSpacing.xl),

        // Resend countdown
        Center(
          child: _canResend
              ? TextButton(
                  onPressed: _sendOtp,
                  child: Text(
                    'Send a new code',
                    style: AppTextStyles.bodySemibold.copyWith(
                      decoration: TextDecoration.underline,
                    ),
                  ),
                )
              : Text(
                  'New code in 0:${_secondsLeft.toString().padLeft(2, '0')}',
                  style: AppTextStyles.bodySmall,
                ),
        ),

        const SizedBox(height: AppSpacing.xl),

        _FullWidthButton(
          label: 'Verify',
          onTap: isLoading ? null : _verifyOtp,
          isLoading: isLoading,
        ),
      ],
    );
  }
}

class _OtpBox extends StatelessWidget {
  const _OtpBox({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 46,
      height: 56,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 1,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: AppTextStyles.titleSmall.copyWith(
          color: AppColors.textPrimary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        decoration: InputDecoration(
          counterText: '',
          filled: true,
          fillColor: AppColors.card,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMedium),
            borderSide: BorderSide(color: AppColors.cardBorder, width: 1.3),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMedium),
            borderSide: BorderSide(color: AppColors.textPrimary, width: 2),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMedium),
            borderSide: BorderSide(color: AppColors.cardBorder, width: 1.3),
          ),
          contentPadding: EdgeInsets.zero,
        ),
        onChanged: onChanged,
      ),
    );
  }
}

/// The one yellow button on this screen.
class _FullWidthButton extends StatelessWidget {
  const _FullWidthButton({
    required this.label,
    required this.onTap,
    this.isLoading = false,
  });
  final String label;
  final VoidCallback? onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) => PillButton(
    label: label,
    trailingIcon: Icons.arrow_forward,
    onPressed: onTap,
    loading: isLoading,
    color: AppColors.sun,
    foreground: AppColors.ink,
  );
}

/// Black header with a curved edge, and Potli sitting in the curve.
class _Header extends StatelessWidget {
  const _Header({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: top + 232,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: _CurveClipper(),
              child: const ColoredBox(color: AppColors.ink),
            ),
          ),
          Positioned(
            left: 8,
            top: top + 8,
            child: IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back, color: Colors.white),
            ),
          ),
          Positioned(
            left: 20,
            top: top + 74,
            child: const TwoLineTitle(
              'Welcome',
              'to Splitsa',
              color: Colors.white,
            ),
          ),
          const Positioned(right: 20, bottom: 0, child: PotliFace(size: 108)),
        ],
      ),
    );
  }
}

class _CurveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final w = size.width / 340;
    final h = size.height / 230;
    return Path()
      ..lineTo(340 * w, 0)
      ..lineTo(340 * w, 112 * h)
      ..cubicTo(262 * w, 112 * h, 264 * w, 216 * h, 168 * w, 216 * h)
      ..lineTo(0, 216 * h)
      ..close();
  }

  @override
  bool shouldReclip(_CurveClipper old) => false;
}
