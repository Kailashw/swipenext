import '../core/genres.dart';
import '../core/mock_media_data.dart';
import 'models/models.dart';

/// Filters picked in the Discover filter bar. Empty lists mean "any".
class DiscoverFilters {
  const DiscoverFilters({
    this.languages = const [],
    this.types = const [],
    this.genres = const [],
    this.minRating,
    this.minYear,
  });

  final List<String> languages;
  final List<MediaType> types;
  final List<String> genres;
  final double? minRating;
  final int? minYear;

  /// Rebuilds the filters; the nullable values are replaced as given, so pass
  /// the current value to keep it.
  DiscoverFilters copyWith({
    List<String>? languages,
    List<MediaType>? types,
    List<String>? genres,
    required double? minRating,
    required int? minYear,
  }) {
    return DiscoverFilters(
      languages: languages ?? this.languages,
      types: types ?? this.types,
      genres: genres ?? this.genres,
      minRating: minRating,
      minYear: minYear,
    );
  }

  bool matches(MediaItem item) {
    if (languages.isNotEmpty && !languages.contains(item.language)) {
      return false;
    }
    if (types.isNotEmpty && !types.contains(item.type)) return false;
    if (genres.isNotEmpty &&
        !genres.any((g) => genreMatches(g, item.genres))) {
      return false;
    }
    if (minRating != null && item.rating < minRating!) return false;
    if (minYear != null && item.year < minYear!) return false;
    return true;
  }
}

abstract class MediaRepository {
  /// Short label for the profile screen, e.g. "TMDB" or "Offline demo".
  String get sourceLabel;

  /// Titles matching [filters]. Ranking happens later, on device.
  Future<List<MediaItem>> discover(DiscoverFilters filters, {int page = 1});

  /// The same title enriched with cast, keywords and runtime when available.
  Future<MediaItem> details(MediaItem item);

  /// A fresh copy of [item] read from this source now, or null when the title
  /// did not come from this source. Throws [MediaGoneException] when the
  /// source no longer has the title, and another exception when the source
  /// cannot be reached.
  Future<MediaItem?> refreshed(MediaItem item);

  /// Where [item] can be watched in [country] (a two-letter code such as
  /// "IN"). An empty list means it was looked up and is not on any service
  /// there; null means this source cannot say. Throws when the source cannot
  /// be reached. Only ever called for one title the user has opened.
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  });
}

/// The catalogue no longer has a title it once supplied.
class MediaGoneException implements Exception {
  const MediaGoneException();
}

/// Fully offline catalogue backed by [MockMediaData].
class MockMediaRepository implements MediaRepository {
  const MockMediaRepository();

  @override
  String get sourceLabel => 'Offline demo catalogue';

  @override
  Future<List<MediaItem>> discover(
    DiscoverFilters filters, {
    int page = 1,
  }) async {
    if (page > 1) return const [];
    return MockMediaData.items.where(filters.matches).toList();
  }

  @override
  Future<MediaItem> details(MediaItem item) async => item;

  @override
  Future<MediaItem?> refreshed(MediaItem item) async => null;

  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) async =>
      null;
}
