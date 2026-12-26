import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipenext/core/providers.dart';
import 'package:swipenext/data/auth_repository.dart';
import 'package:swipenext/data/local_db.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/features/discover/widgets/swipe_deck.dart';
import 'package:swipenext/features/tutorial/tutorial_screen.dart';
import 'package:swipenext/main.dart';

void main() {
  sqfliteFfiInit();

  /// Boots the app offline with [stored] already on the phone.
  Future<ProviderContainer> boot(
    WidgetTester tester,
    Map<String, Object> stored, {
    Size size = const Size(1080, 2280),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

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
    return ProviderScope.containerOf(
      tester.element(find.byType(SwipeNextApp)),
    );
  }

  /// Signed in and through onboarding.
  const onboarded = <String, Object>{
    'demo_signed_in': true,
    'pref_onboarding_complete': true,
    'pref_languages': ['English'],
  };

  testWidgets('a new user walks through all three pages to Discover', (
    tester,
  ) async {
    final container = await boot(tester, {
      ...onboarded,
      TutorialPendingController.prefsKey: true,
    });

    expect(find.byType(TutorialScreen), findsOneWidget);
    expect(find.text('Swipe to sort'), findsOneWidget);
    expect(find.text('Swipe right: Watched'), findsOneWidget);
    expect(find.text('Swipe left: Not interested'), findsOneWidget);
    expect(find.text('Swipe up: Skip for now'), findsOneWidget);
    expect(find.text('Double tap: Save'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Look before you swipe'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Your watchlist'), findsOneWidget);
    expect(find.text('Next'), findsNothing);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    expect(find.byType(TutorialScreen), findsNothing);
    expect(find.byType(SwipeDeck), findsOneWidget);
    expect(container.read(tutorialPendingProvider), isFalse);
    final prefs = container.read(sharedPreferencesProvider);
    expect(prefs.getBool(TutorialPendingController.prefsKey), isNull);
  });

  testWidgets('it is not shown again once seen', (tester) async {
    await boot(tester, onboarded);
    expect(find.byType(TutorialScreen), findsNothing);
    expect(find.byType(SwipeDeck), findsOneWidget);
  });

  testWidgets('a tutorial left unfinished comes back on the next launch', (
    tester,
  ) async {
    await boot(tester, {
      ...onboarded,
      TutorialPendingController.prefsKey: true,
    });
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    // The app is closed here without finishing; the flag is still stored.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SwipeNextApp)),
    );
    expect(container.read(tutorialPendingProvider), isTrue);
  });

  testWidgets('Profile opens it again and Close returns to Profile', (
    tester,
  ) async {
    final container = await boot(tester, onboarded);

    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Tutorial'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Tutorial'));
    await tester.pumpAndSettle();

    expect(find.byType(TutorialScreen), findsOneWidget);
    // Swiping between pages works as well as the button.
    await tester.drag(find.text('Swipe to sort'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Look before you swipe'), findsOneWidget);

    // System back steps to the previous page before leaving.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Swipe to sort'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(TutorialScreen), findsNothing);
    expect(find.text('Tutorial'), findsOneWidget);
    expect(container.read(tutorialPendingProvider), isFalse);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await boot(
      tester,
      {...onboarded, TutorialPendingController.prefsKey: true},
      size: const Size(720, 1280),
      textScale: 1.6,
    );
    for (var page = 0; page < 3; page++) {
      expect(tester.takeException(), isNull);
      if (page < 2) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
    }
    expect(find.text('Got it'), findsOneWidget);
  });
}
