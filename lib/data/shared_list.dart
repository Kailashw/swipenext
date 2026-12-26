import 'models/models.dart';

/// One title in a shared list: which TMDB catalogue it is in (movie or TV),
/// how CineSwipe files it, and its TMDB id. Nothing else travels in a link.
class SharedTitleRef {
  const SharedTitleRef({
    required this.isTv,
    required this.type,
    required this.tmdbId,
  });

  final bool isTv;
  final MediaType type;
  final int tmdbId;

  /// The id the app uses for this title when it comes from TMDB.
  String get mediaId => 'tmdb_${isTv ? 'tv' : 'movie'}_$tmdbId';

  String get _token => '${isTv ? 't' : 'm'}${type.index}$tmdbId';

  static final RegExp _tokenPattern = RegExp(r'^([mt])([0-3])([1-9]\d{0,8})$');

  static SharedTitleRef? _tryParse(String token) {
    final match = _tokenPattern.firstMatch(token);
    if (match == null) return null;
    return SharedTitleRef(
      isTv: match.group(1) == 't',
      type: MediaType.values[int.parse(match.group(2)!)],
      tmdbId: int.parse(match.group(3)!),
    );
  }

  /// Null for a title that has no TMDB id, such as one from the built-in
  /// demo catalogue: there is nothing another phone could look it up by.
  static SharedTitleRef? of(MediaItem item) {
    final match = RegExp(r'^tmdb_(movie|tv)_([1-9]\d{0,8})$').firstMatch(
      item.id,
    );
    if (match == null) return null;
    return SharedTitleRef(
      isTv: match.group(1) == 'tv',
      type: item.type,
      tmdbId: int.parse(match.group(2)!),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SharedTitleRef && other.isTv == isTv && other.tmdbId == tmdbId;

  @override
  int get hashCode => Object.hash(isTv, tmdbId);
}

/// Turns a list of titles into a link and back. No server is involved: the
/// whole list is in the link itself.
///
/// The web form is `https://kailashw.github.io/cineswipe/list.html#v=1&i=…`.
/// The list sits after the `#`, which browsers never send to the web server.
/// That page hands over to the app with `cineswipe://list?v=1&i=…`.
abstract final class SharedList {
  /// Most titles one link carries. Keeps the QR code easy to scan.
  static const int maxTitles = 40;

  static const String _host = 'kailashw.github.io';
  static const String _path = '/cineswipe/list.html';
  static const String appScheme = 'cineswipe';
  static const String _appHost = 'list';
  static const String _version = '1';

  /// Longest link accepted. A full list is under 500 characters.
  static const int _maxLength = 1024;

  /// The titles of [items] that can be shared, in order, without repeats,
  /// cut to [maxTitles].
  static List<SharedTitleRef> refsFor(Iterable<MediaItem> items) {
    final refs = <SharedTitleRef>[];
    for (final item in items) {
      final ref = SharedTitleRef.of(item);
      if (ref == null || refs.contains(ref)) continue;
      refs.add(ref);
      if (refs.length == maxTitles) break;
    }
    return refs;
  }

  /// The link for [refs], or null when there is nothing to share.
  static Uri? linkFor(List<SharedTitleRef> refs) {
    if (refs.isEmpty) return null;
    final tokens = refs.take(maxTitles).map((r) => r._token).join('.');
    return Uri(
      scheme: 'https',
      host: _host,
      path: _path,
      fragment: 'v=$_version&i=$tokens',
    );
  }

  /// Reads a link someone opened. Returns null unless it is exactly one of
  /// the two forms above and every part of it is well formed: a link is
  /// outside input and nothing in it is trusted.
  static List<SharedTitleRef>? tryParse(Uri? uri) {
    if (uri == null || uri.toString().length > _maxLength) return null;
    if (uri.userInfo.isNotEmpty || uri.hasPort) return null;

    final String data;
    if (uri.scheme == 'https' && uri.host == _host && uri.path == _path) {
      if (uri.hasQuery) return null;
      data = uri.fragment;
    } else if (uri.scheme == appScheme && uri.host == _appHost) {
      if (uri.path.isNotEmpty && uri.path != '/') return null;
      if (uri.hasFragment) return null;
      data = uri.query;
    } else {
      return null;
    }

    final parts = data.split('&');
    if (parts.length != 2 || parts[0] != 'v=$_version') return null;
    if (!parts[1].startsWith('i=')) return null;

    final tokens = parts[1].substring(2).split('.');
    if (tokens.isEmpty || tokens.length > maxTitles) return null;
    final refs = <SharedTitleRef>[];
    for (final token in tokens) {
      final ref = SharedTitleRef._tryParse(token);
      if (ref == null) return null;
      if (!refs.contains(ref)) refs.add(ref);
    }
    return refs;
  }

  /// The message sent alongside the link. It names the titles, so it is
  /// still useful to someone who does not have the app.
  static String messageFor(List<MediaItem> items, Uri link) {
    final lines = [
      for (final item in items.take(maxTitles))
        '• ${item.title}${item.year > 0 ? ' (${item.year})' : ''}',
    ];
    return [
      'My CineSwipe watchlist:',
      ...lines,
      '',
      'Open it in CineSwipe: $link',
    ].join('\n');
  }
}
