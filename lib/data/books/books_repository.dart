import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/book_genres.dart';
import '../../core/mock_book_data.dart';
import '../../core/safe_url.dart';
import '../catalog_cache.dart';
import '../media_repository.dart';
import '../models/models.dart';
import '../tmdb_media_repository.dart';

/// How ids of Open Library books start: `books:open_library:OL82563W`.
const String kOpenLibraryIdPrefix = 'books:open_library:';

/// Picks where the Books deck reads from:
///
/// 1. the catalogue proxy, when its address is set and is https. The proxy
///    keeps a copy of Open Library's slow answers, so the app never calls
///    Open Library itself;
/// 2. otherwise the books built into the app.
///
/// The first falls back to the built-in books when a request fails.
MediaRepository createBooksRepository({
  required CatalogCache cache,
  required DateTime Function() now,
  String proxyBaseUrl = kApiProxyBaseUrl,
}) {
  const mock = MockBooksRepository();
  final proxy = parseHttpsUrl(proxyBaseUrl.trim());
  if (proxy == null || proxy.hasQuery || proxy.hasFragment) return mock;

  final base = proxy.toString().replaceFirst(RegExp(r'/+$'), '');
  return FallbackMediaRepository(
    primary: OpenLibraryBooksRepository('$base/books', cache: cache, now: now),
    fallback: mock,
  );
}

/// Books from Open Library, read through the catalogue proxy at [baseUrl].
///
/// Every answer is also kept on the device: a deck page for a day, a book's
/// description for a month. A stored page is used again, whatever its age,
/// when the proxy cannot be reached.
class OpenLibraryBooksRepository implements MediaRepository {
  OpenLibraryBooksRepository(
    this.baseUrl, {
    required this._cache,
    required this._now,
    Dio? dio,
    this.retryDelay = const Duration(seconds: 3),
  }) : _dio = dio ?? _client(baseUrl);

  static Dio _client(String baseUrl) => Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      // A redirect could send the request somewhere else.
      followRedirects: false,
    ),
  );

  final String baseUrl;
  final CatalogCache _cache;
  final DateTime Function() _now;
  final Dio _dio;

  /// How long to wait before the one retry after the proxy says it is still
  /// fetching the answer from Open Library.
  final Duration retryDelay;

  static const Duration pageMaxAge = Duration(days: 1);
  static const Duration descriptionMaxAge = Duration(days: 30);

  /// A rating from fewer readers than this says too little to show.
  static const int minRatingsCount = 5;

  static final RegExp _workKey = RegExp(r'^/works/(OL[1-9]\d{0,11}W)$');

  @override
  String get sourceLabel => 'Open Library';

  /// One request per genre, because Open Library answers a search across
  /// several subjects slowly or not at all, and one-subject pages are shared
  /// by many more users in the proxy's store. The pages are then dealt out
  /// in turn, so the deck mixes the genres.
  @override
  Future<List<MediaItem>> discover(
    DiscoverFilters filters, {
    int page = 1,
  }) async {
    final picked = [
      for (final genre in filters.genres)
        if (kBookSubjects.containsKey(genre)) genre,
    ];
    final subjects = {
      for (final genre in picked.isEmpty ? kDefaultBookGenres : picked)
        kBookSubjects[genre]!,
    };

    Object? firstError;
    final pages = await Future.wait([
      for (final subject in subjects)
        _subjectPage(subject, filters, page).then<List<MediaItem>?>(
          (items) => items,
          onError: (Object error) {
            firstError ??= error;
            return null;
          },
        ),
    ]);
    final loaded = pages.nonNulls.toList();
    // Some genres answering is enough; with none there is nothing to show.
    if (loaded.isEmpty) throw firstError ?? StateError('no book subjects');

    final seen = <String>{};
    final mixed = <MediaItem>[];
    final longest = loaded.fold(
      0,
      (n, list) => list.length > n ? list.length : n,
    );
    for (var i = 0; i < longest; i++) {
      for (final list in loaded) {
        if (i < list.length && seen.add(list[i].id)) mixed.add(list[i]);
      }
    }
    return _withRating(mixed, filters);
  }

  /// One page of one subject: from the device if it was fetched within
  /// [pageMaxAge], otherwise from the proxy.
  Future<List<MediaItem>> _subjectPage(
    String subject,
    DiscoverFilters filters,
    int page,
  ) async {
    final languages = {
      for (final name in filters.languages) ?kBookLanguageCodes[name],
    }.toList()..sort();

    final query = <String, dynamic>{
      'subject': subject,
      if (languages.isNotEmpty) 'languages': languages.join(','),
      if (filters.minYear != null) 'min_year': filters.minYear,
      'page': page,
    };
    final cacheKey =
        'books:search:v2:${Uri(queryParameters: {for (final entry in query.entries) entry.key: '${entry.value}'}).query}';

    final stored = await _cache.readCatalogCache(cacheKey);
    final storedItems = stored == null ? null : _decodeItems(stored.payload);
    if (stored != null && storedItems != null) {
      final age = _now().difference(stored.fetchedAt);
      if (!age.isNegative && age <= pageMaxAge) return storedItems;
    }

    final List<MediaItem> items;
    try {
      final data = await _getWithRetry('/search', query);
      final docs = data?['docs'];
      items = [
        if (docs is List)
          for (final doc in docs)
            ?bookFromDoc(doc, preferredLanguages: filters.languages),
      ];
    } on Exception {
      // Offline or the proxy is down: an old page beats no page.
      if (storedItems != null) return storedItems;
      rethrow;
    }

    await _cache.writeCatalogCache(
      cacheKey,
      jsonEncode([for (final item in items) item.toJson()]),
      now: _now(),
    );
    return items;
  }

  /// Open Library cannot filter by rating reliably, so it is done here.
  List<MediaItem> _withRating(List<MediaItem> items, DiscoverFilters filters) {
    final min = filters.minRating;
    if (min == null) return items;
    return [
      for (final item in items)
        if (item.rating >= min) item,
    ];
  }

  /// One retry when the proxy answers 504: it is still waiting for Open
  /// Library and will have the answer stored shortly.
  Future<Map<String, dynamic>?> _getWithRetry(
    String path, [
    Map<String, dynamic>? query,
  ]) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: query,
      );
      return response.data;
    } on DioException catch (error) {
      if (error.response?.statusCode != 504) rethrow;
    }
    await Future<void>.delayed(retryDelay);
    final response = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: query,
    );
    return response.data;
  }

  static List<MediaItem>? _decodeItems(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! List) return null;
      return [
        for (final raw in decoded)
          if (raw is Map) MediaItem.fromJson(Map<String, dynamic>.from(raw)),
      ];
    } on FormatException {
      return null;
    }
  }

  /// Builds a book from one search result, or returns null when it cannot be
  /// shown: no valid id, no title or no cover.
  ///
  /// [preferredLanguages] are the languages the user filtered by; a book
  /// published in several languages is labelled with the first of those.
  MediaItem? bookFromDoc(
    Object? doc, {
    List<String> preferredLanguages = const [],
  }) {
    if (doc is! Map) return null;
    final key = _workKey.firstMatch(doc['key']?.toString() ?? '')?.group(1);
    final title = _clean(doc['title'], 200);
    final cover = doc['cover_i'];
    if (key == null || title.isEmpty) return null;
    if (cover is! int || cover <= 0) return null;

    List<String> strings(Object? value, int max) => [
      if (value is List)
        for (final entry in value)
          if (entry is String && _clean(entry, max).isNotEmpty)
            _clean(entry, max),
    ];

    final year = doc['first_publish_year'];
    final pages = doc['number_of_pages_median'];
    final average = doc['ratings_average'];
    final count = doc['ratings_count'];
    final rated =
        average is num &&
        count is num &&
        count >= minRatingsCount &&
        average > 0 &&
        average <= 5;

    final subjects = strings(doc['subject'], 60);
    final genres = bookGenresFromSubjects(subjects);

    return MediaItem(
      id: '$kOpenLibraryIdPrefix$key',
      title: title,
      year: year is int && year >= 1000 && year <= _now().year + 1 ? year : 0,
      language: _language(strings(doc['language'], 3), preferredLanguages),
      type: MediaType.book,
      genres: genres,
      // Open Library rates out of 5; the app shows ratings out of 10.
      rating: rated ? double.parse((average * 2).toStringAsFixed(1)) : 0,
      runtimeOrEpisodes: pages is int && pages > 0 && pages < 20000
          ? '$pages pages'
          : '',
      overview: '',
      posterUrl: '$baseUrl/cover/$cover',
      cast: strings(doc['author_name'], 80).take(3).toList(),
      keywords: _keywords(subjects, genres),
      ratingSourceLabel: rated ? 'Open Library' : null,
    );
  }

  static String _language(List<String> codes, List<String> preferred) {
    for (final name in preferred) {
      if (codes.contains(kBookLanguageCodes[name])) return name;
    }
    if (codes.isEmpty || codes.contains('eng')) return 'English';
    for (final entry in kBookLanguageCodes.entries) {
      if (codes.contains(entry.value)) return entry.key;
    }
    return 'Unknown';
  }

  /// A few short, readable subjects to show as tags. Open Library's lists
  /// also hold shelf marks, reading levels and other languages' headings.
  static List<String> _keywords(List<String> subjects, List<String> genres) {
    final plain = RegExp(r"^[A-Za-z][A-Za-z '&-]{2,23}$");
    // A tag that only repeats a genre shown above it adds nothing.
    final seen = {for (final genre in genres) genre.toLowerCase()};
    return [
      for (final subject in subjects)
        if (plain.hasMatch(subject) &&
            subject != subject.toUpperCase() &&
            seen.add(subject.toLowerCase()))
          subject,
    ].take(8).toList();
  }

  static String _clean(Object? value, int max) {
    if (value is! String) return '';
    final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length > max ? text.substring(0, max).trimRight() : text;
  }

  /// The description is fetched only here, when a book is opened.
  @override
  Future<MediaItem> details(MediaItem item) async {
    if (!item.id.startsWith(kOpenLibraryIdPrefix)) return item;
    final key = item.id.substring(kOpenLibraryIdPrefix.length);
    if (!_workKey.hasMatch('/works/$key')) return item;
    final cacheKey = 'books:work:v1:$key';

    final stored = await _cache.readCatalogCache(cacheKey);
    if (stored != null) {
      final age = _now().difference(stored.fetchedAt);
      if (!age.isNegative && age <= descriptionMaxAge) {
        return _withDescription(item, stored.payload);
      }
    }

    final String description;
    try {
      final data = await _getWithRetry('/work/$key');
      description = cleanDescription(data?['description']);
    } on Exception {
      if (stored != null) return _withDescription(item, stored.payload);
      rethrow;
    }
    await _cache.writeCatalogCache(cacheKey, description, now: _now());
    return _withDescription(item, description);
  }

  static MediaItem _withDescription(MediaItem item, String description) =>
      description.isEmpty ? item : item.copyWith(overview: description);

  /// Plain text of an Open Library description: without the source notes and
  /// link lists contributors often append, and cut to a readable length.
  static String cleanDescription(Object? raw) {
    if (raw is! String) return '';
    var text = raw.replaceAll('\r\n', '\n');
    for (final marker in [
      '\n----------',
      '\n([source]',
      '\n[source]',
      '\nContains:',
      '\nAlso contained in:',
    ]) {
      final cut = text.indexOf(marker);
      if (cut >= 0) text = text.substring(0, cut);
    }
    text = text
        // [label](address) and [label][1] keep their label only.
        .replaceAllMapped(
          RegExp(r'\[([^\]]{1,200})\]\((?:[^)]{0,500})\)'),
          (m) => m.group(1)!,
        )
        .replaceAllMapped(
          RegExp(r'\[([^\]]{1,200})\]\[\d{1,3}\]'),
          (m) => m.group(1)!,
        )
        .replaceAll(RegExp(r'[*_]{1,3}'), '')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (text.length <= 1200) return text;
    final cut = text.substring(0, 1200);
    final end = cut.lastIndexOf('. ');
    return end > 600 ? cut.substring(0, end + 1) : '${cut.trimRight()}…';
  }

  /// Open Library sets no limit on how long its data may be kept, so stored
  /// books are not re-read the way TMDB titles must be.
  @override
  Future<MediaItem?> refreshed(MediaItem item) async => null;

  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) async => null;
}

/// Fully offline books backed by [MockBookData].
class MockBooksRepository implements MediaRepository {
  const MockBooksRepository();

  @override
  String get sourceLabel => 'Offline demo books';

  @override
  Future<List<MediaItem>> discover(
    DiscoverFilters filters, {
    int page = 1,
  }) async {
    if (page > 1) return const [];
    bool matches(MediaItem book) {
      if (filters.languages.isNotEmpty &&
          !filters.languages.contains(book.language)) {
        return false;
      }
      if (filters.genres.isNotEmpty &&
          !filters.genres.any(book.genres.contains)) {
        return false;
      }
      if (filters.minRating != null && book.rating < filters.minRating!) {
        return false;
      }
      if (filters.minYear != null && book.year < filters.minYear!) return false;
      return true;
    }

    return MockBookData.items.where(matches).toList();
  }

  @override
  Future<MediaItem> details(MediaItem item) async => item;

  @override
  Future<MediaItem?> refreshed(MediaItem item) async => null;

  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) async => null;
}
