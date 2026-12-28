import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_screen.dart';
import '../features/onboarding/edit_preferences_screen.dart';
import '../features/shell/main_shell.dart';
import '../features/tutorial/tutorial_screen.dart';
import 'providers.dart';

export 'toast.dart' show showAppToast;

abstract final class AppRoutes {
  static const auth = '/';
  static const home = '/home';
  static const preferences = '/preferences';
  static const tutorial = '/tutorial';

  static String editPreferences(PreferenceSection section) =>
      '$preferences/${section.name}';
}

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run the redirect whenever sign-in or the tutorial state changes.
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);
  ref.listen(authControllerProvider, (_, _) => refresh.value++);
  ref.listen(tutorialPendingProvider, (_, _) => refresh.value++);

  return GoRouter(
    initialLocation: AppRoutes.auth,
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = ref.read(authControllerProvider) != null;
      final location = state.matchedLocation;

      if (!signedIn) {
        return location == AppRoutes.auth ? null : AppRoutes.auth;
      }
      // There is no questionnaire: a signed-in user goes straight to
      // Discover, where a short guide is laid over the first card.
      // A tour that was started before that change and never finished is
      // still shown once.
      if (ref.read(tutorialPendingProvider)) {
        return location == AppRoutes.tutorial ? null : AppRoutes.tutorial;
      }
      if (location == AppRoutes.auth) {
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
