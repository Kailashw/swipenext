import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/brand_mark.dart';
import '../../core/links.dart';
import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/theme.dart';

/// Splash + sign-in. Signed-in users never see it: the router redirects them
/// to onboarding or straight to the Discover tab.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _busy = false;

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result =
          await ref.read(authControllerProvider.notifier).signInWithGoogle();
      if (result.failed) {
        showAppToast("Couldn't sign in. Check your connection and try again.");
      } else if (result.user == null) {
        showAppToast('Sign-in cancelled');
      } else if (result.usedDemoFallback) {
        showAppToast('Running in local demo mode');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.55),
            radius: 1.25,
            colors: [Color(0xFF3A1B24), Color(0xFF14101C), AppColors.background],
            stops: [0, 0.55, 1],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              children: [
                const Spacer(flex: 3),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) => Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: Offset(0, 24 * (1 - t)),
                      child: child,
                    ),
                  ),
                  child: const _Brand(),
                ),
                const Spacer(flex: 4),
                FilledButton.icon(
                  onPressed: _busy ? null : _signIn,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                    disabledBackgroundColor:
                        Colors.white.withValues(alpha: 0.7),
                    disabledForegroundColor: Colors.black54,
                  ),
                  icon: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.black54,
                          ),
                        )
                      : const _GoogleMark(),
                  label: Text(_busy ? 'Signing in…' : 'Continue with Google'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Your swipes stay on this device.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 13,
                  ),
                ),
                TextButton(
                  onPressed: () => openExternalLink(AppLinks.privacyPolicy),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white.withValues(alpha: 0.7),
                    textStyle: const TextStyle(fontSize: 13),
                  ),
                  child: const Text('Privacy policy'),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const BrandMark(),
        const SizedBox(height: 28),
        const Text(
          'CineSwipe',
          style: TextStyle(
            fontSize: 44,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
            height: 1,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Swipe through movies, series and documentaries.\n'
          'Keep what you love. Skip the rest.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            height: 1.45,
            color: Colors.white.withValues(alpha: 0.72),
          ),
        ),
      ],
    );
  }

}

/// A simple multicolour "G" badge, so no image asset is needed.
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(
          colors: [
            Color(0xFF4285F4),
            Color(0xFF34A853),
            Color(0xFFFBBC05),
            Color(0xFFEA4335),
            Color(0xFF4285F4),
          ],
        ),
      ),
      child: const Text(
        'G',
        style: TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w900,
          height: 1,
        ),
      ),
    );
  }
}
