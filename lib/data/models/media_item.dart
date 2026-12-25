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

  String? get primaryGenre => genres.isEmpty ? null : genres.first;

  MediaItem copyWith({
    String? runtimeOrEpisodes,
    String? overview,
    List<String>? genres,
    List<String>? cast,
    List<String>? keywords,
  }) {
    return MediaItem(
      id: id,
      title: title,
      year: year,
      language: language,
      type: type,
      genres: genres ?? this.genres,
      rating: rating,
      runtimeOrEpisodes: runtimeOrEpisodes ?? this.runtimeOrEpisodes,
      overview: overview ?? this.overview,
      posterUrl: posterUrl,
      cast: cast ?? this.cast,
      keywords: keywords ?? this.keywords,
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
      };

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    List<String> strings(Object? value) =>
        value is List ? value.map((e) => e.toString()).toList() : const [];

    return MediaItem(
      id: json['id']?.toString() ?? '',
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
    );
  }

  @override
  bool operator ==(Object other) => other is MediaItem && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
