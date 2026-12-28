import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swipenext/core/book_genres.dart';
import 'package:swipenext/core/mock_book_data.dart';
import 'package:swipenext/data/books/book_recommendation_engine.dart';
import 'package:swipenext/data/books/books_repository.dart';
import 'package:swipenext/data/catalog_cache.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/data/models/models.dart';
import 'package:swipenext/data/recommendation_engine.dart';
import 'package:swipenext/data/tmdb_media_repository.dart';

const _proxy = 'https://swipenext-proxy.example.workers.dev/books';

/// Answers each request from [answers] in turn and records what was asked.
class _FakeProxy implements HttpClientAdapter {
  _FakeProxy(this.answers);

  final List<(int, Object)> answers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) =
        answers[requests.length <= answers.length
            ? requests.length - 1
            : answers.length - 1];
    return ResponseBody.fromBytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _MemoryCache implements CatalogCache {
  final Map<String, CachedCatalogPayload> rows = {};

  @override
  Future<CachedCatalogPayload?> readCatalogCache(String cacheKey) async =>
      rows[cacheKey];

  @override
  Future<void> writeCatalogCache(
    String cacheKey,
    String payload, {
    required DateTime now,
  }) async {
    rows[cacheKey] = (fetchedAt: now, payload: payload);
  }
}

Map<String, Object?> _doc({
  String key = '/works/OL82563W',
  Object? title = 'A Book',
  Object? cover = 15155833,
}) => {
  'key': key,
  'title': title,
  'author_name': ['First Author', 'Second Author'],
  'cover_i': cover,
  'first_publish_year': 1997,
  'subject': ['Fantasy', 'Magic', 'JUVENILE FICTION', 'Detective stories'],
  'ratings_average': 4.2241836,
  'ratings_count': 1133,
  'number_of_pages_median': 302,
  'language': ['hin', 'eng'],
};

void main() {
  var now = DateTime(2026, 12, 28, 12);

  ({OpenLibraryBooksRepository repo, _FakeProxy proxy, _MemoryCache cache})
  build(List<(int, Object)> answers, {_MemoryCache? cache}) {
    final proxy = _FakeProxy(answers);
    final store = cache ?? _MemoryCache();
    final repo = OpenLibraryBooksRepository(
      _proxy,
      cache: store,
      now: () => now,
      dio: Dio(BaseOptions(baseUrl: _proxy))..httpClientAdapter = proxy,
      retryDelay: Duration.zero,
    );
    return (repo: repo, proxy: proxy, cache: store);
  }

  setUp(() => now = DateTime(2026, 12, 28, 12));

  group('Open Library books', () {
    test('asks the proxy with fixed names and builds a book', () async {
      final t = build([
        (
          200,
          {
            'docs': [_doc()],
          },
        ),
      ]);
      final books = await t.repo.discover(
        const DiscoverFilters(
          languages: ['Hindi', 'English', 'Klingon'],
          genres: ['Fantasy', 'Rom-Com'],
          minYear: 1990,
        ),
        page: 2,
      );

      final sent = t.proxy.requests.single.uri;
      expect(sent.path, '/books/search');
      expect(sent.queryParameters, {
        'subject': 'fantasy',
        'languages': 'eng,hin',
        'min_year': '1990',
        'page': '2',
      });

      final book = books.single;
      expect(book.id, 'books:open_library:OL82563W');
      expect(book.type, MediaType.book);
      expect(book.title, 'A Book');
      expect(book.year, 1997);
      expect(book.language, 'Hindi');
      expect(book.genres, ['Fantasy', 'Mystery']);
      expect(book.keywords, ['Magic', 'Detective stories']);
      expect(book.cast, ['First Author', 'Second Author']);
      expect(book.rating, 8.4);
      expect(book.ratingSourceLabel, 'Open Library');
      expect(book.runtimeOrEpisodes, '302 pages');
      expect(book.posterUrl, '$_proxy/cover/15155833');
      expect(book.tmdbId, isNull);
    });

    test('with no genre picked it asks for the default mix', () async {
      final t = build([
        (200, {'docs': <Object>[]}),
      ]);
      await t.repo.discover(const DiscoverFilters());
      expect(
        t.proxy.requests.map((r) => r.uri.queryParameters['subject']).toSet(),
        {'fiction', 'biography', 'history'},
      );
    });

    test(
      'asks for each picked genre and deals the pages out in turn',
      () async {
        final t = build([
          (
            200,
            {
              'docs': [_doc(key: '/works/OL1W'), _doc(key: '/works/OL2W')],
            },
          ),
          (
            200,
            {
              'docs': [_doc(key: '/works/OL3W'), _doc(key: '/works/OL1W')],
            },
          ),
        ]);
        final books = await t.repo.discover(
          const DiscoverFilters(genres: ['Fantasy', 'Mystery']),
        );
        expect(t.proxy.requests.map((r) => r.uri.queryParameters['subject']), [
          'fantasy',
          'mystery',
        ]);
        expect(books.map((b) => b.id.split(':').last), [
          'OL1W',
          'OL3W',
          'OL2W',
        ]);
      },
    );

    test('one genre failing does not empty the deck', () async {
      final t = build([
        (502, {'error': 'upstream_error'}),
        (
          200,
          {
            'docs': [_doc()],
          },
        ),
      ]);
      final books = await t.repo.discover(
        const DiscoverFilters(genres: ['Fantasy', 'Mystery']),
      );
      expect(books, hasLength(1));
    });

    test('drops results that cannot be shown', () async {
      final t = build([
        (
          200,
          {
            'docs': [
              _doc(key: '/authors/OL1A'),
              _doc(key: '/works/OL1W/../x'),
              _doc(title: '  '),
              _doc(title: 7),
              _doc(cover: null),
              _doc(cover: '15155833'),
              _doc(cover: -1),
              'text',
              _doc(key: '/works/OL9W'),
            ],
          },
        ),
      ]);
      final books = await t.repo.discover(
        const DiscoverFilters(genres: ['Fantasy']),
      );
      expect(books.map((b) => b.id), ['books:open_library:OL9W']);
    });

    test('a rating from too few readers is not shown', () async {
      final few = _doc()..['ratings_count'] = 2;
      final odd = _doc(key: '/works/OL2W')..['ratings_average'] = 40;
      final t = build([
        (
          200,
          {
            'docs': [few, odd],
          },
        ),
      ]);
      final books = await t.repo.discover(
        const DiscoverFilters(minRating: 0, genres: ['Fantasy']),
      );
      expect(books.map((b) => b.rating), [0, 0]);
      expect(books.first.ratingSourceLabel, isNull);
    });

    test('filters by rating on the device', () async {
      final low = _doc(key: '/works/OL2W')..['ratings_average'] = 3.0;
      final t = build([
        (
          200,
          {
            'docs': [_doc(), low],
          },
        ),
      ]);
      final books = await t.repo.discover(
        const DiscoverFilters(minRating: 8, genres: ['Fantasy']),
      );
      expect(books.map((b) => b.id), ['books:open_library:OL82563W']);
      expect(
        t.proxy.requests.single.uri.queryParameters,
        isNot(contains('min_rating')),
      );
    });

    test('a page is asked for once a day and survives an outage', () async {
      final t = build([
        (
          200,
          {
            'docs': [_doc()],
          },
        ),
        (502, {'error': 'upstream_unreachable'}),
      ]);
      const filters = DiscoverFilters(genres: ['Fantasy']);
      await t.repo.discover(filters);

      now = now.add(const Duration(hours: 23));
      expect(await t.repo.discover(filters), hasLength(1));
      expect(t.proxy.requests, hasLength(1));

      // A day later the page is stale, but the proxy is down.
      now = now.add(const Duration(hours: 2));
      expect(await t.repo.discover(filters), hasLength(1));
      expect(t.proxy.requests, hasLength(2));
    });

    test('with nothing stored a failure is passed on', () async {
      final t = build([
        (502, {'error': 'upstream_unreachable'}),
      ]);
      await expectLater(
        t.repo.discover(const DiscoverFilters()),
        throwsA(isA<DioException>()),
      );
    });

    test('tries once more while the proxy is still fetching', () async {
      final t = build([
        (504, {'error': 'warming_up'}),
        (
          200,
          {
            'docs': [_doc()],
          },
        ),
      ]);
      expect(
        await t.repo.discover(const DiscoverFilters(genres: ['Fantasy'])),
        hasLength(1),
      );
      expect(t.proxy.requests, hasLength(2));
    });

    test('a damaged stored page is fetched again', () async {
      final cache = _MemoryCache();
      final t = build([
        (
          200,
          {
            'docs': [_doc()],
          },
        ),
      ], cache: cache);
      cache.rows['books:search:v2:subject=fantasy&page=1'] = (
        fetchedAt: now,
        payload: '{not json',
      );
      expect(
        await t.repo.discover(const DiscoverFilters(genres: ['Fantasy'])),
        hasLength(1),
      );
      expect(t.proxy.requests, hasLength(1));
      expect(
        cache.rows['books:search:v2:subject=fantasy&page=1']!.payload,
        startsWith('['),
      );
    });

    test(
      'the description is fetched when a book is opened, then kept',
      () async {
        final t = build([
          (
            200,
            {
              'docs': [_doc()],
            },
          ),
          (200, {'description': 'A boy learns he is a wizard.'}),
        ]);
        final book = (await t.repo.discover(
          const DiscoverFilters(genres: ['Fantasy']),
        )).single;
        expect(book.overview, isEmpty);
        expect(t.proxy.requests, hasLength(1));

        final opened = await t.repo.details(book);
        expect(opened.overview, 'A boy learns he is a wizard.');
        expect(t.proxy.requests.last.uri.path, '/books/work/OL82563W');

        expect((await t.repo.details(book)).overview, opened.overview);
        expect(t.proxy.requests, hasLength(2));
      },
    );

    test(
      'details never asks about a title that is not an Open Library book',
      () async {
        final t = build([]);
        for (final id in [
          'tmdb_movie_27205',
          'mock_book_dracula',
          'books:open_library:../authors/OL1A',
        ]) {
          final item = MockBookData.items.first.copyWith();
          final other = MediaItem.fromJson({...item.toJson(), 'id': id});
          expect(await t.repo.details(other), same(other));
        }
        expect(t.proxy.requests, isEmpty);
      },
    );

    test('cleans a description', () {
      expect(
        OpenLibraryBooksRepository.cleanDescription(
          'A **bold** story about [Middle-earth](https://example.com/x) and '
          '[hobbits][1].\r\n\r\n----------\r\nAlso contained in:\r\n - [x](y)',
        ),
        'A bold story about Middle-earth and hobbits.',
      );
      expect(OpenLibraryBooksRepository.cleanDescription(null), '');
      expect(OpenLibraryBooksRepository.cleanDescription({'value': 'x'}), '');
      final long = OpenLibraryBooksRepository.cleanDescription('Word. ' * 500);
      expect(long.length, lessThanOrEqualTo(1201));
      expect(long.endsWith('.'), isTrue);
    });

    test('without a proxy address the built-in books are used', () async {
      final cache = _MemoryCache();
      for (final address in ['', 'http://insecure.example', 'not a url']) {
        final repo = createBooksRepository(
          cache: cache,
          now: () => now,
          proxyBaseUrl: address,
        );
        expect(repo, isA<MockBooksRepository>(), reason: address);
      }
      expect(
        createBooksRepository(
          cache: cache,
          now: () => now,
          proxyBaseUrl: 'https://proxy.example/',
        ),
        isA<FallbackMediaRepository>(),
      );
    });
  });

  group('book genres', () {
    test('reads genres out of free-text subjects', () {
      expect(
        bookGenresFromSubjects([
          'Science fiction',
          'Fiction, historical, general',
          'History',
          'Love stories',
          'Fiction',
        ]),
        ['Fiction', 'Sci-Fi', 'Romance', 'Historical'],
      );
      // "fiction" and "history" inside other subjects do not count.
      expect(bookGenresFromSubjects(['Science fiction']), ['Sci-Fi']);
      expect(bookGenresFromSubjects(['Fiction, historical']), ['Historical']);
      expect(bookGenresFromSubjects(['World history', 'Science']), [
        'History',
        'Science',
      ]);
      expect(bookGenresFromSubjects(const []), isEmpty);
    });

    test('every built-in book is a book with a known genre', () {
      final ids = <String>{};
      for (final book in MockBookData.items) {
        expect(ids.add(book.id), isTrue, reason: book.id);
        expect(book.type, MediaType.book);
        expect(book.cast, isNotEmpty);
        expect(
          book.genres.every(kBookSubjects.containsKey),
          isTrue,
          reason: book.id,
        );
      }
    });

    test('built-in books follow the filters', () async {
      const repo = MockBooksRepository();
      expect(
        await repo.discover(const DiscoverFilters()),
        hasLength(MockBookData.items.length),
      );
      final poetry = await repo.discover(
        const DiscoverFilters(genres: ['Poetry'], languages: ['Bengali']),
      );
      expect(poetry.single.title, 'Gitanjali');
      expect(await repo.discover(const DiscoverFilters(), page: 2), isEmpty);
    });
  });

  group('book ranking', () {
    const engine = BookRecommendationEngine();
    final at = DateTime(2026, 12, 28);

    MediaItem book(
      String id, {
      List<String> genres = const ['Fiction'],
      String author = 'Someone',
      double rating = 7,
      MediaType type = MediaType.book,
    }) => MediaItem(
      id: id,
      title: id,
      year: 2000,
      language: 'English',
      type: type,
      genres: genres,
      rating: rating,
      runtimeOrEpisodes: '',
      overview: '',
      posterUrl: '',
      cast: [author],
    );

    LibraryEntry did(
      MediaItem item,
      SwipeAction action, {
      QuickRating? rating,
      DateTime? snoozedUntil,
    }) => LibraryEntry(
      item: item,
      record: SwipeRecord(
        mediaId: item.id,
        action: action,
        timestamp: at,
        quickRating: rating,
        snoozedUntil: snoozedUntil,
      ),
    );

    test('with no history, genres take turns instead of one coming first',
        () {
      final cards = engine.rank(
        candidates: [
          book('bio-1', genres: ['Biography'], rating: 9.5),
          book('bio-2', genres: ['Biography'], rating: 9.4),
          book('bio-3', genres: ['Biography'], rating: 9.3),
          book('fic-1', genres: ['Fiction'], rating: 8),
          book('fic-2', genres: ['Fiction'], rating: 7),
          book('his-1', genres: ['History'], rating: 6),
        ],
        history: const [],
        now: at,
      );
      expect(cards.map((c) => c.item.id), [
        'bio-1',
        'fic-1',
        'his-1',
        'bio-2',
        'fic-2',
        'bio-3',
      ]);
    });

    test('a liked genre still comes before the mix', () {
      final cards = engine.rank(
        candidates: [
          book('bio-1', genres: ['Biography'], rating: 9.5),
          book('fan-1', genres: ['Fantasy'], rating: 6),
          book('fan-2', genres: ['Fantasy'], rating: 5),
          book('fic-1', genres: ['Fiction'], rating: 8),
        ],
        history: [
          did(book('saved', genres: ['Fantasy']), SwipeAction.saved),
        ],
        now: at,
      );
      expect(cards.map((c) => c.item.id), ['fan-1', 'fan-2', 'bio-1', 'fic-1']);
    });

    test('prefers liked authors, then liked genres', () {
      final cards = engine.rank(
        candidates: [
          book('plain', genres: ['History'], rating: 9.9),
          book('same-genre', genres: ['Fantasy']),
          book('same-author', genres: ['Poetry'], author: 'Liked Author'),
        ],
        history: [
          did(
            book('saved', genres: ['Fantasy'], author: 'Liked Author'),
            SwipeAction.saved,
          ),
        ],
        now: at,
      );
      expect(cards.map((c) => c.item.id), [
        'same-author',
        'same-genre',
        'plain',
      ]);
      expect(cards[0].reason, 'Book • More by Liked Author');
      expect(cards[1].reason, 'Book • Fantasy');
      expect(cards[2].reason, 'Book • History');
    });

    test('pushes down the genre of books the user turned away', () {
      final cards = engine.rank(
        candidates: [
          book('horror', genres: ['Horror'], rating: 9),
          book('poetry', genres: ['Poetry'], rating: 5),
        ],
        history: [
          did(book('no', genres: ['Horror']), SwipeAction.notInterested),
        ],
        now: at,
      );
      expect(cards.map((c) => c.item.id), ['poetry', 'horror']);
    });

    test('hides swiped books and brings back an expired snooze', () {
      final cards = engine.rank(
        candidates: [book('read'), book('resting'), book('back'), book('new')],
        history: [
          did(book('read'), SwipeAction.watched),
          did(
            book('resting'),
            SwipeAction.snoozed,
            snoozedUntil: at.add(const Duration(days: 1)),
          ),
          did(
            book('back'),
            SwipeAction.snoozed,
            snoozedUntil: at.subtract(const Duration(days: 1)),
          ),
        ],
        now: at,
      );
      expect(cards.map((c) => c.item.id).toSet(), {'back', 'new'});
      expect(
        cards.firstWhere((c) => c.item.id == 'back').skippedEarlier,
        isTrue,
      );
    });

    test('films and books do not influence each other', () {
      final film = book('film', genres: ['Fantasy'], type: MediaType.movie);
      final cards = engine.rank(
        candidates: [
          film,
          book('fantasy-book', genres: ['Fantasy'], rating: 5),
          book('other-book', genres: ['History'], rating: 9),
        ],
        history: [did(film, SwipeAction.saved)],
        now: at,
      );
      // The saved fantasy film gives fantasy books no boost, and the film
      // itself is never offered as a book.
      expect(cards.map((c) => c.item.id), ['other-book', 'fantasy-book']);

      // A saved book leaves the film ranking exactly as it was.
      const films = RecommendationEngine();
      const prefs = UserPreferences();
      final candidates = [
        book('f1', genres: ['Fantasy'], type: MediaType.movie, rating: 5),
        book('f2', genres: ['Drama'], type: MediaType.movie, rating: 9),
      ];
      final without = films.rank(
        candidates: candidates,
        history: const [],
        prefs: prefs,
        now: at,
      );
      final onlyFilms = [
        for (final entry in [
          did(book('b', genres: ['Fantasy']), SwipeAction.saved),
        ])
          if (!entry.item.type.isBook) entry,
      ];
      final withBook = films.rank(
        candidates: candidates,
        history: onlyFilms,
        prefs: prefs,
        now: at,
      );
      expect(withBook.map((c) => c.item.id), without.map((c) => c.item.id));
    });
  });
}
