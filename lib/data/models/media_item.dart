import 'media_type.dart';

class MediaItem {
  const MediaItem({
    required this.id,
    required this.title,
    required this.year,
    required this.language,
    required this.type,
    required this.genres,
    required this.rating,
    required this.runtimeOrEpisodes,
    required this.overview,
    required this.posterUrl,
    this.cast = const [],
    this.keywords = const [],
    this.traktId,
    this.imdbId,
    this.tmdbId,
    this.tvdbId,
    this.ratingSourceLabel,
  });

  final String id;
  final String title;
  final int year;

  /// Display name of the original language, e.g. "Korean".
  final String language;
  final MediaType type;
  final List<String> genres;
  final double rating;
  final String runtimeOrEpisodes;
  final String overview;

  /// Empty when no poster is available; the UI then draws a gradient fallback.
  final String posterUrl;
  final List<String> cast;
  final List<String> keywords;

  // Ids of the same title in other catalogues. A saved or watched title keeps
  // them, so it is still recognised after the catalogue source is switched.
  final int? traktId;

  /// For example "tt1375666".
  final String? imdbId;
  final int? tmdbId;
  final int? tvdbId;

  /// Where [rating] comes from, for example "TMDB" or "Trakt • TVmaze".
  final String? ratingSourceLabel;

  /// True when [other] is the same title, by [id] or by any shared external
  /// id. TMDB and TVDB number movies and series separately, so those two only
  /// count when both are movies or both are series.
  bool isSameTitleAs(MediaItem other) {
    if (id == other.id) return true;
    if (imdbId != null && imdbId == other.imdbId) return true;
    if (_isSeries != other._isSeries) return false;
    if (traktId != null && traktId == other.traktId) return true;
    if (tmdbId != null && tmdbId == other.tmdbId) return true;
    if (tvdbId != null && tvdbId == other.tvdbId) return true;
    return false;
  }

  bool get _isSeries => type == MediaType.webSeries || type == MediaType.anime;

  String? get primaryGenre => genres.isEmpty ? null : genres.first;

  MediaItem copyWith({
    String? runtimeOrEpisodes,
    String? overview,
    List<String>? genres,
    List<String>? cast,
    List<String>? keywords,
    String? posterUrl,
    double? rating,
    int? traktId,
    String? imdbId,
    int? tmdbId,
    int? tvdbId,
    String? ratingSourceLabel,
  }) {
    return MediaItem(
      id: id,
      title: title,
      year: year,
      language: language,
      type: type,
      genres: genres ?? this.genres,
      rating: rating ?? this.rating,
      runtimeOrEpisodes: runtimeOrEpisodes ?? this.runtimeOrEpisodes,
      overview: overview ?? this.overview,
      posterUrl: posterUrl ?? this.posterUrl,
      cast: cast ?? this.cast,
      keywords: keywords ?? this.keywords,
      traktId: traktId ?? this.traktId,
      imdbId: imdbId ?? this.imdbId,
      tmdbId: tmdbId ?? this.tmdbId,
      tvdbId: tvdbId ?? this.tvdbId,
      ratingSourceLabel: ratingSourceLabel ?? this.ratingSourceLabel,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'year': year,
        'language': language,
        'type': type.name,
        'genres': genres,
        'rating': rating,
        'runtimeOrEpisodes': runtimeOrEpisodes,
        'overview': overview,
        'posterUrl': posterUrl,
        'cast': cast,
        'keywords': keywords,
        if (traktId != null) 'traktId': traktId,
        if (imdbId != null) 'imdbId': imdbId,
        if (tmdbId != null) 'tmdbId': tmdbId,
        if (tvdbId != null) 'tvdbId': tvdbId,
        if (ratingSourceLabel != null) 'ratingSourceLabel': ratingSourceLabel,
      };

  /// The TMDB number inside ids this app built as `tmdb_movie_27205` or
  /// `tmdb_tv_1399`, so titles saved before [tmdbId] existed still carry it.
  static int? tmdbIdFromLegacyId(String id) {
    final match = RegExp(r'^tmdb_(?:movie|tv)_(\d{1,10})$').firstMatch(id);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static final RegExp _imdbIdPattern = RegExp(r'^tt\d{5,10}$');

  /// [value] when it looks like an IMDb id, otherwise null.
  static String? cleanImdbId(Object? value) {
    final text = value?.toString().trim() ?? '';
    return _imdbIdPattern.hasMatch(text) ? text : null;
  }

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    List<String> strings(Object? value) =>
        value is List ? value.map((e) => e.toString()).toList() : const [];

    int? positiveInt(Object? value) {
      final number = value is num ? value.toInt() : int.tryParse('$value');
      return (number != null && number > 0) ? number : null;
    }

    final id = json['id']?.toString() ?? '';
    final ratingSource = json['ratingSourceLabel']?.toString().trim();

    return MediaItem(
      id: id,
      title: json['title']?.toString() ?? 'Untitled',
      year: (json['year'] as num?)?.toInt() ?? 0,
      language: json['language']?.toString() ?? 'Unknown',
      type: MediaTypeX.fromName(json['type']?.toString()),
      genres: strings(json['genres']),
      rating: (json['rating'] as num?)?.toDouble() ?? 0,
      runtimeOrEpisodes: json['runtimeOrEpisodes']?.toString() ?? '',
      overview: json['overview']?.toString() ?? '',
      posterUrl: json['posterUrl']?.toString() ?? '',
      cast: strings(json['cast']),
      keywords: strings(json['keywords']),
      traktId: positiveInt(json['traktId']),
      imdbId: cleanImdbId(json['imdbId']),
      tmdbId: positiveInt(json['tmdbId']) ?? tmdbIdFromLegacyId(id),
      tvdbId: positiveInt(json['tvdbId']),
      ratingSourceLabel: (ratingSource == null || ratingSource.isEmpty)
          ? null
          : ratingSource,
    );
  }

  @override
  bool operator ==(Object other) => other is MediaItem && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
