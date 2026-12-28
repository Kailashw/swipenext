/// Genres offered in the Books deck filter: display name → the subject name
/// the catalogue proxy accepts.
const Map<String, String> kBookSubjects = {
  'Fiction': 'fiction',
  'Fantasy': 'fantasy',
  'Sci-Fi': 'science_fiction',
  'Mystery': 'mystery',
  'Thriller': 'thriller',
  'Romance': 'romance',
  'Historical': 'historical_fiction',
  'Horror': 'horror',
  'Biography': 'biography',
  'History': 'history',
  'Science': 'science',
  'Self-Help': 'self_help',
  'Business': 'business',
  'Poetry': 'poetry',
  'Young Adult': 'young_adult',
};

List<String> get kBookGenres => kBookSubjects.keys.toList(growable: false);

/// Genres shown when none is picked: a mix of fiction and non-fiction, kept
/// short because each one is a request of its own.
const List<String> kDefaultBookGenres = ['Fiction', 'Biography', 'History'];

/// Display name → ISO 639-2 code, as Open Library lists a book's languages.
const Map<String, String> kBookLanguageCodes = {
  'English': 'eng',
  'Hindi': 'hin',
  'Malayalam': 'mal',
  'Tamil': 'tam',
  'Telugu': 'tel',
  'Kannada': 'kan',
  'Bengali': 'ben',
  'Arabic': 'ara',
  'Korean': 'kor',
  'Japanese': 'jpn',
  'Spanish': 'spa',
  'French': 'fre',
  'Tagalog': 'tgl',
  'German': 'ger',
  'Italian': 'ita',
  'Portuguese': 'por',
  'Mandarin': 'chi',
  'Turkish': 'tur',
  'Russian': 'rus',
  'Thai': 'tha',
  'Indonesian': 'ind',
  'Persian': 'per',
  'Urdu': 'urd',
  'Marathi': 'mar',
  'Punjabi': 'pan',
  'Gujarati': 'guj',
  'Swedish': 'swe',
  'Danish': 'dan',
  'Polish': 'pol',
};

bool _isOrStartsWith(String subject, String word) =>
    subject == word ||
    subject.startsWith('$word,') ||
    subject.startsWith('$word ');

/// Whether a lower-cased Open Library subject belongs to [genre].
///
/// Open Library subjects are free text typed by librarians and readers
/// ("Fiction, fantasy, general", "Detective and mystery stories"), so this
/// looks for the telling words. The broad words need care: "fiction" is in
/// "science fiction", and "history" is in "fiction, historical".
bool _subjectIs(String genre, String subject) => switch (genre) {
  'Fiction' =>
    subject == 'fiction' ||
        subject == 'literary fiction' ||
        subject == 'general fiction' ||
        subject == 'fiction, general',
  'Fantasy' => subject.contains('fantasy'),
  'Sci-Fi' => subject.contains('science fiction'),
  'Mystery' => subject.contains('mystery') || subject.contains('detective'),
  'Thriller' => subject.contains('thriller') || subject.contains('suspense'),
  'Romance' => subject.contains('romance') || subject.contains('love stories'),
  'Historical' =>
    subject.contains('historical fiction') ||
        subject.contains('fiction, historical'),
  'Horror' => subject.contains('horror'),
  'Biography' =>
    subject.contains('biography') ||
        subject.contains('autobiograph') ||
        subject.contains('memoir'),
  'History' =>
    !subject.contains('fiction') &&
        (_isOrStartsWith(subject, 'history') || subject.endsWith(' history')),
  'Science' =>
    !subject.contains('fiction') &&
        (_isOrStartsWith(subject, 'science') || subject == 'popular science'),
  'Self-Help' =>
    subject.contains('self-help') ||
        subject.contains('self help') ||
        subject.contains('personal growth'),
  'Business' => subject.contains('business'),
  'Poetry' => subject.contains('poetry'),
  'Young Adult' =>
    subject.contains('young adult') || subject.contains('teen fiction'),
  _ => false,
};

/// The book genres [subjects] point to, in the order of [kBookSubjects], at
/// most [limit] of them.
List<String> bookGenresFromSubjects(
  Iterable<String> subjects, {
  int limit = 4,
}) {
  final lowered = [for (final s in subjects) s.trim().toLowerCase()];
  final genres = <String>[];
  for (final genre in kBookSubjects.keys) {
    if (genres.length == limit) break;
    if (lowered.any((subject) => _subjectIs(genre, subject))) genres.add(genre);
  }
  return genres;
}
