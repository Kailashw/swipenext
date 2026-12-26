import 'package:cineswipe/core/providers.dart';
import 'package:cineswipe/data/models/models.dart';
import 'package:cineswipe/data/tonight_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

MediaItem _item(int n, {double rating = 7.5, int year = 2020}) => MediaItem(
      id: 'tmdb_movie_$n',
      title: 'Title $n',
      year: year,
      language: 'English',
      type: MediaType.movie,
      genres: const [],
      rating: rating,
      runtimeOrEpisodes: '',
      overview: '',
      posterUrl: 'https://image.tmdb.org/t/p/w500/$n.jpg',
    );

void main() {
  group('home screen widget picks', () {
    test('takes the newest titles, a week at most', () {
      final picks = TonightWidget.picksFor(
        [for (var i = 1; i <= 12; i++) _item(i)],
        signedIn: true,
      );
      expect(picks, hasLength(TonightWidget.maxPicks));
      expect(picks.first.title, 'Title 1');
      expect(picks.first.meta, '2020 • Movie • ★ 7.5');
    });

    test('leaves out a missing year or rating', () {
      final picks = TonightWidget.picksFor(
        [_item(1, rating: 0, year: 0)],
        signedIn: true,
      );
      expect(picks.single.meta, 'Movie');
    });

    test('shows nothing when signed out or the watchlist is empty', () {
      expect(TonightWidget.picksFor([_item(1)], signedIn: false), isEmpty);
      expect(TonightWidget.picksFor(const [], signedIn: true), isEmpty);
    });
  });

  group('a shared list waiting to be imported', () {
    test('is kept until taken, and bad links are ignored', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final pending = container.read(pendingSharedListProvider.notifier);

      expect(pending.offer(Uri.parse('https://evil.example/#v=1&i=m01')), isFalse);
      expect(pending.offer(null), isFalse);
      expect(container.read(pendingSharedListProvider), isNull);

      expect(
        pending.offer(Uri.parse('cineswipe://list?v=1&i=m027205.t11399')),
        isTrue,
      );
      expect(container.read(pendingSharedListProvider), hasLength(2));

      // A bad link arriving later does not wipe a good one that is waiting.
      expect(pending.offer(Uri.parse('cineswipe://list?v=9')), isFalse);
      expect(container.read(pendingSharedListProvider), hasLength(2));

      expect(pending.take(), hasLength(2));
      expect(pending.take(), isNull);
    });
  });
}
