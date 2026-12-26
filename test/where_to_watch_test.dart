import 'package:swipenext/data/local_db.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/data/models/models.dart';
import 'package:swipenext/data/tmdb_media_repository.dart';
import 'package:swipenext/data/where_to_watch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _link = 'https://www.themoviedb.org/movie/27205/watch?locale=IN';

MediaItem _item(String id) => MediaItem(
      id: id,
      title: 'Inception',
      year: 2010,
      language: 'English',
      type: MediaType.movie,
      genres: const [],
      rating: 8,
      runtimeOrEpisodes: '',
      overview: '',
      posterUrl: '',
    );

class _CountingRepository extends MockMediaRepository {
  int calls = 0;
  bool fail = false;
  List<StreamingOption>? answer = const [
    StreamingOption(serviceName: 'Netflix', type: 'subscription', deepLink: _link),
  ];

  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) async {
    calls++;
    if (fail) throw Exception('offline');
    return answer;
  }
}

void main() {
  group('reading TMDB watch providers', () {
    final data = {
      'results': {
        'IN': {
          'link': 'https://evil.example/steal',
          'flatrate': [
            {'provider_name': 'Netflix', 'logo_path': '/abc123.jpg'},
            {'provider_name': 'Netflix', 'logo_path': '/abc123.jpg'},
            {'provider_name': '', 'logo_path': '/x.jpg'},
            'junk',
          ],
          'ads': [
            {'provider_name': 'MX Player', 'logo_path': '../../etc/passwd'},
          ],
          'rent': [
            {'provider_name': 'Apple TV', 'logo_path': '/apple.png'},
          ],
          'buy': [
            for (var i = 0; i < 12; i++) {'provider_name': 'Store $i'},
          ],
        },
        'US': {
          'flatrate': [
            {'provider_name': 'Max'},
          ],
        },
      },
    };

    test('keeps only the chosen country, grouped and cleaned', () {
      final options = TmdbMediaRepository.parseWatchProviders(
        data,
        country: 'IN',
        link: _link,
      );
      expect(
        [for (final o in options.take(3)) '${o.type}:${o.serviceName}'],
        ['subscription:Netflix', 'free:MX Player', 'rent:Apple TV'],
      );
      expect(options.where((o) => o.type == 'buy'), hasLength(8));
      expect(options.first.logoUrl, 'https://image.tmdb.org/t/p/w92/abc123.jpg');
      expect(options[1].logoUrl, isNull);
      // The link in the response is never used.
      expect(options.every((o) => o.deepLink == _link), isTrue);
    });

    test('a country with nothing, or a malformed answer, gives an empty list',
        () {
      for (final bad in [data, null, 'text', {'results': 3}, {'results': {'FR': 1}}]) {
        expect(
          TmdbMediaRepository.parseWatchProviders(bad, country: 'FR', link: _link),
          isEmpty,
        );
      }
    });
  });

  group('loading with the on-device cache', () {
    late LocalDb db;
    late _CountingRepository repository;
    var now = DateTime(2026, 12, 1);

    WhereToWatchLoader loader({String? country = 'in'}) => WhereToWatchLoader(
          repository: repository,
          db: db,
          now: () => now,
          country: country,
        );

    setUp(() async {
      sqfliteFfiInit();
      db = LocalDb(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
      await db.open();
      repository = _CountingRepository();
      now = DateTime(2026, 12, 1);
    });
    tearDown(() => db.close());

    test('asks once, then answers from the phone for a week', () async {
      final item = _item('tmdb_movie_27205');
      expect((await loader().load(item))!.single.serviceName, 'Netflix');
      expect((await loader().load(item))!.single.serviceName, 'Netflix');
      expect(repository.calls, 1);

      now = now.add(const Duration(days: 8));
      await loader().load(item);
      expect(repository.calls, 2);
    });

    test('each country is remembered separately', () async {
      final item = _item('tmdb_movie_27205');
      await loader(country: 'IN').load(item);
      await loader(country: 'AE').load(item);
      expect(repository.calls, 2);
    });

    test('"not available anywhere" is remembered too', () async {
      repository.answer = const [];
      final item = _item('tmdb_tv_1399');
      expect(await loader().load(item), isEmpty);
      expect(await loader().load(item), isEmpty);
      expect(repository.calls, 1);
    });

    test('a failure gives null and is not remembered', () async {
      final item = _item('tmdb_movie_27205');
      repository.fail = true;
      expect(await loader().load(item), isNull);
      repository.fail = false;
      expect(await loader().load(item), isNotNull);
      expect(repository.calls, 2);
    });

    test('demo titles are never looked up', () async {
      expect(await loader().load(_item('m_001')), isNull);
      expect(repository.calls, 0);
    });

    test('an odd device country falls back to US', () {
      expect(loader(country: null).country, 'US');
      expect(loader(country: 'x').country, 'US');
      expect(loader(country: 'IN&x=1').country, 'US');
      expect(loader(country: 'ae').country, 'AE');
    });
  });
}
