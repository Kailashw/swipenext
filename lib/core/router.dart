import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_screen.dart';
import '../features/onboarding/edit_preferences_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/shell/main_shell.dart';
import '../features/tutorial/tutorial_screen.dart';
import 'providers.dart';

export 'toast.dart' show showAppToast;

abstract final class AppRoutes {
  static const auth = '/';
  static const onboarding = '/onboarding';
  static const home = '/home';
  static const preferences = '/preferences';
  static const tutorial = '/tutorial';

  static String editPreferences(PreferenceSection section) =>
      '$preferences/${section.name}';
}

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run the redirect whenever sign-in or onboarding state changes.
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);
  ref.listen(authControllerProvider, (_, _) => refresh.value++);
  ref.listen(
    preferencesProvider.select((p) => p.onboardingComplete),
    (_, _) => refresh.value++,
  );
  ref.listen(tutorialPendingProvider, (_, _) => refresh.value++);

  return GoRouter(
    initialLocation: AppRoutes.auth,
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = ref.read(authControllerProvider) != null;
      final onboarded = ref.read(preferencesProvider).onboardingComplete;
      final location = state.matchedLocation;

      if (!signedIn) {
        return location == AppRoutes.auth ? null : AppRoutes.auth;
      }
      if (!onboarded) {
        return location == AppRoutes.onboarding ? null : AppRoutes.onboarding;
      }
      // A new user sees the tutorial once, between onboarding and Discover.
      if (ref.read(tutorialPendingProvider)) {
        return location == AppRoutes.tutorial ? null : AppRoutes.tutorial;
      }
      if (location == AppRoutes.auth || location == AppRoutes.onboarding) {
        return AppRoutes.home;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.auth,
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const MainShell(),
      ),
      GoRoute(
        path: AppRoutes.tutorial,
        builder: (context, state) => const TutorialScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.preferences}/:section',
        builder: (context, state) => EditPreferencesScreen(
          section: PreferenceSection.fromName(state.pathParameters['section']),
        ),
      ),
    ],
  );
});
