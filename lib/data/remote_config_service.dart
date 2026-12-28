import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/safe_url.dart';

/// Build-time address of the JSON flag file:
/// `--dart-define=REMOTE_CONFIG_URL=https://.../config.json`. Not a secret.
const String kRemoteConfigUrl = String.fromEnvironment('REMOTE_CONFIG_URL');

/// What the Books deck switch is until the flag file says otherwise. Off in
/// every normal build; a test build turns it on with
/// `--dart-define=BOOKS_DECK=true`.
const bool kBooksDeckDefault = bool.fromEnvironment('BOOKS_DECK');

/// Which catalogue the app reads titles from.
enum DataProvider {
  /// Trakt + Fanart.tv + TVmaze.
  waterfall,

  /// TMDB, for when a commercial TMDB licence is in place.
  tmdb,

  /// The catalogue built into the app.
  mock;

  static DataProvider? tryParse(Object? value) {
    if (value is! String) return null;
    for (final provider in values) {
      if (provider.name == value) return provider;
    }
    return null;
  }
}

/// Flags an admin can change without shipping a new build.
class RemoteConfig {
  const RemoteConfig({
    this.dataProvider = DataProvider.waterfall,
    this.whereToWatchLive = false,
    this.booksEnabled = kBooksDeckDefault,
  });

  /// Used until a valid file has been fetched at least once.
  static const RemoteConfig defaults = RemoteConfig();

  final DataProvider dataProvider;

  /// Whether "Where to Watch" may call the live streaming API. When false the
  /// app only offers the search links that need no API.
  final bool whereToWatchLive;

  /// Whether the Books deck is offered. When false the app shows films and
  /// series only, exactly as it did before the Books deck existed.
  final bool booksEnabled;

  /// Reads a decoded flag file on top of [base].
  ///
  /// Returns null when [json] is not a JSON object. Inside an object each flag
  /// is checked on its own: a missing flag, a wrong type or an unknown value
  /// keeps the value from [base], so one bad field cannot change the other.
  /// Unknown keys are ignored.
  static RemoteConfig? tryParse(
    Object? json, {
    RemoteConfig base = defaults,
  }) {
    if (json is! Map) return null;
    final live = json['where_to_watch_live'];
    final books = json['books_enabled'];
    return RemoteConfig(
      booksEnabled: books is bool ? books : base.booksEnabled,
      dataProvider:
          DataProvider.tryParse(json['data_provider']) ?? base.dataProvider,
      whereToWatchLive: live is bool ? live : base.whereToWatchLive,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RemoteConfig &&
      other.dataProvider == dataProvider &&
      other.whereToWatchLive == whereToWatchLive &&
      other.booksEnabled == booksEnabled;

  @override
  int get hashCode => Object.hash(dataProvider, whereToWatchLive, booksEnabled);
}

/// Fetches the flag file and remembers the last valid one.
///
/// The file is only ever a choice between behaviours the app already has. It
/// cannot carry addresses, keys or code, so a tampered file can at worst pick
/// another built-in catalogue.
class RemoteConfigService {
  RemoteConfigService({
    required this._prefs,
    String url = kRemoteConfigUrl,
    Dio? dio,
  })  : _url = parseHttpsUrl(url),
        _dio = dio ?? Dio();

  final SharedPreferences _prefs;

  /// Null when no address was configured or it is not plain `https://`.
  final Uri? _url;
  final Dio _dio;

  static const _providerKey = 'remote_config_data_provider';
  static const _whereToWatchKey = 'remote_config_where_to_watch_live';
  static const _booksKey = 'remote_config_books_enabled';

  static const Duration timeout = Duration(seconds: 8);

  /// A real flag file is well under 1 KB.
  static const int maxBytes = 4096;

  /// The last valid config, or the defaults. Never touches the network.
  RemoteConfig get cached => RemoteConfig(
    dataProvider:
        DataProvider.tryParse(_prefs.getString(_providerKey)) ??
        RemoteConfig.defaults.dataProvider,
    whereToWatchLive:
        _prefs.getBool(_whereToWatchKey) ??
        RemoteConfig.defaults.whereToWatchLive,
    booksEnabled:
        _prefs.getBool(_booksKey) ?? RemoteConfig.defaults.booksEnabled,
  );

  /// Fetches the file once and returns the config to use. Any problem (no
  /// address, offline, timeout, redirect, non-200, oversized or malformed
  /// body) returns [cached] unchanged; this never throws.
  Future<RemoteConfig> refresh() async {
    final current = cached;
    final url = _url;
    if (url == null) return current;

    try {
      final response = await _dio.getUri<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          // A redirect could lead off https or to another host.
          followRedirects: false,
          validateStatus: (status) => status == 200,
          sendTimeout: timeout,
          receiveTimeout: timeout,
          headers: const {'Accept': 'application/json'},
        ),
      ).timeout(timeout);

      final body = response.data;
      if (body == null || utf8.encode(body).length > maxBytes) return current;

      final parsed = RemoteConfig.tryParse(jsonDecode(body), base: current);
      if (parsed == null) return current;

      await _prefs.setString(_providerKey, parsed.dataProvider.name);
      await _prefs.setBool(_whereToWatchKey, parsed.whereToWatchLive);
      await _prefs.setBool(_booksKey, parsed.booksEnabled);
      return parsed;
    } catch (_) {
      // Deliberately silent: nothing about the request is logged.
      return current;
    }
  }
}
