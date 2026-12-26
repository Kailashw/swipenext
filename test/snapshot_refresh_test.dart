import 'dart:convert';
import 'dart:typed_data';

import 'package:cineswipe/core/providers.dart';
import 'package:cineswipe/data/local_db.dart';
import 'package:cineswipe/data/media_repository.dart';
import 'package:cineswipe/data/models/models.dart';
import 'package:cineswipe/data/tmdb_media_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _now = DateTime(2026, 12, 26);

MediaItem _item(String id, {String overview = 'old summary'}) => MediaItem(
      id: id,
      title: 'Title $id',
      year: 2010,
      language: 'English',
      type: MediaType.movie,
      genres: const ['Drama'],
      rating: 7,
      runtimeOrEpisodes: '',
      overview: overview,
      posterUrl: 'https://image.tmdb.org/t/p/w500/old.jpg',
      tmdbId: 1,
    );

LibraryEntry _entry(String id, {required int daysOld, DateTime? swiped}) =>
    LibraryEntry(
      item: _item(id),
      record: SwipeRecord(
        mediaId: id,
        action: SwipeAction.saved,
        quickRating: QuickRating.loved,
        timestamp: swiped ?? _now.subtract(Duration(days: daysOld)),
      ),
      itemFetchedAt: _now.subtract(Duration(days: daysOld)),
    );

/// Hands back a copy with a new summary, or fails the way it is told to.
class _FakeRepository implements MediaRepository {
  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) async =>
      null;

  final List<String> requested = [];
  final Set<String> gone = {};
  final Set<String> foreign = {};
  bool offline = false;

  @override
  String get sourceLabel => 'Fake';

  @override
  Future<List<MediaItem>> discover(
    DiscoverFilters filters, {
    int page = 1,
  }) async =>
      const [];

  @override
  Future<MediaItem> details(MediaItem item) async => item;

  @override
  Future<MediaItem?> refreshed(MediaItem item) async {
    if (foreign.contains(item.id)) return null;
    requested.add(item.id);
    if (offline) throw Exception('offline');
    if (gone.contains(item.id)) throw const MediaGoneException();
    return _item(item.id, overview: 'new summary');
  }
}

/// Answers every request with one fixed response.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.status = 200});

  final String body;
  final int status;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return ResponseBody.fromBytes(
      utf8.encode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  sqfliteFfiInit();

  Future<(ProviderContainer, LocalDb, _FakeRepository)> library(
    List<LibraryEntry> entries,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalDb(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    await db.open();
    addTearDown(db.close);
    for (final entry in entries) {
      await db.upsert(entry);
    }
    final repository = _FakeRepository();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(db),
        initialLibraryProvider.overrideWithValue(entries),
        mediaRepositoryProvider.overrideWithValue(repository),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(container.dispose);
    return (container, db, repository);
  }

  group('refreshStale', () {
    test('renews copies older than 150 days and leaves newer ones', () async {
      final (container, db, repository) = await library([
        _entry('fresh', daysOld: 149),
        _entry('stale', daysOld: 151),
      ]);

      final updated =
          await container.read(libraryProvider.notifier).refreshStale();

      expect(updated, 1);
      expect(repository.requested, ['stale']);
      final byId = {
        for (final e in container.read(libraryProvider)) e.item.id: e,
      };
      expect(byId['stale']!.item.overview, 'new summary');
      expect(byId['stale']!.itemFetchedAt, _now);
      expect(byId['fresh']!.item.overview, 'old summary');

      // The user's own record is untouched, and so is the list order.
      expect(byId['stale']!.record.action, SwipeAction.saved);
      expect(byId['stale']!.record.quickRating, QuickRating.loved);
      expect(
        byId['stale']!.record.timestamp,
        _now.subtract(const Duration(days: 151)),
      );
      expect(
        container.read(libraryProvider).map((e) => e.item.id),
        ['fresh', 'stale'],
      );

      // And it is on disk, not just in memory.
      final stored = {for (final e in await db.loadAll()) e.item.id: e};
      expect(stored['stale']!.item.overview, 'new summary');
      expect(stored['stale']!.itemFetchedAt, _now);

      // Nothing is stale any more.
      repository.requested.clear();
      expect(
        await container.read(libraryProvider.notifier).refreshStale(),
        0,
      );
      expect(repository.requested, isEmpty);
    });

    test('goes oldest first and stops at the batch size', () async {
      final (container, _, repository) = await library([
        for (var i = 0; i < kSnapshotRefreshBatch + 5; i++)
          _entry('t$i', daysOld: 160 + i),
      ]);

      final updated =
          await container.read(libraryProvider.notifier).refreshStale();

      expect(updated, kSnapshotRefreshBatch);
      expect(repository.requested, hasLength(kSnapshotRefreshBatch));
      expect(repository.requested.first, 't${kSnapshotRefreshBatch + 4}');

      // The next launch picks up the rest.
      repository.requested.clear();
      expect(
        await container.read(libraryProvider.notifier).refreshStale(),
        5,
      );
    });

    test('when offline it stops and keeps everything', () async {
      final (container, db, repository) = await library([
        _entry('a', daysOld: 200),
        _entry('b', daysOld: 190),
      ]);
      repository.offline = true;

      expect(
        await container.read(libraryProvider.notifier).refreshStale(),
        0,
      );
      expect(repository.requested, ['a']);
      expect(
        (await db.loadAll()).map((e) => e.item.overview),
        everyElement('old summary'),
      );
    });

    test('a title the catalogue dropped keeps its name and loses the rest',
        () async {
      final (container, _, repository) = await library([
        _entry('gone', daysOld: 200),
      ]);
      repository.gone.add('gone');

      expect(
        await container.read(libraryProvider.notifier).refreshStale(),
        1,
      );
      final entry = container.read(libraryProvider).single;
      expect(entry.item.title, 'Title gone');
      expect(entry.item.overview, isEmpty);
      expect(entry.item.posterUrl, isEmpty);
      expect(entry.record.action, SwipeAction.saved);
      expect(entry.itemFetchedAt, _now);
    });

    test('titles from another source are skipped without a request',
        () async {
      final (container, _, repository) = await library([
        _entry('mock_inception', daysOld: 400),
        _entry('tmdb', daysOld: 200),
      ]);
      repository.foreign.add('mock_inception');

      expect(
        await container.read(libraryProvider.notifier).refreshStale(),
        1,
      );
      expect(repository.requested, ['tmdb']);
    });
  });

  group('snapshot time', () {
    test('a card from the deck is stamped now; re-filing keeps the old stamp',
        () async {
      final old = _entry('x', daysOld: 100);
      final (container, _, _) = await library([old]);
      final controller = container.read(libraryProvider.notifier);

      // Moved from Watchlist to Watched in the Saved tab: same stored copy.
      await controller.record(old.item, SwipeAction.watched);
      expect(
        controller.entryFor('x')!.snapshotTime,
        _now.subtract(const Duration(days: 100)),
      );

      // Rating it does not change the stamp either.
      await controller.setRating('x', QuickRating.meh);
      expect(
        controller.entryFor('x')!.snapshotTime,
        _now.subtract(const Duration(days: 100)),
      );

      // The same title arriving again from the catalogue is a new copy.
      await controller.record(_item('x'), SwipeAction.saved);
      expect(controller.entryFor('x')!.snapshotTime, _now);
    });
  });

  group('TmdbMediaRepository.refreshed', () {
    TmdbMediaRepository repo(_FakeAdapter adapter) => TmdbMediaRepository(
          apiKey: 'test-key',
          dio: Dio(BaseOptions(baseUrl: 'https://api.themoviedb.org/3'))
            ..httpClientAdapter = adapter,
        );

    test('replaces every displayed field from the response', () async {
      final adapter = _FakeAdapter(jsonEncode({
        'id': 27205,
        'imdb_id': 'tt1375666',
        'title': 'Inception',
        'release_date': '2010-07-15',
        'original_language': 'en',
        'vote_average': 8.369,
        'overview': 'new summary',
        'poster_path': '/new.jpg',
        'runtime': 148,
        'genres': [
          {'id': 878, 'name': 'Science Fiction'},
        ],
        'credits': {
          'cast': [
            {'name': 'Leonardo DiCaprio'},
          ],
        },
        'keywords': {
          'keywords': [
            {'name': 'dream'},
          ],
        },
      }));

      final fresh = await repo(adapter).refreshed(_item('tmdb_movie_27205'));

      expect(adapter.last!.path, '/movie/27205');
      expect(fresh!.id, 'tmdb_movie_27205');
      expect(fresh.title, 'Inception');
      expect(fresh.overview, 'new summary');
      expect(fresh.posterUrl, endsWith('/new.jpg'));
      expect(fresh.posterUrl, startsWith('https://'));
      expect(fresh.rating, 8.4);
      expect(fresh.genres, ['Sci-Fi']);
      expect(fresh.runtimeOrEpisodes, '2h 28m');
      expect(fresh.cast, ['Leonardo DiCaprio']);
      expect(fresh.keywords, ['dream']);
      expect(fresh.imdbId, 'tt1375666');
      expect(fresh.tmdbId, 27205);
    });

    test('a 404 means the title is gone', () async {
      final adapter = _FakeAdapter('{"status_code":34}', status: 404);
      expect(
        repo(adapter).refreshed(_item('tmdb_movie_1')),
        throwsA(isA<MediaGoneException>()),
      );
    });

    test('a server error is not treated as gone', () async {
      final adapter = _FakeAdapter('{}', status: 500);
      expect(
        repo(adapter).refreshed(_item('tmdb_movie_1')),
        throwsA(isA<DioException>()),
      );
    });

    test('titles from elsewhere are not requested', () async {
      final adapter = _FakeAdapter('{}');
      expect(await repo(adapter).refreshed(_item('mock_inception')), isNull);
      expect(adapter.last, isNull);
    });
  });
}
