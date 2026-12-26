import 'local_db.dart';
import 'media_repository.dart';
import 'models/models.dart';

/// Looks up where one title can be watched, keeping each answer on the phone
/// for a week so the same title is not asked about twice.
///
/// It is only called when someone opens a title, never while swiping.
class WhereToWatchLoader {
  WhereToWatchLoader({
    required this.repository,
    required this.db,
    required this.now,
    required String? country,
  }) : country = cleanCountry(country);

  static const Duration maxAge = Duration(days: 7);

  final MediaRepository repository;
  final LocalDb db;
  final DateTime Function() now;

  /// Two capital letters; "US" when the device does not report a country.
  final String country;

  static String cleanCountry(String? raw) {
    final code = raw?.trim().toUpperCase() ?? '';
    return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : 'US';
  }

  /// The options for [item]: an empty list when it is not on any service in
  /// [country], and null when that could not be found out (no connection, or
  /// a title from the built-in demo catalogue).
  Future<List<StreamingOption>?> load(MediaItem item) async {
    if (!item.id.startsWith('tmdb_')) return null;
    final key = '${item.id}:$country';

    try {
      final cached = await db.readWhereToWatch(key, now: now(), maxAge: maxAge);
      if (cached != null) return cached;

      final fresh = await repository.whereToWatch(item, country: country);
      if (fresh != null) await db.writeWhereToWatch(key, fresh, now: now());
      return fresh;
    } on Exception {
      return null;
    }
  }
}
