import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'catalog_cache.dart';
import 'models/models.dart';

/// sqflite store for swipe history, the watchlist, snooze timestamps, the
/// "Where to Watch" cache and the catalogue cache.
///
/// Each row keeps a JSON snapshot of the title so the watchlist still renders
/// when the catalogue source changes or the device is offline.
class LocalDb implements CatalogCache {
  LocalDb({this._factory, this._path});

  final DatabaseFactory? _factory;
  final String? _path;
  Database? _db;

  static const String _table = 'swipes';

  Future<void> open() async {
    if (_db != null) return;
    final factory = _factory ?? databaseFactory;
    final path =
        _path ?? p.join(await factory.getDatabasesPath(), 'swipenext.db');
    _db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE $_table (
              media_id TEXT PRIMARY KEY,
              action TEXT NOT NULL,
              quick_rating TEXT,
              timestamp INTEGER NOT NULL,
              snoozed_until INTEGER,
              media_json TEXT NOT NULL,
              trakt_id INTEGER,
              imdb_id TEXT,
              tmdb_id INTEGER,
              tvdb_id INTEGER,
              media_fetched_at INTEGER
            )
          ''');
          await _createWhereToWatchCache(db);
          await _createCatalogCache(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _upgradeToV2(db);
          // Version 3 only adds a table; no existing row is touched.
          if (oldVersion < 3) await _createCatalogCache(db);
        },
      ),
    );
  }

  /// Version 2 adds the external id columns, the time each title was last
  /// read from the catalogue, and the "Where to Watch" cache. Version 3 adds
  /// the catalogue cache used by the Books deck.
  static const int schemaVersion = 3;

  static const String _catalogCacheTable = 'catalog_cache';

  static Future<void> _createCatalogCache(Database db) => db.execute('''
        CREATE TABLE IF NOT EXISTS $_catalogCacheTable (
          cache_key TEXT PRIMARY KEY,
          fetched_at INTEGER NOT NULL,
          payload_json TEXT NOT NULL
        )
      ''');

  static const String _cacheTable = 'where_to_watch_cache';

  static Future<void> _createWhereToWatchCache(Database db) => db.execute('''
        CREATE TABLE IF NOT EXISTS $_cacheTable (
          cache_key TEXT PRIMARY KEY,
          fetched_at INTEGER NOT NULL,
          options_json TEXT NOT NULL
        )
      ''');

  static Future<void> _upgradeToV2(Database db) async {
    final existing = {
      for (final column in await db.rawQuery('PRAGMA table_info($_table)'))
        column['name'] as String,
    };
    const added = {
      'trakt_id': 'INTEGER',
      'imdb_id': 'TEXT',
      'tmdb_id': 'INTEGER',
      'tvdb_id': 'INTEGER',
      'media_fetched_at': 'INTEGER',
    };
    for (final MapEntry(key: name, value: type) in added.entries) {
      // Skipped if an interrupted upgrade already added the column.
      if (existing.contains(name)) continue;
      await db.execute('ALTER TABLE $_table ADD COLUMN $name $type');
    }

    // Until now a title was only ever stored at the moment it was swiped.
    await db.execute(
      'UPDATE $_table SET media_fetched_at = timestamp '
      'WHERE media_fetched_at IS NULL',
    );

    // Rows saved from TMDB before this version carry the TMDB number only
    // inside media_id ("tmdb_movie_27205").
    final rows = await db.query(
      _table,
      columns: ['media_id'],
      where: "media_id LIKE 'tmdb\\_%' ESCAPE '\\'",
    );
    for (final row in rows) {
      final mediaId = row['media_id'] as String;
      final tmdbId = MediaItem.tmdbIdFromLegacyId(mediaId);
      if (tmdbId == null) continue;
      await db.update(
        _table,
        {'tmdb_id': tmdbId},
        where: 'media_id = ?',
        whereArgs: [mediaId],
      );
    }

    await _createWhereToWatchCache(db);
  }

  Database get _database {
    final db = _db;
    if (db == null) throw StateError('LocalDb.open() must be called first');
    return db;
  }

  /// All entries, newest first.
  Future<List<LibraryEntry>> loadAll() async {
    final rows = await _database.query(_table, orderBy: 'timestamp DESC');
    return rows.map(_fromRow).toList();
  }

  Future<void> upsert(LibraryEntry entry) async {
    final record = entry.record;
    await _database.insert(
      _table,
      {
        'media_id': record.mediaId,
        'action': record.action.name,
        'quick_rating': record.quickRating?.name,
        'timestamp': record.timestamp.millisecondsSinceEpoch,
        'snoozed_until': record.snoozedUntil?.millisecondsSinceEpoch,
        'media_json': jsonEncode(entry.item.toJson()),
        'trakt_id': entry.item.traktId,
        'imdb_id': entry.item.imdbId,
        'tmdb_id': entry.item.tmdbId,
        'tvdb_id': entry.item.tvdbId,
        'media_fetched_at': entry.snapshotTime.millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> delete(String mediaId) async {
    await _database.delete(
      _table,
      where: 'media_id = ?',
      whereArgs: [mediaId],
    );
  }

  /// Removes every snoozed row so those titles can show up again right away.
  Future<void> clearSnoozes() async {
    await _database.delete(
      _table,
      where: 'action = ?',
      whereArgs: [SwipeAction.snoozed.name],
    );
  }

  Future<void> clearAll() async {
    await _database.delete(_table);
    await _database.delete(_cacheTable);
    await _database.delete(_catalogCacheTable);
  }

  /// How long a catalogue cache row is kept before [writeCatalogCache]
  /// removes it.
  static const Duration catalogCacheRetention = Duration(days: 30);

  @override
  Future<CachedCatalogPayload?> readCatalogCache(String cacheKey) async {
    final rows = await _database.query(
      _catalogCacheTable,
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(
        rows.first['fetched_at'] as int,
      ),
      payload: rows.first['payload_json'] as String,
    );
  }

  @override
  Future<void> writeCatalogCache(
    String cacheKey,
    String payload, {
    required DateTime now,
  }) async {
    await _database.insert(_catalogCacheTable, {
      'cache_key': cacheKey,
      'fetched_at': now.millisecondsSinceEpoch,
      'payload_json': payload,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await _database.delete(
      _catalogCacheTable,
      where: 'fetched_at < ?',
      whereArgs: [now.subtract(catalogCacheRetention).millisecondsSinceEpoch],
    );
  }

  /// Cached "Where to Watch" results for [cacheKey], or null when there are
  /// none or they are older than [maxAge]. An empty list is a real answer:
  /// the title was looked up and is not available anywhere.
  Future<List<StreamingOption>?> readWhereToWatch(
    String cacheKey, {
    required DateTime now,
    Duration maxAge = const Duration(days: 7),
  }) async {
    final rows = await _database.query(
      _cacheTable,
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;

    final fetchedAt = DateTime.fromMillisecondsSinceEpoch(
      rows.first['fetched_at'] as int,
    );
    final age = now.difference(fetchedAt);
    if (age.isNegative || age > maxAge) return null;

    try {
      final decoded = jsonDecode(rows.first['options_json'] as String);
      if (decoded is! List) return null;
      return [
        for (final raw in decoded) ?StreamingOption.tryFromMap(raw),
      ];
    } on FormatException {
      return null;
    }
  }

  Future<void> writeWhereToWatch(
    String cacheKey,
    List<StreamingOption> options, {
    required DateTime now,
  }) async {
    await _database.insert(
      _cacheTable,
      {
        'cache_key': cacheKey,
        'fetched_at': now.millisecondsSinceEpoch,
        'options_json': jsonEncode([for (final o in options) o.toMap()]),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  LibraryEntry _fromRow(Map<String, Object?> row) {
    final snoozedUntil = row['snoozed_until'] as int?;
    final fetchedAt = row['media_fetched_at'] as int?;
    final media = jsonDecode(row['media_json'] as String);
    return LibraryEntry(
      record: SwipeRecord(
        mediaId: row['media_id'] as String,
        action: SwipeActionX.fromName(row['action'] as String?),
        quickRating: QuickRatingX.fromName(row['quick_rating'] as String?),
        timestamp: DateTime.fromMillisecondsSinceEpoch(row['timestamp'] as int),
        snoozedUntil: snoozedUntil == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(snoozedUntil),
      ),
      item: MediaItem.fromJson(Map<String, dynamic>.from(media as Map)),
      itemFetchedAt: fetchedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(fetchedAt),
    );
  }
}
