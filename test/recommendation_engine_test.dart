import 'package:cineswipe/data/models/models.dart';
import 'package:cineswipe/data/recommendation_engine.dart';
import 'package:flutter_test/flutter_test.dart';

MediaItem _item(
  String id, {
  List<String> genres = const ['Drama'],
  String language = 'English',
  MediaType type = MediaType.movie,
  double rating = 7,
}) {
  return MediaItem(
    id: id,
    title: id,
    year: 2020,
    language: language,
    type: type,
    genres: genres,
    rating: rating,
    runtimeOrEpisodes: '2h',
    overview: '',
    posterUrl: '',
  );
}

LibraryEntry _entry(
  MediaItem item,
  SwipeAction action, {
  QuickRating? rating,
  DateTime? snoozedUntil,
}) {
  return LibraryEntry(
    item: item,
    record: SwipeRecord(
      mediaId: item.id,
      action: action,
      quickRating: rating,
      timestamp: DateTime(2026, 1, 1),
      snoozedUntil: snoozedUntil,
    ),
  );
}

void main() {
  const engine = RecommendationEngine();
  const prefs = UserPreferences();
  final now = DateTime(2026, 6, 1);

  List<String> rankIds(List<MediaItem> candidates, List<LibraryEntry> history) =>
      engine
          .rank(candidates: candidates, history: history, prefs: prefs, now: now)
          .map((card) => card.item.id)
          .toList();

  test('swiped titles are left out of the deck', () {
    final a = _item('a');
    final b = _item('b');
    final c = _item('c');
    final d = _item('d');

    final ids = rankIds(
      [a, b, c, d],
      [
        _entry(a, SwipeAction.watched),
        _entry(b, SwipeAction.notInterested),
        _entry(c, SwipeAction.saved),
      ],
    );

    expect(ids, ['d']);
  });

  test('a snoozed title returns only after the snooze ends', () {
    final a = _item('a');

    final active = engine.rank(
      candidates: [a],
      history: [
        _entry(a, SwipeAction.snoozed,
            snoozedUntil: now.add(const Duration(days: 1))),
      ],
      prefs: prefs,
      now: now,
    );
    expect(active, isEmpty);

    final expired = engine.rank(
      candidates: [a],
      history: [
        _entry(a, SwipeAction.snoozed,
            snoozedUntil: now.subtract(const Duration(days: 1))),
      ],
      prefs: prefs,
      now: now,
    );
    expect(expired.single.skippedEarlier, isTrue);
  });

  test('loved and saved titles weigh +3, unrated watched +1', () {
    final lovedSeed = _item('seed-loved', genres: ['Thriller'], language: 'X');
    final watchedSeed = _item('seed-watched', genres: ['Comedy'], language: 'Y');

    final thriller = _item('thriller', genres: ['Thriller'], language: 'Z');
    final comedy = _item('comedy', genres: ['Comedy'], language: 'Z');
    final neutral = _item('neutral', genres: ['Fantasy'], language: 'Z');

    final cards = engine.rank(
      candidates: [neutral, comedy, thriller],
      history: [
        _entry(lovedSeed, SwipeAction.watched, rating: QuickRating.loved),
        _entry(watchedSeed, SwipeAction.watched),
      ],
      prefs: prefs,
      now: now,
    );

    expect(cards.map((c) => c.item.id), ['thriller', 'comedy', 'neutral']);
    // All three share the "movie" type with both seeds: +3 and +1.
    // Genre adds +3 for thriller and +1 for comedy on top of that.
    final byId = {for (final c in cards) c.item.id: c.score};
    expect(byId['thriller']! - byId['neutral']!, closeTo(3, 0.001));
    expect(byId['comedy']! - byId['neutral']!, closeTo(1, 0.001));
  });

  test('a rejected primary genre costs 2 points', () {
    final rejected = _item('seed', genres: ['Horror', 'Drama']);
    final horrorFirst = _item('horror-first', genres: ['Horror']);
    final horrorSecond = _item('horror-second', genres: ['Mystery', 'Horror']);

    final cards = engine.rank(
      candidates: [horrorFirst, horrorSecond],
      history: [_entry(rejected, SwipeAction.notInterested)],
      prefs: prefs,
      now: now,
    );

    final byId = {for (final c in cards) c.item.id: c.score};
    expect(byId['horror-second']! - byId['horror-first']!, closeTo(2, 0.001));
    expect(cards.first.item.id, 'horror-second');
  });

  test('snoozed titles do not change any score', () {
    final seed = _item('seed', genres: ['Crime'], language: 'Korean');
    final candidate = _item('candidate', genres: ['Crime'], language: 'Korean');

    double scoreWith(List<LibraryEntry> history) => engine
        .rank(candidates: [candidate], history: history, prefs: prefs, now: now)
        .single
        .score;

    expect(
      scoreWith([
        _entry(seed, SwipeAction.snoozed,
            snoozedUntil: now.add(const Duration(days: 21))),
      ]),
      scoreWith(const []),
    );
  });

  group('buildMatchReason', () {
    test('names the type, matched genres and language', () {
      final item = _item(
        'x',
        genres: ['Thriller', 'Mystery', 'Drama'],
        language: 'Korean',
        type: MediaType.webSeries,
      );
      expect(
        buildMatchReason(item, prefs, ['Thriller', 'Mystery']),
        'Web Series • Thriller & Mystery • Korean',
      );
    });

    test('uses onboarding genres when nothing is learned yet', () {
      final item = _item('x', genres: ['Drama'], language: 'Malayalam');
      expect(
        buildMatchReason(item, const UserPreferences(genres: ['Drama']), []),
        'Movie • Drama • Malayalam',
      );
    });

    test('falls back to a top-language pick', () {
      final item = _item(
        'x',
        genres: ['Documentary', 'Nature'],
        type: MediaType.documentary,
      );
      expect(
        buildMatchReason(
          item,
          const UserPreferences(languages: ['English']),
          [],
        ),
        'Documentary • Top English pick',
      );
    });
  });
}
