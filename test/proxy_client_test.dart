import 'dart:convert';
import 'dart:typed_data';

import 'package:cineswipe/data/media_repository.dart';
import 'package:cineswipe/data/models/models.dart';
import 'package:cineswipe/data/tmdb_media_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Recorder implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromBytes(
      utf8.encode('{"results":[]}'),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const proxy = 'https://cineswipe-proxy.example.workers.dev';

  test('through the proxy no key leaves the app', () async {
    final recorder = _Recorder();
    final repo = TmdbMediaRepository.viaProxy(
      '$proxy/tmdb',
      dio: Dio(BaseOptions(baseUrl: '$proxy/tmdb'))
        ..httpClientAdapter = recorder,
    );

    await repo.discover(
      const DiscoverFilters(
        languages: ['English'],
        types: [MediaType.movie, MediaType.webSeries],
        genres: ['Drama'],
        minRating: 7,
        minYear: 2015,
      ),
      page: 2,
    );
    await repo.refreshed(
      const MediaItem(
        id: 'tmdb_movie_27205',
        title: 'Inception',
        year: 2010,
        language: 'English',
        type: MediaType.movie,
        genres: [],
        rating: 8,
        runtimeOrEpisodes: '',
        overview: '',
        posterUrl: '',
      ),
    );

    expect(recorder.requests, hasLength(3));
    for (final request in recorder.requests) {
      expect(request.uri.toString(), startsWith('$proxy/tmdb/'));
      expect(request.uri.queryParameters.containsKey('api_key'), isFalse);
      expect(request.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')));
    }
    expect(
      recorder.requests.map((r) => r.uri.path).toSet(),
      {'/tmdb/discover/movie', '/tmdb/discover/tv', '/tmdb/movie/27205'},
    );
  });

  test('direct TMDB access still sends the key', () async {
    final recorder = _Recorder();
    final repo = TmdbMediaRepository(
      apiKey: 'dev-key',
      dio: Dio(BaseOptions(baseUrl: 'https://api.themoviedb.org/3'))
        ..httpClientAdapter = recorder,
    );
    await repo.discover(const DiscoverFilters(types: [MediaType.movie]));
    expect(recorder.requests.single.uri.queryParameters['api_key'], 'dev-key');
  });

  group('choosing the catalogue source', () {
    test('the proxy wins over a key', () {
      final repo = createMediaRepository(
        apiKey: 'dev-key',
        proxyBaseUrl: '$proxy/',
      );
      expect(repo, isA<FallbackMediaRepository>());
      final primary = (repo as FallbackMediaRepository).primary;
      expect((primary as TmdbMediaRepository).apiKey, isEmpty);
    });

    test('an unsafe proxy address is ignored', () {
      for (final bad in [
        'http://cineswipe-proxy.example.workers.dev',
        'ftp://x.example',
        'https://user:pw@x.example',
        'https://x.example/?next=1',
        'not a url',
      ]) {
        final withKey = createMediaRepository(apiKey: 'k', proxyBaseUrl: bad);
        expect(
          ((withKey as FallbackMediaRepository).primary as TmdbMediaRepository)
              .apiKey,
          'k',
          reason: bad,
        );
        expect(
          createMediaRepository(apiKey: '', proxyBaseUrl: bad),
          isA<MockMediaRepository>(),
          reason: bad,
        );
      }
    });

    test('with neither, the demo catalogue is used', () {
      expect(
        createMediaRepository(apiKey: '', proxyBaseUrl: ''),
        isA<MockMediaRepository>(),
      );
    });
  });
}
