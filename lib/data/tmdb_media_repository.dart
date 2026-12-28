import 'package:dio/dio.dart';

import '../core/region_languages.dart';
import '../core/safe_url.dart';
import 'media_repository.dart';
import 'models/models.dart';

/// Build-time TMDB v3 key: `flutter run --dart-define=TMDB_API_KEY=...`.
const String kTmdbApiKey = String.fromEnvironment('TMDB_API_KEY');

/// Build-time address of the catalogue proxy (see `proxy/`), for example
/// `--dart-define=API_PROXY_BASE_URL=https://swipenext-proxy.example.workers.dev`.
/// The proxy holds the TMDB key, so a build that uses it needs no key at all.
const String kApiProxyBaseUrl = String.fromEnvironment('API_PROXY_BASE_URL');

/// Picks where the catalogue comes from, in this order:
///
/// 1. the proxy, when its address is set and is https: no key in the app;
/// 2. TMDB directly, when only a key is set: for development;
/// 3. the built-in demo catalogue.
///
/// The first two fall back to the demo catalogue when a request fails.
MediaRepository createMediaRepository({
  String apiKey = kTmdbApiKey,
  String proxyBaseUrl = kApiProxyBaseUrl,
}) {
  const mock = MockMediaRepository();

  final proxy = parseHttpsUrl(proxyBaseUrl.trim());
  if (proxy != null && !proxy.hasQuery && !proxy.hasFragment) {
    final base = proxy.toString().replaceFirst(RegExp(r'/+$'), '');
    return FallbackMediaRepository(
      primary: TmdbMediaRepository.viaProxy('$base/tmdb'),
      fallback: mock,
    );
  }

  if (apiKey.trim().isEmpty) return mock;
  return FallbackMediaRepository(
    primary: TmdbMediaRepository(apiKey: apiKey.trim()),
    fallback: mock,
  );
}

class TmdbMediaRepository implements MediaRepository {
  TmdbMediaRepository({required this.apiKey, Dio? dio})
      : _dio = dio ?? _client('https://api.themoviedb.org/3');

  /// Talks to the catalogue proxy at [baseUrl], which adds the TMDB key on
  /// its side. Nothing secret is sent from the app.
  TmdbMediaRepository.viaProxy(String baseUrl, {Dio? dio})
      : apiKey = '',
        _dio = dio ?? _client(baseUrl);

  static Dio _client(String baseUrl) => Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          // A redirect could send the request somewhere else.
          followRedirects: false,
        ),
      );

  /// Empty when the proxy is used.
  final String apiKey;

  Map<String, dynamic> get _auth =>
      apiKey.isEmpty ? const {} : {'api_key': apiKey};
  final Dio _dio;

  static const String _imageBase = 'https://image.tmdb.org/t/p';

  /// Genre name → TMDB movie genre ids. Several ids mean "any of these".
  static const Map<String, List<int>> movieGenreIds = {
    'Drama': [18],
    'Action': [28],
    'Thriller': [53],
    'Comedy': [35],
    'Romance': [10749],
    'Rom-Com': [10749],
    'Sci-Fi': [878],
    'Horror': [27],
    'Mystery': [9648],
    'Crime': [80],
    'Fantasy': [14],
    'Animation': [16],
    'Documentary': [99],
    'Biography': [36],
  };

  /// TMDB uses a different, smaller genre list for TV; these are the nearest
  /// equivalents (TV has no Thriller, Horror or Romance genre).
  static const Map<String, List<int>> tvGenreIds = {
    'Drama': [18],
    'Action': [10759],
    'Thriller': [9648, 80],
    'Comedy': [35],
    'Romance': [18],
    'Rom-Com': [35],
    'Sci-Fi': [10765],
    'Horror': [9648],
    'Mystery': [9648],
    'Crime': [80],
    'Fantasy': [10765],
    'Animation': [16],
    'Documentary': [99],
    'Biography': [99],
  };

  static const Map<int, String> _genreNames = {
    18: 'Drama',
    28: 'Action',
    53: 'Thriller',
    35: 'Comedy',
    10749: 'Romance',
    878: 'Sci-Fi',
    27: 'Horror',
    9648: 'Mystery',
    80: 'Crime',
    14: 'Fantasy',
    16: 'Animation',
    99: 'Documentary',
    36: 'History',
    12: 'Adventure',
    10751: 'Family',
    10402: 'Music',
    10752: 'War',
    37: 'Western',
    10759: 'Action',
    10765: 'Sci-Fi',
    10768: 'War',
    10762: 'Kids',
    10764: 'Reality',
  };

  static const int _documentaryGenre = 99;
  static const int _animationGenre = 16;

  /// Full poster URL for a TMDB `poster_path`; empty when there is no poster.
  static String posterUrl(String? posterPath, {String size = 'w780'}) {
    if (posterPath == null || posterPath.isEmpty) return '';
    return '$_imageBase/$size$posterPath';
  }

  /// Swaps the size segment of a TMDB image URL, e.g. w780 → w500 for grids.
  /// Non-TMDB URLs are returned unchanged.
  static String resizePoster(String url, String size) {
    if (!url.startsWith(_imageBase)) return url;
    return url.replaceFirst(RegExp(r'/t/p/[a-z0-9]+/'), '/t/p/$size/');
  }

  @override
  String get sourceLabel => 'TMDB';

  @override
  Future<List<MediaItem>> discover(
    DiscoverFilters filters, {
    int page = 1,
  }) async {
    // Books never come from this catalogue.
    final types = filters.types.isEmpty
        ? MediaTypeX.filmTypes
        : filters.types.where((type) => !type.isBook).toSet();
    final lists = await Future.wait(
      types.map((type) => _discoverType(type, filters, page)),
    );

    final seen = <String>{};
    return [
      for (final list in lists)
        for (final item in list)
          if (seen.add(item.id)) item,
    ];
  }

  Future<List<MediaItem>> _discoverType(
    MediaType type,
    DiscoverFilters filters,
    int page,
  ) async {
    final isTv = type == MediaType.webSeries || type == MediaType.anime;
    final genreMap = isTv ? tvGenreIds : movieGenreIds;

    final query = <String, dynamic>{
      ..._auth,
      'sort_by': 'popularity.desc',
      'include_adult': 'false',
      'vote_count.gte': 50,
      'page': page,
    };

    final codes = filters.languages
        .map(languageCodeFor)
        .whereType<String>()
        .toSet();
    if (codes.isNotEmpty) {
      query['with_original_language'] = codes.join('|');
    } else if (type == MediaType.anime) {
      query['with_original_language'] = 'ja';
    }

    // Each type has a genre that defines it; the picked genres are OR-ed.
    final picked = <int>{
      for (final genre in filters.genres) ...?genreMap[genre],
    };
    switch (type) {
      case MediaType.documentary:
        query['with_genres'] = '$_documentaryGenre';
      case MediaType.anime:
        picked.remove(_animationGenre);
        // A comma is AND on TMDB: animation AND any picked genre.
        query['with_genres'] = picked.isEmpty
            ? '$_animationGenre'
            : '$_animationGenre,${picked.join('|')}';
      case MediaType.movie:
      case MediaType.webSeries:
      case MediaType.book:
        if (picked.isNotEmpty) query['with_genres'] = picked.join('|');
        query['without_genres'] = isTv
            ? '$_documentaryGenre,$_animationGenre'
            : '$_documentaryGenre';
    }

    if (filters.minRating != null) {
      query['vote_average.gte'] = filters.minRating;
    }
    if (filters.minYear != null) {
      final from = '${filters.minYear}-01-01';
      query[isTv ? 'first_air_date.gte' : 'primary_release_date.gte'] = from;
    }

    final response = await _dio.get<Map<String, dynamic>>(
      isTv ? '/discover/tv' : '/discover/movie',
      queryParameters: query,
    );
    final results = response.data?['results'];
    if (results is! List) return const [];

    return [
      for (final raw in results)
        if (raw is Map<String, dynamic>) _mapResult(raw, type, isTv),
    ];
  }

  MediaItem _mapResult(Map<String, dynamic> raw, MediaType type, bool isTv) {
    final date = (raw[isTv ? 'first_air_date' : 'release_date'] ?? '')
        .toString();
    final genreIds = raw['genre_ids'];
    final genres = <String>[];
    if (genreIds is List) {
      for (final id in genreIds) {
        final name = _genreNames[id];
        if (name != null && !genres.contains(name)) genres.add(name);
      }
    }

    return MediaItem(
      id: 'tmdb_${isTv ? 'tv' : 'movie'}_${raw['id']}',
      title: (raw[isTv ? 'name' : 'title'] ?? 'Untitled').toString(),
      year: date.length >= 4 ? int.tryParse(date.substring(0, 4)) ?? 0 : 0,
      language: languageNameFor((raw['original_language'] ?? '').toString()),
      type: type,
      genres: genres,
      rating: double.parse(
        ((raw['vote_average'] as num?)?.toDouble() ?? 0).toStringAsFixed(1),
      ),
      runtimeOrEpisodes: '',
      overview: (raw['overview'] ?? '').toString(),
      posterUrl: posterUrl(raw['poster_path']?.toString()),
      tmdbId: (raw['id'] as num?)?.toInt(),
      ratingSourceLabel: 'TMDB',
    );
  }

  @override
  Future<MediaItem> details(MediaItem item) async =>
      await refreshed(item) ?? item;

  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) async {
    final parts = item.id.split('_');
    if (parts.length != 3 || parts.first != 'tmdb') return null;
    if (!RegExp(r'^[1-9]\d{0,8}$').hasMatch(parts[2])) return null;
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(country)) return null;
    final kind = parts[1] == 'tv' ? 'tv' : 'movie';

    final response = await _dio.get<Map<String, dynamic>>(
      '/$kind/${parts[2]}/watch/providers',
      queryParameters: _auth,
    );
    return parseWatchProviders(
      response.data,
      country: country,
      // TMDB's own page for this title, which lists the same services with
      // links. Built here, so nothing from the response is ever opened.
      link: 'https://www.themoviedb.org/$kind/${parts[2]}/watch?locale=$country',
    );
  }

  /// Turns TMDB's watch-provider answer into the options for one [country].
  /// Anything malformed is skipped. Every option opens [link].
  static List<StreamingOption> parseWatchProviders(
    Object? data, {
    required String country,
    required String link,
  }) {
    final results = data is Map ? data['results'] : null;
    final region = results is Map ? results[country] : null;
    if (region is! Map) return const [];

    // TMDB's group name → the type shown in the app, in display order.
    const groups = {
      'flatrate': 'subscription',
      'free': 'free',
      'ads': 'free',
      'rent': 'rent',
      'buy': 'buy',
    };
    final logoPath = RegExp(r'^/[A-Za-z0-9_-]{1,64}\.(?:jpg|png)$');
    final seen = <String>{};
    final options = <StreamingOption>[];

    for (final type in const ['subscription', 'free', 'rent', 'buy']) {
      var count = 0;
      for (final group in groups.entries.where((g) => g.value == type)) {
        final list = region[group.key];
        if (list is! List) continue;
        for (final raw in list) {
          if (count >= 8 || raw is! Map) continue;
          final logo = raw['logo_path']?.toString() ?? '';
          final option = StreamingOption.tryFromMap({
            'serviceName': raw['provider_name'],
            'type': type,
            'deepLink': link,
            'logoUrl': logoPath.hasMatch(logo) ? '$_imageBase/w92$logo' : null,
          });
          if (option == null) continue;
          if (!seen.add('$type|${option.serviceName.toLowerCase()}')) continue;
          options.add(option);
          count++;
        }
      }
    }
    return options;
  }

  @override
  Future<MediaItem?> refreshed(MediaItem item) async {
    final parts = item.id.split('_');
    if (parts.length != 3 || parts.first != 'tmdb') return null;
    if (!RegExp(r'^[1-9]\d{0,8}$').hasMatch(parts[2])) return null;
    final isTv = parts[1] == 'tv';

    final Response<Map<String, dynamic>> response;
    try {
      response = await _dio.get<Map<String, dynamic>>(
        '/${isTv ? 'tv' : 'movie'}/${parts[2]}',
        queryParameters: {
          ..._auth,
          'append_to_response': 'credits,keywords',
        },
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) throw const MediaGoneException();
      rethrow;
    }
    final data = response.data;
    if (data == null) return item;

    List<String> names(Object? list, {int limit = 8}) => list is List
        ? list
            .whereType<Map<String, dynamic>>()
            .map((e) => (e['name'] ?? '').toString())
            .where((name) => name.isNotEmpty)
            .take(limit)
            .toList()
        : const [];

    final credits = data['credits'];
    final keywords = data['keywords'];
    final detailGenres = names(data['genres'])
        .map((name) => name == 'Science Fiction' ? 'Sci-Fi' : name)
        .toList();

    String? text(String key) {
      final value = data[key]?.toString().trim() ?? '';
      return value.isEmpty ? null : value;
    }

    final date = text(isTv ? 'first_air_date' : 'release_date') ?? '';
    final year = date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null;
    final vote = (data['vote_average'] as num?)?.toDouble();
    final language = text('original_language');
    final poster = posterUrl(data['poster_path']?.toString());

    // Everything shown for the title is taken from this response; a field the
    // response leaves out keeps its stored value.
    return MediaItem(
      id: item.id,
      title: text(isTv ? 'name' : 'title') ?? item.title,
      year: year ?? item.year,
      language: language == null ? item.language : languageNameFor(language),
      type: item.type,
      genres: detailGenres.isEmpty ? item.genres : detailGenres,
      rating: vote == null
          ? item.rating
          : double.parse(vote.toStringAsFixed(1)),
      runtimeOrEpisodes: isTv ? _episodesLabel(data) : _runtimeLabel(data),
      overview: text('overview') ?? item.overview,
      posterUrl: poster.isEmpty ? item.posterUrl : poster,
      cast: names(credits is Map ? credits['cast'] : null),
      keywords: names(
        keywords is Map ? (keywords['keywords'] ?? keywords['results']) : null,
        limit: 10,
      ),
      traktId: item.traktId,
      imdbId: MediaItem.cleanImdbId(data['imdb_id']) ?? item.imdbId,
      tmdbId: (data['id'] as num?)?.toInt() ?? item.tmdbId,
      tvdbId: item.tvdbId,
      ratingSourceLabel: 'TMDB',
    );
  }

  String _runtimeLabel(Map<String, dynamic> data) {
    final minutes = (data['runtime'] as num?)?.toInt() ?? 0;
    if (minutes <= 0) return '';
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }

  String _episodesLabel(Map<String, dynamic> data) {
    final seasons = (data['number_of_seasons'] as num?)?.toInt() ?? 0;
    final episodes = (data['number_of_episodes'] as num?)?.toInt() ?? 0;
    return [
      if (seasons > 0) '$seasons season${seasons == 1 ? '' : 's'}',
      if (episodes > 0) '$episodes episode${episodes == 1 ? '' : 's'}',
    ].join(' • ');
  }
}

/// Uses [primary] and silently switches to [fallback] when a request fails, so
/// the deck is never empty just because the network is down.
class FallbackMediaRepository implements MediaRepository {
  FallbackMediaRepository({required this.primary, required this.fallback});

  final MediaRepository primary;
  final MediaRepository fallback;

  bool _usingFallback = false;

  @override
  String get sourceLabel => _usingFallback
      ? '${fallback.sourceLabel} (${primary.sourceLabel} unreachable)'
      : primary.sourceLabel;

  @override
  Future<List<MediaItem>> discover(
    DiscoverFilters filters, {
    int page = 1,
  }) async {
    try {
      final items = await primary.discover(filters, page: page);
      _usingFallback = false;
      return items;
    } on Exception {
      _usingFallback = true;
      return fallback.discover(filters, page: page);
    }
  }

  @override
  Future<MediaItem> details(MediaItem item) async {
    try {
      return await primary.details(item);
    } on Exception {
      return fallback.details(item);
    }
  }

  /// No fallback here: a title that cannot be refreshed stays as it is, and
  /// the caller decides what to do about the failure.
  @override
  Future<MediaItem?> refreshed(MediaItem item) => primary.refreshed(item);

  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) =>
      primary.whereToWatch(item, country: country);
}
