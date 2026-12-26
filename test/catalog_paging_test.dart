import 'package:cineswipe/core/providers.dart';
import 'package:cineswipe/data/media_repository.dart';
import 'package:cineswipe/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Serves [pageCount] pages of [pageSize] titles, then empty pages.
class _PagedRepository implements MediaRepository {
  @override
  Future<List<StreamingOption>?> whereToWatch(
    MediaItem item, {
    required String country,
  }) async =>
      null;

  _PagedRepository({this.pageCount = 3});

  final int pageCount;
  static const int _pageSize = 4;
  final List<int> requestedPages = [];

  @override
  String get sourceLabel => 'Paged';

  @override
  Future<List<MediaItem>> discover(
    DiscoverFilters filters, {
    int page = 1,
  }) async {
    requestedPages.add(page);
    if (page > pageCount) return const [];
    return [
      for (var i = 0; i < _pageSize; i++)
        MediaItem(
          id: 'p$page-$i',
          title: 'Title $page-$i',
          year: 2020,
          language: 'English',
          type: MediaType.movie,
          genres: const ['Drama'],
          rating: 8,
          runtimeOrEpisodes: '2h',
          overview: '',
          posterUrl: '',
        ),
    ];
  }

  @override
  Future<MediaItem> details(MediaItem item) async => item;

  @override
  Future<MediaItem?> refreshed(MediaItem item) async => null;
}

void main() {
  Future<ProviderContainer> containerFor(MediaRepository repository) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        mediaRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('loadMore appends the next page without duplicates', () async {
    final repository = _PagedRepository();
    final container = await containerFor(repository);

    final first = await container.read(catalogProvider.future);
    expect(first.map((i) => i.id), ['p1-0', 'p1-1', 'p1-2', 'p1-3']);

    await container.read(catalogProvider.notifier).loadMore();
    final afterSecond = container.read(catalogProvider).value!;
    expect(afterSecond, hasLength(8));
    expect(afterSecond.map((i) => i.id).toSet(), hasLength(8));
    expect(repository.requestedPages, [1, 2]);
  });

  test('paging stops after the last page', () async {
    final repository = _PagedRepository(pageCount: 2);
    final container = await containerFor(repository);
    await container.read(catalogProvider.future);
    final controller = container.read(catalogProvider.notifier);

    await controller.loadMore(); // page 2
    await controller.loadMore(); // page 3: empty
    expect(controller.hasMore, isFalse);
    await controller.loadMore(); // no request
    expect(repository.requestedPages, [1, 2, 3]);
    expect(container.read(catalogProvider).value, hasLength(8));
  });

  test('changing filters starts again from page 1', () async {
    final repository = _PagedRepository();
    final container = await containerFor(repository);
    await container.read(catalogProvider.future);
    await container.read(catalogProvider.notifier).loadMore();

    container.read(discoverFiltersProvider.notifier).setMinRating(7);
    final reloaded = await container.read(catalogProvider.future);

    expect(reloaded, hasLength(4));
    expect(repository.requestedPages, [1, 2, 1]);
  });
}
