import 'dart:convert';
import 'dart:typed_data';

import 'package:swipenext/data/remote_config_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers every request with a fixed response and records what was asked.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.status = 200, this.headers = const {}});

  final String body;
  final int status;
  final Map<String, List<String>> headers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromBytes(
      utf8.encode(body),
      status,
      headers: headers,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const url = 'https://example.com/config.json';

  Future<(RemoteConfigService, _FakeAdapter, SharedPreferences)> service(
    String body, {
    int status = 200,
    String configUrl = url,
    Map<String, List<String>> headers = const {},
    Map<String, Object> stored = const {},
  }) async {
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    final adapter = _FakeAdapter(body, status: status, headers: headers);
    final dio = Dio()..httpClientAdapter = adapter;
    return (
      RemoteConfigService(prefs: prefs, url: configUrl, dio: dio),
      adapter,
      prefs,
    );
  }

  group('RemoteConfig.tryParse', () {
    test('reads both flags', () {
      final config = RemoteConfig.tryParse({
        'data_provider': 'tmdb',
        'where_to_watch_live': true,
      });
      expect(config!.dataProvider, DataProvider.tmdb);
      expect(config.whereToWatchLive, isTrue);
    });

    test('defaults to waterfall with live lookups off', () {
      final config = RemoteConfig.tryParse(<String, dynamic>{});
      expect(config, RemoteConfig.defaults);
      expect(config!.dataProvider, DataProvider.waterfall);
      expect(config.whereToWatchLive, isFalse);
    });

    test('an unknown provider or wrong type keeps the previous value', () {
      const base = RemoteConfig(
        dataProvider: DataProvider.tmdb,
        whereToWatchLive: true,
      );
      for (final bad in [
        {'data_provider': 'TMDB'},
        {'data_provider': 'https://evil.example/'},
        {'data_provider': 7},
        {'data_provider': null},
        {'where_to_watch_live': 'true'},
        {'where_to_watch_live': 1},
      ]) {
        expect(RemoteConfig.tryParse(bad, base: base), base, reason: '$bad');
      }
    });

    test('one bad flag does not block the other', () {
      final config = RemoteConfig.tryParse({
        'data_provider': 'nonsense',
        'where_to_watch_live': true,
      });
      expect(config!.dataProvider, DataProvider.waterfall);
      expect(config.whereToWatchLive, isTrue);
    });

    test('the Books deck is off unless the file turns it on', () {
      expect(RemoteConfig.defaults.booksEnabled, isFalse);
      expect(RemoteConfig.tryParse(<String, Object?>{})!.booksEnabled, isFalse);
      for (final bad in ['true', 1, null, <String>[]]) {
        expect(
          RemoteConfig.tryParse({'books_enabled': bad})!.booksEnabled,
          isFalse,
        );
      }
      final on = RemoteConfig.tryParse({'books_enabled': true})!;
      expect(on.booksEnabled, isTrue);
      expect(on.dataProvider, RemoteConfig.defaults.dataProvider);
      // A later file that leaves the flag out keeps what was set.
      expect(
        RemoteConfig.tryParse(<String, Object?>{}, base: on)!.booksEnabled,
        isTrue,
      );
      expect(
        RemoteConfig.tryParse({'books_enabled': false}, base: on)!.booksEnabled,
        isFalse,
      );
    });

    test('anything that is not a JSON object is rejected', () {
      expect(RemoteConfig.tryParse(null), isNull);
      expect(RemoteConfig.tryParse('waterfall'), isNull);
      expect(RemoteConfig.tryParse(['tmdb']), isNull);
    });
  });

  group('RemoteConfigService', () {
    test('fetches, applies and remembers a valid file', () async {
      final (svc, adapter, prefs) = await service(
        '{"data_provider":"tmdb","where_to_watch_live":true,"extra":"x"}',
      );
      expect(svc.cached, RemoteConfig.defaults);

      final config = await svc.refresh();

      expect(config.dataProvider, DataProvider.tmdb);
      expect(config.whereToWatchLive, isTrue);
      expect(svc.cached, config);
      expect(adapter.requests.single.followRedirects, isFalse);

      // A later service with no network still has it.
      final offline = RemoteConfigService(prefs: prefs, url: '');
      expect(offline.cached, config);
    });

    test('never fetches without an https address', () async {
      for (final bad in [
        '',
        'http://example.com/config.json',
        'ftp://example.com/config.json',
        'https://user:pass@example.com/config.json',
        'not a url',
      ]) {
        final (svc, adapter, _) = await service(
          '{"data_provider":"mock"}',
          configUrl: bad,
        );
        expect(await svc.refresh(), RemoteConfig.defaults, reason: bad);
        expect(adapter.requests, isEmpty, reason: bad);
      }
    });

    test('keeps the stored config on a bad response', () async {
      const stored = {
        'remote_config_data_provider': 'tmdb',
        'remote_config_where_to_watch_live': true,
      };
      const kept = RemoteConfig(
        dataProvider: DataProvider.tmdb,
        whereToWatchLive: true,
      );

      final cases = <String, (String, int, Map<String, List<String>>)>{
        'not json': ('<html>oops</html>', 200, const {}),
        'json array': ('["mock"]', 200, const {}),
        'server error': ('{"data_provider":"mock"}', 500, const {}),
        'not found': ('{"data_provider":"mock"}', 404, const {}),
        'redirect': (
          '{"data_provider":"mock"}',
          302,
          const {
            'location': ['http://evil.example/config.json'],
          },
        ),
        'oversized': (
          '{"data_provider":"mock","pad":"${'x' * 5000}"}',
          200,
          const {},
        ),
      };

      for (final MapEntry(key: name, value: (body, status, headers))
          in cases.entries) {
        final (svc, adapter, _) = await service(
          body,
          status: status,
          headers: headers,
          stored: stored,
        );
        expect(await svc.refresh(), kept, reason: name);
        expect(svc.cached, kept, reason: name);
        // A redirect is not followed: exactly one request was made.
        expect(adapter.requests, hasLength(1), reason: name);
      }
    });

    test('a corrupted stored value falls back to the default', () async {
      final (svc, _, _) = await service(
        '{}',
        stored: {'remote_config_data_provider': 'something-else'},
      );
      expect(svc.cached.dataProvider, DataProvider.waterfall);
    });
  });
}
