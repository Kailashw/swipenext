import '../core/genres.dart';
import 'models/models.dart';

/// A title ready to be shown in the swipe deck.
class DeckCard {
  const DeckCard({
    required this.item,
    required this.score,
    required this.reason,
    this.skippedEarlier = false,
  });

  final MediaItem item;
  final double score;

  /// "Why shown" pill text.
  final String reason;

  /// True when the title was snoozed before and the snooze has run out.
  final bool skippedEarlier;
}

/// Deterministic, on-device ranking of unswiped titles.
///
/// Signals taken from swipe history:
///  * `+3` per genre / language / type shared with a `loved` or `saved` title
///  * `+1` per genre / language / type shared with an unrated `watched` title
///  * `-2` when the primary genre matches a `notInterested` title's
///  * `0` for `snoozed` titles and for titles rated `meh` or `disliked`
///
/// Onboarding picks add a small cold-start boost, and the public rating breaks
/// ties, so the order is stable for the same inputs.
class RecommendationEngine {
  const RecommendationEngine();

  static const double lovedWeight = 3;
  static const double watchedWeight = 1;
  static const double notInterestedWeight = -2;

  List<DeckCard> rank({
    required List<MediaItem> candidates,
    required List<LibraryEntry> history,
    required UserPreferences prefs,
    required DateTime now,
  }) {
    final profile = _TasteProfile.from(history);
    final byId = {for (final entry in history) entry.record.mediaId: entry};
    final likedGenres = profile.likedGenres;

    final cards = <DeckCard>[];
    for (final item in candidates) {
      final record = byId[item.id]?.record;
      var skippedEarlier = false;
      if (record != null) {
        // Anything already swiped stays out, except a snooze that has expired.
        if (record.action != SwipeAction.snoozed) continue;
        if (record.isSnoozeActive(now)) continue;
        skippedEarlier = true;
      }
      cards.add(
        DeckCard(
          item: item,
          score: _score(item, profile: profile, prefs: prefs),
          reason: buildMatchReason(item, prefs, likedGenres),
          skippedEarlier: skippedEarlier,
        ),
      );
    }

    cards.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byRating = b.item.rating.compareTo(a.item.rating);
      if (byRating != 0) return byRating;
      return a.item.title.compareTo(b.item.title);
    });
    return cards;
  }

  /// Score of one title against the taste profile and onboarding picks.
  double _score(
    MediaItem item, {
    required _TasteProfile profile,
    required UserPreferences prefs,
  }) {
    var total = 0.0;

    for (final genre in item.genres) {
      total += profile.genres[genre] ?? 0;
    }
    total += profile.languages[item.language] ?? 0;
    total += profile.types[item.type] ?? 0;

    final primary = item.primaryGenre;
    if (primary != null) {
      total += (profile.rejectedPrimaryGenres[primary] ?? 0) *
          notInterestedWeight;
    }

    // Cold-start boost from onboarding, so the first deck already feels chosen.
    total += prefs.genres.where((g) => genreMatches(g, item.genres)).length * 2;
    if (prefs.languages.contains(item.language)) total += 2;
    if (prefs.types.contains(item.type)) total += 1;

    // Small tie-breaker that can never outweigh a real signal.
    total += item.rating / 100;
    return total;
  }

  /// Genres the user has shown they like, strongest first.
  List<String> likedGenres(List<LibraryEntry> history) =>
      _TasteProfile.from(history).likedGenres;
}

class _TasteProfile {
  _TasteProfile._();

  final Map<String, double> genres = {};
  final Map<String, double> languages = {};
  final Map<MediaType, double> types = {};

  /// Primary genre → number of `notInterested` titles that led with it.
  final Map<String, int> rejectedPrimaryGenres = {};

  factory _TasteProfile.from(List<LibraryEntry> history) {
    final profile = _TasteProfile._();
    for (final entry in history) {
      final record = entry.record;
      final item = entry.item;
      switch (record.action) {
        case SwipeAction.saved:
          profile._add(item, RecommendationEngine.lovedWeight);
        case SwipeAction.watched:
          if (record.quickRating == QuickRating.loved) {
            profile._add(item, RecommendationEngine.lovedWeight);
          } else if (record.quickRating == null) {
            profile._add(item, RecommendationEngine.watchedWeight);
          }
        case SwipeAction.notInterested:
          final primary = item.primaryGenre;
          if (primary != null) {
            profile.rejectedPrimaryGenres
                .update(primary, (n) => n + 1, ifAbsent: () => 1);
          }
        case SwipeAction.snoozed:
          break;
      }
    }
    return profile;
  }

  void _add(MediaItem item, double weight) {
    for (final genre in item.genres) {
      genres.update(genre, (v) => v + weight, ifAbsent: () => weight);
    }
    languages.update(item.language, (v) => v + weight, ifAbsent: () => weight);
    types.update(item.type, (v) => v + weight, ifAbsent: () => weight);
  }

  List<String> get likedGenres {
    final entries = genres.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) {
        final byWeight = b.value.compareTo(a.value);
        return byWeight != 0 ? byWeight : a.key.compareTo(b.key);
      });
    return entries.map((e) => e.key).toList();
  }
}

/// Short "why shown" text for a card, e.g. `Web Series • Thriller & Mystery •
/// Korean`, `Movie • Drama • Malayalam` or `Documentary • Top English pick`.
String buildMatchReason(
  MediaItem item,
  UserPreferences prefs,
  List<String> likedGenres,
) {
  final typeLabel = item.type.label;

  // Genres of this title the user cares about: learned taste first, then
  // onboarding picks. A genre that only repeats the type is not worth showing.
  final wanted = <String>[...likedGenres, ...prefs.genres];
  final matched = <String>[];
  for (final genre in wanted) {
    if (matched.length == 2) break;
    final hit = item.genres.firstWhere(
      (g) => g == genre || genreMatches(genre, [g]),
      orElse: () => '',
    );
    if (hit.isEmpty || hit == typeLabel || matched.contains(hit)) continue;
    matched.add(hit);
  }

  if (matched.isNotEmpty) {
    return '$typeLabel • ${matched.join(' & ')} • ${item.language}';
  }

  if (prefs.languages.contains(item.language) || item.rating >= 8.5) {
    return '$typeLabel • Top ${item.language} pick';
  }

  final fallbackGenre = item.genres.firstWhere(
    (g) => g != typeLabel,
    orElse: () => '',
  );
  return fallbackGenre.isEmpty
      ? '$typeLabel • ${item.language}'
      : '$typeLabel • $fallbackGenre • ${item.language}';
}
