import 'package:swipenext/core/providers.dart';
import 'package:swipenext/data/auth_repository.dart';
import 'package:swipenext/data/local_db.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/data/models/models.dart';
import 'package:swipenext/features/discover/widgets/media_details_sheet.dart';
import 'package:swipenext/features/discover/widgets/swipe_deck.dart';
import 'package:swipenext/features/profile/profile_screen.dart';
import 'package:swipenext/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Boots the real app offline (mock catalogue, demo sign-in, in-memory
/// database) on a phone-sized screen and walks the main flow end to end.
void main() {
  sqfliteFfiInit();

  testWidgets('sign in, onboard, then all four gestures and undo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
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

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SwipeNextApp)),
    );
    List<LibraryEntry> library() => container.read(libraryProvider);
    String topTitle() => container.read(deckProvider).cards.first.item.title;
    SwipeAction? actionFor(String title) {
      for (final entry in library()) {
        if (entry.item.title == title) return entry.record.action;
      }
      return null;
    }

    // ── Sign in: no Firebase, so the demo account is used ──
    await tester.tap(find.text('Continue with Google'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Running in local demo mode'), findsOneWidget);

    // ── Onboarding: three steps ──
    expect(find.text('Which languages do you watch in?'), findsOneWidget);
    expect(find.text('More languages...'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pump();
    await tester.tap(find.text('Korean'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Thriller'));
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Movies'));
    await tester.pump();
    await tester.tap(find.text('Web Series'));
    await tester.pump();
    await tester.tap(find.text('Start Swiping'));
    await tester.pumpAndSettle();

    // ── A new user gets the tutorial first; skipping it leads to Discover ──
    expect(find.text('Swipe to sort'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    // ── Lands on the centre Discover tab with a ranked deck ──
    expect(find.byType(SwipeDeck), findsOneWidget);
    final deck = container.read(deckProvider);
    expect(deck.cards.length, greaterThan(5));
    expect(
      deck.cards.every((c) => ['English', 'Korean'].contains(c.item.language)),
      isTrue,
    );
    // Onboarding picked Thriller, so a thriller leads the deck.
    expect(deck.cards.first.item.genres, contains('Thriller'));
    expect(find.textContaining('★'), findsWidgets);

    // ── Swipe right: watched, then rate from the pill ──
    final first = topTitle();
    final second = container.read(deckProvider).cards[1].item.title;
    await tester.drag(find.byType(SwipeDeck), const Offset(260, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(actionFor(first), SwipeAction.watched);
    expect(topTitle(), second, reason: 'the card underneath stays next');
    await tester.tap(find.text('👍 Loved'));
    await tester.pump();
    expect(library().first.record.quickRating, QuickRating.loved);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('👍 Loved'), findsNothing);

    // ── Swipe left: not interested ──
    final hidden = topTitle();
    await tester.drag(find.byType(SwipeDeck), const Offset(-260, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(actionFor(hidden), SwipeAction.notInterested);

    // ── Swipe up: snoozed for 21 days ──
    final snoozed = topTitle();
    await tester.drag(find.byType(SwipeDeck), const Offset(0, -300));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(actionFor(snoozed), SwipeAction.snoozed);
    final snoozeRecord = library().first.record;
    expect(
      snoozeRecord.snoozedUntil!.difference(snoozeRecord.timestamp),
      const Duration(days: 21),
    );

    // ── Double tap: saved to the watchlist ──
    final saved = topTitle();
    final centre = tester.getCenter(find.byType(SwipeDeck));
    await tester.tapAt(centre);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(centre);
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(actionFor(saved), SwipeAction.saved);
    expect(find.text('🔖 Saved to Watchlist'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    // ── Undo brings the saved card back on top ──
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(actionFor(saved), isNull);
    expect(topTitle(), saved);

    // ── Buttons drive the same actions ──
    await tester.tap(find.byTooltip('Save to watchlist'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(actionFor(saved), SwipeAction.saved);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    // ── Info button opens the details sheet ──
    await tester.tap(find.byTooltip('More info'));
    await tester.pumpAndSettle();
    expect(find.text('Where to watch'), findsOneWidget);
    final sheet = find.descendant(
      of: find.byType(MediaDetailsSheet),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(find.text('Synopsis'), 120,
        scrollable: sheet.first);
    await tester.scrollUntilVisible(find.text('Cast'), 120,
        scrollable: sheet.first);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // ── Saved tab: watchlist, watched with rating, Pick for Tonight ──
    await tester.tap(find.text('Saved').last);
    await tester.pumpAndSettle();
    expect(find.text(saved), findsWidgets);
    await tester.tap(find.text('Pick for Tonight'));
    await tester.pumpAndSettle();
    expect(find.text('See details'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Watched ('));
    await tester.pumpAndSettle();
    expect(find.text(first), findsWidgets);
    await tester.tap(find.byTooltip('Meh'));
    await tester.pump();
    expect(
      library().firstWhere((e) => e.item.title == first).record.quickRating,
      QuickRating.meh,
    );

    // ── Profile tab: stats, export ──
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    final profileList = find
        .descendant(
          of: find.byType(ProfileScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    expect(find.text('Demo Viewer'), findsOneWidget);
    expect(find.text('Sign Out'), findsOneWidget);
    expect(find.textContaining('Lifetime Pro'), findsNothing);
    expect(find.textContaining('Unlock for'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Export watchlist & history'),
      200,
      scrollable: profileList,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export watchlist & history'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"watchlist"'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // ── Everything above was written to the database too ──
    final stored = await tester.runAsync(db.loadAll);
    expect(stored!.length, library().length);
    expect(stored.map((e) => e.record.action).toSet(), {
      SwipeAction.watched,
      SwipeAction.notInterested,
      SwipeAction.snoozed,
      SwipeAction.saved,
    });

    // ── Sign out returns to the sign-in screen ──
    await tester.scrollUntilVisible(
      find.text('Sign Out'),
      -200,
      scrollable: profileList,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);

    // Let the last toast finish so no timer outlives the test.
    await tester.pump(const Duration(seconds: 4));
    await tester.runAsync(db.close);
  });
}
