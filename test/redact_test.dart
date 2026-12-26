import 'package:cineswipe/core/redact.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const key = '0123456789abcdef0123456789abcdef';

  test('a failed TMDB request loses its key', () {
    final error = DioException(
      requestOptions: RequestOptions(
        baseUrl: 'https://api.themoviedb.org/3',
        path: '/movie/27205',
        queryParameters: {'api_key': key, 'append_to_response': 'credits'},
      ),
      message: 'The connection errored: Failed host lookup '
          'https://api.themoviedb.org/3/movie/27205?api_key=$key&append_to_response=credits',
      type: DioExceptionType.connectionError,
    );

    final redacted = redactError(error);
    expect(redacted.toString(), isNot(contains(key)));
    expect(redacted.toString(), contains('api_key=REDACTED'));
    // What is useful for fixing the bug is still there.
    expect(redacted.type, 'DioException');
    expect(redacted.toString(), contains('/movie/27205'));
    expect(redacted.toString(), contains('append_to_response=credits'));
  });

  test('keys and tokens are removed in the forms they travel in', () {
    for (final text in [
      'GET https://x.example/a?api_key=$key',
      'GET https://x.example/a?page=2&API_KEY=$key&lang=en',
      'https://x.example/a?token=$key',
      'https://x.example/a?access_token=$key#frag',
      'client_secret=$key',
      'headers: {Authorization: Bearer $key}',
      'authorization: Basic $key',
      'X-API-Key: $key',
      'trakt-api-key: $key, trakt-api-version: 2',
      'X-RapidAPI-Key=$key',
      'cookie: $key',
    ]) {
      expect(redactSecrets(text), isNot(contains(key)), reason: text);
      expect(redactSecrets(text), contains('REDACTED'), reason: text);
    }
  });

  test('a known key is removed wherever it appears', () {
    final text = 'unexpected body {"echo":"$key"} at /3/$key/x';
    expect(redactSecrets(text), contains(key));
    expect(redactSecrets(text, known: [key]), isNot(contains(key)));
    // An unset key is an empty string and must not blank the report.
    expect(redactSecrets('plain message', known: ['', 'abc']), 'plain message');
  });

  test('ordinary errors pass through unchanged', () {
    for (final text in [
      'RangeError (index): Invalid value: Not in inclusive range 0..3: 7',
      'Null check operator used on a null value',
      'FormatException: Unexpected character (at character 1)',
      'https://api.themoviedb.org/3/discover/movie?page=3&with_genres=18',
    ]) {
      expect(redactSecrets(text), text);
    }
  });
}
