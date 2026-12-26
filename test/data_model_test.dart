import 'dart:io';

import 'package:cineswipe/core/safe_url.dart';
import 'package:cineswipe/data/local_db.dart';
import 'package:cineswipe/data/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

MediaItem _item({
  String id = 'trakt_movie_16662',
  MediaType type = MediaType.movie,
  int? traktId,
  String? imdbId,
  int? tmdbId,
  int? tvdbId,
  String? ratingSourceLabel,
}) =>
    MediaItem(
      id: id,
      title: 'Inception',
      year: 2010,
      language: 'English',
      type: type,
      genres: const ['Sci-Fi'],
      rating: 8.4,
      runtimeOrEpisodes: '2h 28m',
      overview: 'A thief who steals secrets through dreams.',
      posterUrl: '',
      traktId: traktId,
      imdbId: imdbId,
      tmdbId: tmdbId,
      tvdbId: tvdbId,
      ratingSourceLabel: ratingSourceLabel,
    );

void main() {
  sqfliteFfiInit();

  group('parseHttpsUrl', () {
    test('accepts plain https addresses', () {
      expect(
        parseHttpsUrl('https://www.justwatch.com/us/search?q=Inception'),
        isNotNull,
      );
    });

    test('rejects everything else', () {
      for (final bad in [
        null,
        '',
        'http://example.com/',
        'HTTP://example.com/',
        'javascript:alert(1)',
        'intent://scan/#Intent;scheme=zxing;end',
        'file:///data/data/app/secret',
        'market://details?id=x',
        'https:///no-host',
        'https://user:pass@example.com/',
        '//example.com/path',
        'example.com',
        'https://example.com/${'a' * 3000}',
      ]) {
        expect(parseHttpsUrl(bad), isNull, reason: '$bad');
      }
    });
  });

  group('MediaItem external ids', () {
    test('survive a JSON round trip', () {
      final item = _item(
        traktId: 16662,
        imdbId: 'tt1375666',
        tmdbId: 27205,
        ratingSourceLabel: 'Trakt',
      );
      final copy = MediaItem.fromJson(item.toJson());
      expect(copy.traktId, 16662);
      expect(copy.imdbId, 'tt1375666');
      expect(copy.tmdbId, 27205);
      expect(copy.tvdbId, isNull);
      expect(copy.ratingSourceLabel, 'Trakt');
    });

    test('old snapshots without ids still load', () {
      final json = _item().toJson();
      expect(json.containsKey('traktId'), isFalse);
      final copy = MediaItem.fromJson(json);
      expect(copy.title, 'Inception');
      expect(copy.traktId, isNull);
      expect(copy.imdbId, isNull);
    });

    test('a title saved from TMDB before this version gets its TMDB id', () {
      final json = _item(id: 'tmdb_movie_27205').toJson();
      expect(MediaItem.fromJson(json).tmdbId, 27205);
      expect(MediaItem.tmdbIdFromLegacyId('tmdb_tv_1399'), 1399);
      expect(MediaItem.tmdbIdFromLegacyId('mock_inception'), isNull);
      expect(MediaItem.tmdbIdFromLegacyId('tmdb_movie_abc'), isNull);
    });

    test('malformed ids are dropped', () {
      final json = _item().toJson()
        ..['imdbId'] = 'https://evil.example/'
        ..['traktId'] = -5
        ..['tmdbId'] = 'abc'
        ..['tvdbId'] = 0;
      final copy = MediaItem.fromJson(json);
      expect(copy.imdbId, isNull);
      expect(copy.traktId, isNull);
      expect(copy.tmdbId, isNull);
      expect(copy.tvdbId, isNull);
    });

    test('the same title is recognised across catalogues', () {
      final fromTmdb = _item(id: 'tmdb_movie_27205', tmdbId: 27205);
      final fromTrakt = _item(
        id: 'trakt_movie_16662',
        traktId: 16662,
        imdbId: 'tt1375666',
        tmdbId: 27205,
      );
      expect(fromTmdb.isSameTitleAs(fromTrakt), isTrue);
      expect(fromTrakt.isSameTitleAs(fromTmdb), isTrue);

      // TMDB numbers movies and series separately: 27205 the series is
      // another title.
      final series = _item(
        id: 'tmdb_tv_27205',
        type: MediaType.webSeries,
        tmdbId: 27205,
      );
      expect(fromTmdb.isSameTitleAs(series), isFalse);

      expect(fromTmdb.isSameTitleAs(_item(id: 'x', tmdbId: 1)), isFalse);
      expect(_item(id: 'a').isSameTitleAs(_item(id: 'b')), isFalse);
    });
  });

  group('StreamingOption', () {
    Map<String, dynamic> valid() => {
          'serviceName': 'Netflix',
          'type': 'subscription',
          'quality': 'uhd',
          'deepLink': 'https://www.netflix.com/title/70131314',
          'logoUrl': 'https://media.example.com/netflix.svg',
        };

    test('round trips', () {
      final option = StreamingOption.tryFromMap(valid())!;
      final copy = StreamingOption.tryFromMap(option.toMap())!;
      expect(copy.serviceName, 'Netflix');
      expect(copy.type, 'subscription');
      expect(copy.quality, 'uhd');
      expect(copy.deepLink, 'https://www.netflix.com/title/70131314');
      expect(copy.logoUrl, 'https://media.example.com/netflix.svg');
    });

    test('rejects unsafe links, unknown types and missing names', () {
      for (final change in <Map<String, dynamic>>[
        {'deepLink': 'http://www.netflix.com/title/1'},
        {'deepLink': 'intent://title/1#Intent;scheme=nflx;end'},
        {'deepLink': 'javascript:alert(1)'},
        {'deepLink': null},
        {'type': 'addon'},
        {'type': 'SUBSCRIPTION'},
        {'serviceName': '  '},
      ]) {
        expect(
          StreamingOption.tryFromMap({...valid(), ...change}),
          isNull,
          reason: '$change',
        );
      }
      expect(StreamingOption.tryFromMap('Netflix'), isNull);
      expect(StreamingOption.tryFromMap(null), isNull);
    });

    test('a bad logo address is dropped but the option is kept', () {
      final option = StreamingOption.tryFromMap({
        ...valid(),
        'logoUrl': 'http://media.example.com/netflix.svg',
      });
      expect(option, isNotNull);
      expect(option!.logoUrl, isNull);
    });
  });

  group('LocalDb', () {
    late Directory dir;
    late String path;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('cineswipe_db_test');
      path = p.join(dir.path, 'cineswipe.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    LibraryEntry entry(MediaItem item) => LibraryEntry(
          record: SwipeRecord(
            mediaId: item.id,
            action: SwipeAction.saved,
            timestamp: DateTime(2026, 12, 1),
          ),
          item: item,
        );

    test('upgrades a version 1 database and keeps its rows', () async {
      // The schema exactly as version 1 created it.
      final v1 = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => db.execute('''
            CREATE TABLE swipes (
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
      for (final id in ['tmdb_movie_27205', 'tmdb_tv_1399', 'mock_inception']) {
        await v1.insert('swipes', {
          'media_id': id,
          'action': 'saved',
          'timestamp': 1,
          'media_json':
              '{"id":"$id","title":"T","year":2010,"type":"movie"}',
        });
      }
      await v1.close();

      final db = LocalDb(factory: databaseFactoryFfiNoIsolate, path: path);
      await db.open();
      addTearDown(db.close);

      final all = await db.loadAll();
      expect(all, hasLength(3));
      final byId = {for (final e in all) e.item.id: e.item};
      expect(byId['tmdb_movie_27205']!.tmdbId, 27205);
      expect(byId['tmdb_tv_1399']!.tmdbId, 1399);
      expect(byId['mock_inception']!.tmdbId, isNull);

      // The new columns exist, are backfilled, and accept new rows.
      final raw = await databaseFactoryFfiNoIsolate.openDatabase(path);
      addTearDown(raw.close);
      final rows = await raw.query('swipes', orderBy: 'media_id');
      expect(
        {for (final r in rows) r['media_id']: r['tmdb_id']},
        {'mock_inception': null, 'tmdb_movie_27205': 27205, 'tmdb_tv_1399': 1399},
      );
      // Old rows count as fetched when they were swiped.
      expect(rows.map((r) => r['media_fetched_at']), everyElement(1));
      expect(all.first.snapshotTime, DateTime.fromMillisecondsSinceEpoch(1));
      await db.upsert(
        entry(_item(traktId: 16662, imdbId: 'tt1375666', tmdbId: 27205)),
      );
      final saved = await raw.query(
        'swipes',
        where: 'media_id = ?',
        whereArgs: ['trakt_movie_16662'],
      );
      expect(saved.single['trakt_id'], 16662);
      expect(saved.single['imdb_id'], 'tt1375666');
      expect(saved.single['tmdb_id'], 27205);
      expect(saved.single['tvdb_id'], isNull);
    });

    test('a fresh database has the same columns as an upgraded one', () async {
      final db = LocalDb(factory: databaseFactoryFfiNoIsolate, path: path);
      await db.open();
      addTearDown(db.close);
      await db.upsert(entry(_item(tvdbId: 81189, type: MediaType.webSeries)));

      final raw = await databaseFactoryFfiNoIsolate.openDatabase(path);
      addTearDown(raw.close);
      expect(await raw.getVersion(), LocalDb.schemaVersion);
      expect((await raw.query('swipes')).single['tvdb_id'], 81189);
    });

    test('the Where to Watch cache expires after 7 days', () async {
      final db = LocalDb(factory: databaseFactoryFfiNoIsolate, path: path);
      await db.open();
      addTearDown(db.close);
      final saved = DateTime(2026, 12, 1, 12);
      const netflix = StreamingOption(
        serviceName: 'Netflix',
        type: 'subscription',
        deepLink: 'https://www.netflix.com/title/70131314',
      );

      expect(await db.readWhereToWatch('k', now: saved), isNull);

      await db.writeWhereToWatch('k', [netflix], now: saved);
      final fresh = await db.readWhereToWatch(
        'k',
        now: saved.add(const Duration(days: 6, hours: 23)),
      );
      expect(fresh!.single.serviceName, 'Netflix');
      expect(
        await db.readWhereToWatch(
          'k',
          now: saved.add(const Duration(days: 7, minutes: 1)),
        ),
        isNull,
      );

      // "Not available anywhere" is cached too, as an empty list.
      await db.writeWhereToWatch('none', const [], now: saved);
      expect(await db.readWhereToWatch('none', now: saved), isEmpty);

      // Deleting the account clears the cache with everything else.
      await db.clearAll();
      expect(await db.readWhereToWatch('k', now: saved), isNull);
    });
  });
}
