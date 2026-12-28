enum MediaType {
  movie,
  webSeries,
  documentary,
  anime,

  /// A book from the Books deck. Kept last: shared-list links store the
  /// position of the four types above.
  book,
}

extension MediaTypeX on MediaType {
  /// The types of the film and series deck, as offered in onboarding and in
  /// the Discover filter. [MediaType.book] belongs to the Books deck.
  static const List<MediaType> filmTypes = [
    MediaType.movie,
    MediaType.webSeries,
    MediaType.documentary,
    MediaType.anime,
  ];

  bool get isBook => this == MediaType.book;

  /// Singular label used on cards and in "why shown" pills.
  String get label => switch (this) {
    MediaType.movie => 'Movie',
    MediaType.webSeries => 'Web Series',
    MediaType.documentary => 'Documentary',
    MediaType.anime => 'Anime',
    MediaType.book => 'Book',
  };

  /// Plural label used in pickers and filters.
  String get pluralLabel => switch (this) {
    MediaType.movie => 'Movies',
    MediaType.webSeries => 'Web Series',
    MediaType.documentary => 'Documentaries',
    MediaType.anime => 'Anime',
    MediaType.book => 'Books',
  };

  static MediaType fromName(String? name) => MediaType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => MediaType.movie,
      );
}
