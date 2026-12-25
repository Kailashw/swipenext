/// Genres offered in onboarding and in the Discover filter bar.
const List<String> kGenres = [
  'Drama',
  'Action',
  'Thriller',
  'Comedy',
  'Rom-Com',
  'Sci-Fi',
  'Horror',
  'Mystery',
  'Crime',
  'Fantasy',
  'Animation',
  'Biography',
];

/// Whether a title tagged with [itemGenres] satisfies the picked [genre].
/// "Rom-Com" also accepts titles tagged "Romance".
bool genreMatches(String genre, List<String> itemGenres) {
  if (itemGenres.contains(genre)) return true;
  if (genre == 'Rom-Com') return itemGenres.contains('Romance');
  if (genre == 'Biography') return itemGenres.contains('History');
  return false;
}
