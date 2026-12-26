import 'package:cineswipe/data/models/models.dart';
import 'package:cineswipe/data/shared_list.dart';
import 'package:flutter_test/flutter_test.dart';

MediaItem _item(String id, {MediaType type = MediaType.movie, int year = 2010}) =>
    MediaItem(
      id: id,
      title: 'Title $id',
      year: year,
      language: 'English',
      type: type,
      genres: const [],
      rating: 7,
      runtimeOrEpisodes: '',
      overview: '',
      posterUrl: '',
    );

void main() {
  const base = 'https://kailashw.github.io/cineswipe/list.html';

  test('a list survives the trip through a link', () {
    final refs = SharedList.refsFor([
      _item('tmdb_movie_27205'),
      _item('tmdb_tv_1399', type: MediaType.webSeries),
      _item('tmdb_tv_95479', type: MediaType.anime),
      _item('tmdb_movie_504562', type: MediaType.documentary),
    ]);
    final link = SharedList.linkFor(refs)!;

    expect(link.toString(), '$base#v=1&i=m027205.t11399.t395479.m2504562');

    final back = SharedList.tryParse(Uri.parse(link.toString()))!;
    expect(back.map((r) => r.mediaId), [
      'tmdb_movie_27205',
      'tmdb_tv_1399',
      'tmdb_tv_95479',
      'tmdb_movie_504562',
    ]);
    expect(back.map((r) => r.type), [
      MediaType.movie,
      MediaType.webSeries,
      MediaType.anime,
      MediaType.documentary,
    ]);
  });

  test('the in-app form of the link reads the same', () {
    final refs = SharedList.tryParse(
      Uri.parse('cineswipe://list?v=1&i=m027205.t11399'),
    )!;
    expect(refs.map((r) => r.mediaId), ['tmdb_movie_27205', 'tmdb_tv_1399']);
  });

  test('titles that cannot be looked up elsewhere are left out', () {
    final refs = SharedList.refsFor([
      _item('mock_inception'),
      _item('tmdb_movie_27205'),
      _item('tmdb_movie_27205'),
      _item('tmdb_movie_0'),
      _item('trakt_movie_5'),
    ]);
    expect(refs.map((r) => r.mediaId), ['tmdb_movie_27205']);
    expect(SharedList.linkFor(const []), isNull);
    expect(SharedList.refsFor([_item('mock_a')]), isEmpty);
  });

  test('a long watchlist is cut to the limit', () {
    final refs = SharedList.refsFor([
      for (var i = 1; i <= 100; i++) _item('tmdb_movie_$i'),
    ]);
    expect(refs, hasLength(SharedList.maxTitles));
    final link = SharedList.linkFor(refs)!;
    expect(link.toString().length, lessThan(500));
    expect(SharedList.tryParse(link), hasLength(SharedList.maxTitles));
  });

  test('anything that is not exactly a list link is refused', () {
    final tooMany = [
      for (var i = 1; i <= SharedList.maxTitles + 1; i++) 'm0$i',
    ].join('.');
    for (final bad in [
      'http://kailashw.github.io/cineswipe/list.html#v=1&i=m027205',
      'https://evil.example/cineswipe/list.html#v=1&i=m027205',
      'https://kailashw.github.io.evil.example/cineswipe/list.html#v=1&i=m01',
      'https://user@kailashw.github.io/cineswipe/list.html#v=1&i=m027205',
      'https://kailashw.github.io:8443/cineswipe/list.html#v=1&i=m027205',
      'https://kailashw.github.io/cineswipe/other.html#v=1&i=m027205',
      'https://kailashw.github.io/cineswipe/list.html?x=1#v=1&i=m027205',
      '$base#v=2&i=m027205',
      '$base#i=m027205&v=1',
      '$base#v=1&i=',
      '$base#v=1&i=m027205&next=https://evil.example',
      '$base#v=1&i=m027205.',
      '$base#v=1&i=x027205',
      '$base#v=1&i=m927205',
      '$base#v=1&i=m00',
      '$base#v=1&i=m0-5',
      '$base#v=1&i=m01234567890',
      '$base#v=1&i=m0<script>',
      '$base#v=1&i=$tooMany',
      '$base#v=1&i=${'m01.' * 400}m01',
      'cineswipe://other?v=1&i=m027205',
      'cineswipe://list/extra?v=1&i=m027205',
      'cineswipe://list?v=1&i=m027205#frag',
      'intent://list?v=1&i=m027205#Intent;scheme=cineswipe;end',
      'javascript:alert(1)',
      '',
    ]) {
      expect(SharedList.tryParse(Uri.tryParse(bad)), isNull, reason: bad);
    }
    expect(SharedList.tryParse(null), isNull);
  });

  test('repeats in a link are dropped', () {
    final refs = SharedList.tryParse(Uri.parse('$base#v=1&i=m05.m05.t15'))!;
    expect(refs.map((r) => r.mediaId), ['tmdb_movie_5', 'tmdb_tv_5']);
  });

  test('the message lists titles and ends with the link', () {
    final items = [_item('tmdb_movie_1'), _item('tmdb_movie_2', year: 0)];
    final link = SharedList.linkFor(SharedList.refsFor(items))!;
    final message = SharedList.messageFor(items, link);
    expect(message, contains('• Title tmdb_movie_1 (2010)'));
    expect(message, contains('• Title tmdb_movie_2\n'));
    expect(message.trim(), endsWith(link.toString()));
  });
}
