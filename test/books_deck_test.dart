import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipenext/core/mock_book_data.dart';
import 'package:swipenext/core/providers.dart';
import 'package:swipenext/data/books/books_repository.dart';
import 'package:swipenext/data/local_db.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/data/models/models.dart';
import 'package:swipenext/features/shell/deck_toggle.dart';

/// The Books deck behind its switch: off means the app is as it was, on
/// means two decks that never mix.
void main() {
  sqfliteFfiInit();

  Future<List<Override>> overrides({
    required bool books,
    Map<String, Object> stored = const {},
  }) async {
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    final db = LocalDb(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    await db.open();
    addTearDown(db.close);
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      localDbProvider.overrideWithValue(db),
      mediaRepositoryProvider.overrideWithValue(const MockMediaRepository()),
      booksRepositoryProvider.overrideWithValue(const MockBooksRepository()),
      booksEnabledProvider.overrideWithValue(books),
    ];
  }

  Future<List<String>> deckIds(ProviderContainer container) async {
    await container.read(catalogProvider.future);
    return [
      for (final card in container.read(deckProvider).cards) card.item.id,
    ];
  }

  test(
    'switched off, there are only films, whatever was picked before',
    () async {
      final container = ProviderContainer(
        overrides: await overrides(
          books: false,
          stored: {SelectedDeckController.prefsKey: 'books'},
        ),
      );
      addTearDown(container.dispose);

      expect(container.read(currentDeckProvider), DeckKind.films);
      final ids = await deckIds(container);
      expect(ids, isNotEmpty);
      expect(ids.where((id) => id.startsWith('mock_book_')), isEmpty);

      // A book saved while the deck was on is kept but not shown anywhere.
      await container
          .read(libraryProvider.notifier)
          .record(MockBookData.items.first, SwipeAction.saved);
      expect(container.read(libraryProvider), hasLength(1));
      expect(container.read(enabledLibraryProvider), isEmpty);
      expect(container.read(deckLibraryProvider), isEmpty);
      expect(await deckIds(container), ids);
    },
  );

  test(
    'switched on, each deck has its own cards, filters and library',
    () async {
      final container = ProviderContainer(
        overrides: await overrides(books: true),
      );
      addTearDown(container.dispose);

      // Films first, as before.
      expect(container.read(currentDeckProvider), DeckKind.films);
      final films = await deckIds(container);
      expect(films.where((id) => id.startsWith('mock_book_')), isEmpty);

      await container
          .read(selectedDeckProvider.notifier)
          .select(DeckKind.books);
      final books = await deckIds(container);
      expect(books, hasLength(MockBookData.items.length));
      expect(books.every((id) => id.startsWith('mock_book_')), isTrue);
      expect(
        container
            .read(deckProvider)
            .cards
            .every((card) => card.reason.startsWith('Book')),
        isTrue,
      );

      // A book filter leaves the film filters alone.
      container.read(bookFiltersProvider.notifier).setGenres(['Poetry']);
      expect((await deckIds(container)), hasLength(2));
      expect(container.read(discoverFiltersProvider).genres, isEmpty);
      container.read(bookFiltersProvider.notifier).clear();
      await deckIds(container);

      // Saving a book: it leaves the book deck and shows in the book library.
      final saved = container.read(deckProvider).cards.first.item;
      await container
          .read(libraryProvider.notifier)
          .record(saved, SwipeAction.saved);
      expect(await deckIds(container), isNot(contains(saved.id)));
      expect(container.read(deckLibraryProvider).single.item.id, saved.id);

      // Back on films nothing has moved, and the book is not in that library.
      await container
          .read(selectedDeckProvider.notifier)
          .select(DeckKind.films);
      expect(await deckIds(container), films);
      expect(container.read(deckLibraryProvider), isEmpty);
      expect(container.read(enabledLibraryProvider), hasLength(1));
    },
  );

  test('the picked deck is remembered', () async {
    final container = ProviderContainer(
      overrides: await overrides(books: true),
    );
    addTearDown(container.dispose);
    await container.read(selectedDeckProvider.notifier).select(DeckKind.books);

    final prefs = container.read(sharedPreferencesProvider);
    expect(prefs.getString(SelectedDeckController.prefsKey), 'books');
  });

  testWidgets('the toggle only exists while books are switched on', (
    tester,
  ) async {
    Future<ProviderContainer> pump(bool books) async {
      final list = await tester.runAsync(() => overrides(books: books));
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: list!,
          child: const MaterialApp(home: Scaffold(body: DeckToggle())),
        ),
      );
      return ProviderScope.containerOf(tester.element(find.byType(DeckToggle)));
    }

    await pump(false);
    expect(find.text('Films'), findsNothing);
    expect(find.text('Books'), findsNothing);
    expect(tester.getSize(find.byType(DeckToggle)), Size.zero);

    final container = await pump(true);
    expect(find.text('Films'), findsOneWidget);
    await tester.tap(find.text('Books'));
    await tester.pump();
    expect(container.read(currentDeckProvider), DeckKind.books);
  });
}
