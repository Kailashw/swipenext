import '../models/models.dart';
import '../recommendation_engine.dart';

/// Deterministic, on-device ranking for the Books deck.
///
/// It reads only what the user did with books, and ranks only books: film
/// swipes never reach it, and the film ranking never sees a book.
///
/// Signals taken from book history:
///  * `+3` per genre shared with a saved or loved book, `+1` with a book
///    marked read and left unrated
///  * twice that for another book by the same author
///  * `-2` when the first genre matches a "not interested" book's
///  * `0` for snoozed books and books rated meh or disliked
///
/// Books that score the same take turns by first genre (the best Fiction,
/// the best Biography, the best History, then the second of each, …), so a
/// reader with no history yet sees a mix and not one genre in a row. Within
/// a turn the public rating decides, so the order is stable for the same
/// inputs.
class BookRecommendationEngine {
  const BookRecommendationEngine();

  static const double lovedWeight = 3;
  static const double readWeight = 1;
  static const double authorFactor = 2;
  static const double notInterestedWeight = -2;

  List<DeckCard> rank({
    required List<MediaItem> candidates,
    required List<LibraryEntry> history,
    required DateTime now,
  }) {
    final genres = <String, double>{};
    final authors = <String, double>{};
    final rejectedGenres = <String, int>{};
    final byId = <String, SwipeRecord>{};

    for (final entry in history) {
      final book = entry.item;
      if (!book.type.isBook) continue;
      final record = entry.record;
      byId[record.mediaId] = record;

      final weight = switch (record.action) {
        SwipeAction.saved => lovedWeight,
        SwipeAction.watched => switch (record.quickRating) {
          QuickRating.loved => lovedWeight,
          null => readWeight,
          QuickRating.meh || QuickRating.disliked => 0.0,
        },
        SwipeAction.notInterested || SwipeAction.snoozed => 0.0,
      };
      if (weight > 0) {
        for (final genre in book.genres) {
          genres.update(genre, (v) => v + weight, ifAbsent: () => weight);
        }
        for (final author in book.cast) {
          authors.update(author, (v) => v + weight, ifAbsent: () => weight);
        }
      }
      final primary = book.primaryGenre;
      if (record.action == SwipeAction.notInterested && primary != null) {
        rejectedGenres.update(primary, (n) => n + 1, ifAbsent: () => 1);
      }
    }

    final likedGenres =
        (genres.entries.toList()..sort((a, b) {
              final byWeight = b.value.compareTo(a.value);
              return byWeight != 0 ? byWeight : a.key.compareTo(b.key);
            }))
            .map((e) => e.key)
            .toList();

    final cards = <DeckCard>[];
    // What the history says about each book, without the rating tie-breaker.
    final signals = <String, double>{};
    for (final book in candidates) {
      if (!book.type.isBook) continue;
      final record = byId[book.id];
      var skippedEarlier = false;
      if (record != null) {
        // Anything already swiped stays out, except a snooze that has expired.
        if (record.action != SwipeAction.snoozed) continue;
        if (record.isSnoozeActive(now)) continue;
        skippedEarlier = true;
      }

      var score = 0.0;
      for (final genre in book.genres) {
        score += genres[genre] ?? 0;
      }
      String? likedAuthor;
      for (final author in book.cast) {
        final weight = authors[author];
        if (weight == null) continue;
        score += weight * authorFactor;
        likedAuthor ??= author;
      }
      final primary = book.primaryGenre;
      if (primary != null) {
        score += (rejectedGenres[primary] ?? 0) * notInterestedWeight;
      }
      signals[book.id] = score;
      // Small tie-breaker that can never outweigh a real signal.
      score += book.rating / 100;

      cards.add(
        DeckCard(
          item: book,
          score: score,
          reason: _reason(book, likedGenres, likedAuthor),
          skippedEarlier: skippedEarlier,
        ),
      );
    }

    int byRatingThenTitle(DeckCard a, DeckCard b) {
      final byRating = b.item.rating.compareTo(a.item.rating);
      if (byRating != 0) return byRating;
      return a.item.title.compareTo(b.item.title);
    }

    // A book's turn is its place among the books with the same signal and the
    // same first genre: 0 for the best rated of them, 1 for the next, …
    cards.sort(byRatingThenTitle);
    final turns = <String, int>{};
    final seen = <String, int>{};
    for (final card in cards) {
      final group = '${signals[card.item.id]}|${card.item.primaryGenre ?? ''}';
      final turn = seen[group] ?? 0;
      turns[card.item.id] = turn;
      seen[group] = turn + 1;
    }

    cards.sort((a, b) {
      final bySignal = signals[b.item.id]!.compareTo(signals[a.item.id]!);
      if (bySignal != 0) return bySignal;
      final byTurn = turns[a.item.id]!.compareTo(turns[b.item.id]!);
      if (byTurn != 0) return byTurn;
      return byRatingThenTitle(a, b);
    });
    return cards;
  }

  /// "Why shown" text, e.g. `Book • More by Jane Austen` or
  /// `Book • Fantasy & Mystery`.
  static String _reason(
    MediaItem book,
    List<String> likedGenres,
    String? likedAuthor,
  ) {
    if (likedAuthor != null) return 'Book • More by $likedAuthor';
    final matched = [
      for (final genre in likedGenres)
        if (book.genres.contains(genre)) genre,
    ].take(2).toList();
    if (matched.isNotEmpty) return 'Book • ${matched.join(' & ')}';
    final first = book.primaryGenre;
    return first == null ? 'Book' : 'Book • $first';
  }
}
