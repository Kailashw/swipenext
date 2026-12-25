enum MediaType { movie, webSeries, documentary, anime }

extension MediaTypeX on MediaType {
  /// Singular label used on cards and in "why shown" pills.
  String get label => switch (this) {
        MediaType.movie => 'Movie',
        MediaType.webSeries => 'Web Series',
        MediaType.documentary => 'Documentary',
        MediaType.anime => 'Anime',
      };

  /// Plural label used in pickers and filters.
  String get pluralLabel => switch (this) {
        MediaType.movie => 'Movies',
        MediaType.webSeries => 'Web Series',
        MediaType.documentary => 'Documentaries',
        MediaType.anime => 'Anime',
      };

  static MediaType fromName(String? name) => MediaType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => MediaType.movie,
      );
}
