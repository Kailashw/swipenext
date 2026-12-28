import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/auth_repository.dart';
import '../data/books/book_recommendation_engine.dart';
import '../data/books/books_repository.dart';
import '../data/local_db.dart';
import '../data/media_repository.dart';
import '../data/models/models.dart';
import '../data/preferences_store.dart';
import '../data/recommendation_engine.dart';
import '../data/remote_config_service.dart';
import '../data/shared_list.dart';
import '../data/tonight_widget.dart';
import '../data/tmdb_media_repository.dart';
import '../data/where_to_watch.dart';
import 'region_languages.dart';

/// How old a stored copy of a title may get before it is re-read from the
/// catalogue. TMDB's limit is six months; this leaves a month of margin.
const Duration kSnapshotMaxAge = Duration(days: 150);

/// Most catalogue requests one refresh pass may make.
const int kSnapshotRefreshBatch = 20;

/// How long "Skip for now" hides a title.
const Duration kSnoozeDuration = Duration(days: 21);

// ── Infrastructure, provided from main() once it is ready ──────────────────

final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('sharedPreferencesProvider was not overridden'),
);

final localDbProvider = Provider<LocalDb>(
  (ref) => throw StateError('localDbProvider was not overridden'),
);

/// Rows read from the database before the first frame.
final initialLibraryProvider = Provider<List<LibraryEntry>>((ref) => const []);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => throw StateError('authRepositoryProvider was not overridden'),
);

final mediaRepositoryProvider = Provider<MediaRepository>(
  (ref) => createMediaRepository(),
);

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Where the Books deck reads from. Only ever used while the deck is on.
final booksRepositoryProvider = Provider<MediaRepository>(
  (ref) => createBooksRepository(
    cache: ref.watch(localDbProvider),
    now: ref.watch(clockProvider),
  ),
);

/// The catalogue [item] belongs to: books and films never share one.
MediaRepository repositoryFor(WidgetRef ref, MediaItem item) => ref.read(
  item.type.isBook ? booksRepositoryProvider : mediaRepositoryProvider,
);

/// Looks up where a title can be watched in the device's country.
final whereToWatchLoaderProvider = Provider<WhereToWatchLoader>(
  (ref) => WhereToWatchLoader(
    repository: ref.watch(mediaRepositoryProvider),
    db: ref.watch(localDbProvider),
    now: ref.watch(clockProvider),
    country: deviceCountryCode(),
  ),
);

// ── Remote config ──────────────────────────────────────────────────────────

final remoteConfigServiceProvider = Provider<RemoteConfigService>(
  (ref) => RemoteConfigService(prefs: ref.watch(sharedPreferencesProvider)),
);

final remoteConfigProvider =
    NotifierProvider<RemoteConfigController, RemoteConfig>(
  RemoteConfigController.new,
);

/// Starts from the last config stored on the device, so the app never waits
/// on the network, then swaps in the fetched one when [refresh] completes.
class RemoteConfigController extends Notifier<RemoteConfig> {
  @override
  RemoteConfig build() => ref.watch(remoteConfigServiceProvider).cached;

  Future<void> refresh() async {
    final fetched = await ref.read(remoteConfigServiceProvider).refresh();
    if (ref.mounted && fetched != state) state = fetched;
  }
}

const recommendationEngine = RecommendationEngine();
const bookRecommendationEngine = BookRecommendationEngine();

// ── Decks ──────────────────────────────────────────────────────────────────

/// What Discover and Saved are showing.
enum DeckKind { films, books }

/// Whether the Books deck is offered at all. While this is false the app
/// behaves exactly as it did before books existed.
final booksEnabledProvider = Provider<bool>(
  (ref) => ref.watch(remoteConfigProvider.select((c) => c.booksEnabled)),
);

/// The deck the user picked with the Films | Books toggle, remembered across
/// launches. Read [currentDeckProvider] instead, which also honours the
/// switch.
final selectedDeckProvider = NotifierProvider<SelectedDeckController, DeckKind>(
  SelectedDeckController.new,
);

class SelectedDeckController extends Notifier<DeckKind> {
  static const prefsKey = 'selected_deck';

  @override
  DeckKind build() {
    final stored = ref.watch(sharedPreferencesProvider).getString(prefsKey);
    return stored == DeckKind.books.name ? DeckKind.books : DeckKind.films;
  }

  Future<void> select(DeckKind deck) {
    state = deck;
    return ref.read(sharedPreferencesProvider).setString(prefsKey, deck.name);
  }
}

/// The deck in use: always films while the Books deck is switched off, even
/// if books was picked before it was turned off.
final currentDeckProvider = Provider<DeckKind>(
  (ref) => ref.watch(booksEnabledProvider)
      ? ref.watch(selectedDeckProvider)
      : DeckKind.films,
);

/// The filters of [deck]. Each deck keeps its own.
NotifierProvider<DiscoverFiltersController, DiscoverFilters> filtersProviderFor(
  DeckKind deck,
) => deck == DeckKind.books ? bookFiltersProvider : discoverFiltersProvider;

// ── Auth ───────────────────────────────────────────────────────────────────

final authControllerProvider = NotifierProvider<AuthController, AppUser?>(
  AuthController.new,
);

class AuthController extends Notifier<AppUser?> {
  /// Whose swipes, watchlist and preferences are on this phone: the id of the
  /// account that was signed in when they were made.
  static const dataOwnerKey = 'data_owner_id';

  @override
  AppUser? build() {
    final user = ref.watch(authRepositoryProvider).currentUser;
    final prefs = ref.watch(sharedPreferencesProvider);
    // Someone already signed in when this build was installed owns what is
    // on the phone.
    if (user != null && prefs.getString(dataOwnerKey) == null) {
      unawaited(prefs.setString(dataOwnerKey, user.id));
    }
    return user;
  }

  Future<AuthResult> signInWithGoogle() async {
    final result = await ref.read(authRepositoryProvider).signInWithGoogle();
    final user = result.user;
    if (user != null) {
      await _claimLocalData(user);
      state = user;
    }
    return result;
  }

  /// Signing out keeps the data on the phone, so the same person finds it
  /// again when they sign back in. A different account must not inherit it:
  /// what the previous person left is erased before the new one gets in.
  Future<void> _claimLocalData(AppUser user) async {
    final prefs = ref.read(sharedPreferencesProvider);
    final owner = prefs.getString(dataOwnerKey);
    if (owner != null && owner != user.id) {
      await ref.read(libraryProvider.notifier).clearAll();
      await ref.read(preferencesProvider.notifier).reset();
    }
    await prefs.setString(dataOwnerKey, user.id);
  }

  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).signOut();
    state = null;
  }

  /// Deletes the account, then everything the app stored on this device.
  /// Local data is only erased once the account itself is gone, so a failed
  /// or cancelled deletion loses nothing.
  Future<DeleteAccountResult> deleteAccount() async {
    final result = await ref.read(authRepositoryProvider).deleteAccount();
    if (result != DeleteAccountResult.deleted) return result;

    await ref.read(libraryProvider.notifier).clearAll();
    await ref.read(preferencesProvider.notifier).reset();
    await ref.read(sharedPreferencesProvider).remove(dataOwnerKey);
    await ref.read(tutorialPendingProvider.notifier).done();
    await ref.read(deckGuidesSeenProvider.notifier).reset();
    state = null;
    return result;
  }
}

// ── Tutorial ───────────────────────────────────────────────────────────────

/// True while a tour that was started automatically is unfinished. Nothing
/// sets it any more: new users get the guide over Discover instead, and the
/// tour is opened from Profile. It is still read so that a tour left
/// unfinished by an older version is shown once.
final tutorialPendingProvider =
    NotifierProvider<TutorialPendingController, bool>(
  TutorialPendingController.new,
);

class TutorialPendingController extends Notifier<bool> {
  static const prefsKey = 'tutorial_pending';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(prefsKey) ?? false;

  /// Call when onboarding finishes.
  Future<void> request() {
    state = true;
    return ref.read(sharedPreferencesProvider).setBool(prefsKey, true);
  }

  /// Call when the tutorial is finished or skipped.
  Future<void> done() {
    state = false;
    return ref.read(sharedPreferencesProvider).remove(prefsKey);
  }
}

// ── First-use guide ────────────────────────────────────────────────────────

/// The decks whose first-use guide has been closed.
///
/// Someone who went through the old questionnaire already knows the film
/// deck, so Films counts as seen for them. Books is new to everyone.
final deckGuidesSeenProvider =
    NotifierProvider<DeckGuidesSeenController, Set<DeckKind>>(
      DeckGuidesSeenController.new,
    );

class DeckGuidesSeenController extends Notifier<Set<DeckKind>> {
  static String prefsKey(DeckKind deck) => 'deck_guide_seen_${deck.name}';

  @override
  Set<DeckKind> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final knewFilms = ref.watch(
      preferencesProvider.select((p) => p.onboardingComplete),
    );
    return {
      for (final deck in DeckKind.values)
        if ((prefs.getBool(prefsKey(deck)) ?? false) ||
            (deck == DeckKind.films && knewFilms))
          deck,
    };
  }

  Future<void> markSeen(DeckKind deck) {
    state = {...state, deck};
    return ref.read(sharedPreferencesProvider).setBool(prefsKey(deck), true);
  }

  /// Shows every guide again, for a new owner of the phone's data.
  Future<void> reset() async {
    final prefs = ref.read(sharedPreferencesProvider);
    for (final deck in DeckKind.values) {
      await prefs.remove(prefsKey(deck));
    }
    ref.invalidateSelf();
  }
}

// ── Preferences ────────────────────────────────────────────────────────────

final preferencesStoreProvider = Provider<PreferencesStore>(
  (ref) => PreferencesStore(ref.watch(sharedPreferencesProvider)),
);

final preferencesProvider =
    NotifierProvider<PreferencesController, UserPreferences>(
      PreferencesController.new,
    );

class PreferencesController extends Notifier<UserPreferences> {
  @override
  UserPreferences build() => ref.watch(preferencesStoreProvider).load();

  Future<void> save(UserPreferences next) {
    state = next;
    return ref.read(preferencesStoreProvider).save(next);
  }

  Future<void> reset() => save(const UserPreferences());
}

// ── Library: swipe history, watchlist, snoozes ─────────────────────────────

final libraryProvider = NotifierProvider<LibraryController, List<LibraryEntry>>(
  LibraryController.new,
);

class LibraryController extends Notifier<List<LibraryEntry>> {
  @override
  List<LibraryEntry> build() => ref.watch(initialLibraryProvider);

  LocalDb get _db => ref.read(localDbProvider);

  LibraryEntry? entryFor(String mediaId) {
    for (final entry in state) {
      if (entry.record.mediaId == mediaId) return entry;
    }
    return null;
  }

  int get savedCount =>
      state.where((e) => e.record.action == SwipeAction.saved).length;

  /// Stores [action] for [item] and returns the entry it replaced, if any, so
  /// the caller can offer an undo.
  Future<LibraryEntry?> record(MediaItem item, SwipeAction action) async {
    final now = ref.read(clockProvider)();
    final previous = entryFor(item.id);
    final entry = LibraryEntry(
      item: item,
      // Re-filing a title from the Saved tab reuses the stored copy, which is
      // no newer than it was; a card from the deck is fresh.
      itemFetchedAt:
          identical(previous?.item, item) ? previous?.snapshotTime : now,
      record: SwipeRecord(
        mediaId: item.id,
        action: action,
        timestamp: now,
        snoozedUntil: action == SwipeAction.snoozed
            ? now.add(kSnoozeDuration)
            : null,
      ),
    );
    await _put(entry);
    return previous;
  }

  Future<void> setRating(String mediaId, QuickRating? rating) async {
    final entry = entryFor(mediaId);
    if (entry == null) return;
    await _put(
      LibraryEntry(
        item: entry.item,
        record: entry.record.withRating(rating),
        itemFetchedAt: entry.itemFetchedAt,
      ),
    );
  }

  /// Puts things back as they were before a swipe: [previous] is restored, or
  /// the record is removed when there was none.
  Future<void> restore(String mediaId, LibraryEntry? previous) async {
    if (previous == null) {
      await remove(mediaId);
    } else {
      await _put(previous);
    }
  }

  Future<void> remove(String mediaId) async {
    state = [
      for (final entry in state)
        if (entry.record.mediaId != mediaId) entry,
    ];
    await _db.delete(mediaId);
  }

  /// Returns how many snoozed titles were released.
  Future<int> clearSnoozes() async {
    final before = state.length;
    state = [
      for (final entry in state)
        if (entry.record.action != SwipeAction.snoozed) entry,
    ];
    await _db.clearSnoozes();
    return before - state.length;
  }

  Future<void> clearAll() async {
    state = const [];
    await _db.clearAll();
  }

  /// Re-reads stored titles whose copy is older than [kSnapshotMaxAge] from
  /// the catalogue, oldest first, and returns how many were updated.
  ///
  /// TMDB's terms do not allow keeping its data for more than six months, so
  /// the copies behind the watchlist and history are renewed before then. At
  /// most [kSnapshotRefreshBatch] requests are made per call; the rest wait
  /// for the next launch. If the catalogue cannot be reached this stops and
  /// tries again next time.
  Future<int> refreshStale() async {
    final now = ref.read(clockProvider)();
    final repository = ref.read(mediaRepositoryProvider);
    final stale = [
      for (final entry in state)
        if (now.difference(entry.snapshotTime) > kSnapshotMaxAge) entry,
    ]..sort((a, b) => a.snapshotTime.compareTo(b.snapshotTime));

    var requests = 0;
    var updated = 0;
    for (final candidate in stale) {
      if (requests >= kSnapshotRefreshBatch) break;

      MediaItem? fresh;
      try {
        fresh = await repository.refreshed(candidate.item);
        // Null: the title is not from this catalogue, and no request was made.
        if (fresh == null) continue;
      } on MediaGoneException {
        // The catalogue dropped the title. Keep what identifies the entry to
        // the user and let go of the rest.
        fresh = MediaItem(
          id: candidate.item.id,
          title: candidate.item.title,
          year: candidate.item.year,
          language: candidate.item.language,
          type: candidate.item.type,
          genres: const [],
          rating: 0,
          runtimeOrEpisodes: '',
          overview: '',
          posterUrl: '',
          traktId: candidate.item.traktId,
          imdbId: candidate.item.imdbId,
          tmdbId: candidate.item.tmdbId,
          tvdbId: candidate.item.tvdbId,
        );
      } on Exception {
        break;
      }
      requests++;
      if (!ref.mounted) return updated;

      // The user may have re-filed or removed the title while it loaded.
      final current = entryFor(candidate.record.mediaId);
      if (current == null) continue;
      await _put(
        LibraryEntry(item: fresh, record: current.record, itemFetchedAt: now),
        keepPosition: true,
      );
      updated++;
    }
    return updated;
  }

  /// Stores [entry]. It moves to the front of the list, as the newest
  /// activity, unless [keepPosition] is set.
  Future<void> _put(LibraryEntry entry, {bool keepPosition = false}) async {
    final id = entry.record.mediaId;
    // State first, so the UI never waits on disk.
    state = keepPosition
        ? [for (final e in state) e.record.mediaId == id ? entry : e]
        : [
            entry,
            for (final e in state)
              if (e.record.mediaId != id) e,
          ];
    await _db.upsert(entry);
  }
}

/// Everything the user may see: the whole library, minus books while the
/// Books deck is switched off.
final enabledLibraryProvider = Provider<List<LibraryEntry>>((ref) {
  final library = ref.watch(libraryProvider);
  if (ref.watch(booksEnabledProvider)) return library;
  return _withoutBooks(library);
});

/// The part of the library that belongs to the deck in use.
final deckLibraryProvider = Provider<List<LibraryEntry>>((ref) {
  final library = ref.watch(libraryProvider);
  if (ref.watch(currentDeckProvider) == DeckKind.books) {
    return [
      for (final entry in library)
        if (entry.item.type.isBook) entry,
    ];
  }
  return _withoutBooks(library);
});

/// [library] itself when it holds no book, so nothing rebuilds needlessly.
List<LibraryEntry> _withoutBooks(List<LibraryEntry> library) {
  if (!library.any((entry) => entry.item.type.isBook)) return library;
  return [
    for (final entry in library)
      if (!entry.item.type.isBook) entry,
  ];
}

// ── Discover: filters, catalogue, ranked deck ──────────────────────────────

final discoverFiltersProvider =
    NotifierProvider<DiscoverFiltersController, DiscoverFilters>(
      DiscoverFiltersController.new,
    );

class DiscoverFiltersController extends Notifier<DiscoverFilters> {
  @override
  DiscoverFilters build() {
    // The languages and types saved in Profile are the default filters; a
    // new user has none, so nothing is filtered until they pick something.
    // Genres only steer the ranking.
    final languages = ref.watch(preferencesProvider.select((p) => p.languages));
    final types = ref.watch(preferencesProvider.select((p) => p.types));
    return DiscoverFilters(languages: languages, types: types);
  }

  void setLanguages(List<String> languages) => state = state.copyWith(
    languages: languages,
    minRating: state.minRating,
    minYear: state.minYear,
  );

  void setTypes(List<MediaType> types) => state = state.copyWith(
    types: types,
    minRating: state.minRating,
    minYear: state.minYear,
  );

  void setGenres(List<String> genres) => state = state.copyWith(
    genres: genres,
    minRating: state.minRating,
    minYear: state.minYear,
  );

  void setMinRating(double? minRating) =>
      state = state.copyWith(minRating: minRating, minYear: state.minYear);

  void setMinYear(int? minYear) =>
      state = state.copyWith(minRating: state.minRating, minYear: minYear);

  void clear() => state = const DiscoverFilters();
}

/// Filters of the Books deck. They start empty: the languages and types
/// picked in onboarding are about films.
final bookFiltersProvider =
    NotifierProvider<DiscoverFiltersController, DiscoverFilters>(
      BookFiltersController.new,
    );

class BookFiltersController extends DiscoverFiltersController {
  @override
  DiscoverFilters build() => const DiscoverFilters();
}

final catalogProvider =
    AsyncNotifierProvider<CatalogController, List<MediaItem>>(
      CatalogController.new,
    );

/// Titles for the current filters, loaded a page at a time. The deck asks for
/// the next page when it is close to running out.
class CatalogController extends AsyncNotifier<List<MediaItem>> {
  /// Upper bound on pages per filter set, so a filter whose results are all
  /// already swiped cannot page through the whole catalogue.
  static const int maxPages = 50;

  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;
  int _generation = 0;

  bool get hasMore => _hasMore;

  @override
  Future<List<MediaItem>> build() {
    final deck = ref.watch(currentDeckProvider);
    final filters = ref.watch(filtersProviderFor(deck));
    final repository = ref.watch(
      deck == DeckKind.books
          ? booksRepositoryProvider
          : mediaRepositoryProvider,
    );
    _generation++;
    _page = 1;
    _hasMore = true;
    _loadingMore = false;
    return repository.discover(filters);
  }

  /// Appends the next page of results. Does nothing while a load is running,
  /// after the last page, or before the first page has arrived.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || state.isLoading || !_hasMore || _loadingMore) {
      return;
    }
    _loadingMore = true;
    final generation = _generation;
    final deck = ref.read(currentDeckProvider);
    final filters = ref.read(filtersProviderFor(deck));
    final repository = ref.read(
      deck == DeckKind.books
          ? booksRepositoryProvider
          : mediaRepositoryProvider,
    );
    try {
      final next = await repository.discover(filters, page: _page + 1);
      // Filters changed or the catalogue was reloaded while this was running.
      if (!ref.mounted || generation != _generation) return;
      _page++;
      if (next.isEmpty || _page >= maxPages) _hasMore = false;

      final seen = {for (final item in current) item.id};
      final fresh = [
        for (final item in next)
          if (seen.add(item.id)) item,
      ];
      if (fresh.isNotEmpty) state = AsyncData([...current, ...fresh]);
    } on Exception {
      // Keep what is already loaded; the next swipe tries again.
    } finally {
      if (generation == _generation) _loadingMore = false;
    }
  }
}

class DeckState {
  const DeckState({this.cards = const [], this.isLoading = false, this.error});

  final List<DeckCard> cards;
  final bool isLoading;
  final String? error;
}

final deckProvider = NotifierProvider<DeckController, DeckState>(
  DeckController.new,
);

class DeckController extends Notifier<DeckState> {
  /// Card that must stay on top across the next re-rank, so the card the user
  /// already sees behind the one being swiped does not change under them.
  String? _pinnedTopId;

  /// Fetch the next page when fewer unswiped cards than this are left.
  static const int _lowWaterMark = 6;

  String? _shownTopId;
  int _catalogLength = 0;

  @override
  DeckState build() {
    final books = ref.watch(currentDeckProvider) == DeckKind.books;
    final catalog = ref.watch(catalogProvider);
    final prefs = ref.watch(preferencesProvider);
    final library = ref.watch(libraryProvider);
    // The film ranking never sees a book; the book ranking reads only books.
    final history = books ? library : _withoutBooks(library);

    return catalog.when(
      loading: () {
        _catalogLength = 0;
        return const DeckState(isLoading: true);
      },
      error: (error, _) => DeckState(error: error.toString()),
      data: (items) {
        final now = ref.read(clockProvider)();
        final cards = books
            ? bookRecommendationEngine.rank(
                candidates: items,
                history: history,
                now: now,
              )
            : recommendationEngine.rank(
                candidates: items,
                history: history,
                prefs: prefs,
                now: now,
              );
        // When another page arrives, keep the card the user is looking at on
        // top instead of letting the re-rank swap it out.
        final grew = _catalogLength > 0 && items.length > _catalogLength;
        final keepOnTop = _pinnedTopId ?? (grew ? _shownTopId : null);
        final pinned = cards.indexWhere((c) => c.item.id == keepOnTop);
        if (pinned > 0) cards.insert(0, cards.removeAt(pinned));
        _catalogLength = items.length;
        _shownTopId = cards.isEmpty ? null : cards.first.item.id;

        if (cards.length < _lowWaterMark) {
          final catalogController = ref.read(catalogProvider.notifier);
          if (catalogController.hasMore) {
            Future.microtask(catalogController.loadMore);
          }
        }
        return DeckState(cards: cards);
      },
    );
  }

  /// Call just before recording a swipe on the top card.
  void pinNextCard() {
    final cards = state.cards;
    _pinnedTopId = cards.length > 1 ? cards[1].item.id : null;
  }

  /// Call just before undoing a swipe, so the restored card returns on top.
  void pinCard(String mediaId) => _pinnedTopId = mediaId;

  void reload() => ref.invalidate(catalogProvider);
}

/// A shared list the user opened from a link and has not yet dealt with. It
/// waits here until they are signed in and past onboarding, then the main
/// screen offers to import it.
final pendingSharedListProvider =
    NotifierProvider<PendingSharedListController, List<SharedTitleRef>?>(
      PendingSharedListController.new,
    );

class PendingSharedListController extends Notifier<List<SharedTitleRef>?> {
  @override
  List<SharedTitleRef>? build() => null;

  /// Accepts [uri] if it is a well-formed list link and ignores it otherwise.
  bool offer(Uri? uri) {
    final refs = SharedList.tryParse(uri);
    if (refs == null) return false;
    state = refs;
    return true;
  }

  /// Takes the waiting list, leaving nothing behind.
  List<SharedTitleRef>? take() {
    final refs = state;
    state = null;
    return refs;
  }
}

final tonightWidgetProvider = Provider<TonightWidget>((ref) => TonightWidget());

/// Keeps the home screen widget in step with the watchlist and with sign-in.
/// Read it once at start-up; it then follows every change by itself.
final tonightWidgetSyncProvider = Provider<void>((ref) {
  final widget = ref.watch(tonightWidgetProvider);
  final signedIn = ref.watch(authControllerProvider) != null;
  // "Pick for Tonight" is about something to watch, so books stay out.
  final watchlist = [
    for (final entry in ref.watch(libraryProvider))
      if (entry.record.action == SwipeAction.saved && !entry.item.type.isBook)
        entry.item,
  ];
  unawaited(widget.update(watchlist, signedIn: signedIn));
});
