import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipenext/core/providers.dart';
import 'package:swipenext/data/auth_repository.dart';
import 'package:swipenext/data/local_db.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/features/discover/widgets/deck_guide.dart';
import 'package:swipenext/main.dart';

/// The guide over Discover in the running app: who sees it, and bringing it
/// back from Profile.
void main() {
  sqfliteFfiInit();

  /// Boots the app offline with [stored] already on the phone.
  Future<ProviderContainer> boot(
    WidgetTester tester,
    Map<String, Object> stored,
  ) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    final db = LocalDb(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    await tester.runAsync(db.open);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localDbProvider.overrideWithValue(db),
          authRepositoryProvider.overrideWithValue(MockAuthRepository(prefs)),
          mediaRepositoryProvider.overrideWithValue(
            const MockMediaRepository(),
          ),
        ],
        child: const SwipeNextApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(SwipeNextApp)));
  }

  /// Signed in, and went through the questionnaire in an older version.
  const onboarded = <String, Object>{
    'demo_signed_in': true,
    'pref_onboarding_complete': true,
    'pref_languages': ['English'],
    // Left behind by the tutorial screen that no longer exists.
    'tutorial_pending': true,
  };

  Future<void> askForGuide(WidgetTester tester) async {
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Show the guide again'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Show the guide again'));
    await tester.pumpAndSettle();
  }

  testWidgets('an existing user is not shown the guide, and an unfinished '
      'old tutorial does not get in the way', (tester) async {
    await boot(tester, onboarded);

    expect(find.byType(DeckGuide), findsNothing);
    expect(find.text('Discover'), findsWidgets);
  });

  testWidgets('Profile brings the guide back on Discover, once', (
    tester,
  ) async {
    final container = await boot(tester, onboarded);

    await askForGuide(tester);

    // Back on Discover, under the guide.
    expect(find.byType(DeckGuide), findsOneWidget);
    expect(find.text('How Films works'), findsOneWidget);
    expect(container.read(deckGuidesSeenProvider), isEmpty);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(DeckGuide), findsNothing);
    expect(container.read(deckGuidesSeenProvider), contains(DeckKind.films));

    // Closing it sticks: leaving Discover and coming back does not show it.
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discover').last);
    await tester.pumpAndSettle();
    expect(find.byType(DeckGuide), findsNothing);
  });

  testWidgets('a new user sees the guide and can ask for it again', (
    tester,
  ) async {
    await boot(tester, const {'demo_signed_in': true});

    expect(find.text('How Films works'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(DeckGuide), findsNothing);

    await askForGuide(tester);
    expect(find.text('How Films works'), findsOneWidget);
  });
}
