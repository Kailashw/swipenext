import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models/models.dart';

/// sqflite store for swipe history, the watchlist and snooze timestamps.
///
/// Each row keeps a JSON snapshot of the title so the watchlist still renders
/// when the catalogue source changes or the device is offline.
class LocalDb {
  LocalDb({this._factory, this._path});

  final DatabaseFactory? _factory;
  final String? _path;
  Database? _db;

  static const String _table = 'swipes';

  Future<void> open() async {
    if (_db != null) return;
    final factory = _factory ?? databaseFactory;
    final path =
        _path ?? p.join(await factory.getDatabasesPath(), 'cineswipe.db');
    _db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) => db.execute('''
          CREATE TABLE $_table (
            media_id TEXT PRIMARY KEY,
            action TEXT NOT NULL,
            quick_rating TEXT,
            timestamp INTEGER NOT NULL,
            snoozed_until INTEGER,
            media_json TEXT NOT NULL
          )
        '''),
      ),
    );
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
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  LibraryEntry _fromRow(Map<String, Object?> row) {
    final snoozedUntil = row['snoozed_until'] as int?;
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
    );
  }
}
