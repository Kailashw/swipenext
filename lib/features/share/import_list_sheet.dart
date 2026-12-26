import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/toast.dart';
import '../../data/models/models.dart';
import '../../data/shared_list.dart';
import '../discover/widgets/poster_image.dart';

/// Shows the titles in a shared list and adds them to the watchlist in one
/// tap. The link only carried ids, so the titles are looked up first.
Future<void> showImportListSheet(
  BuildContext context,
  List<SharedTitleRef> refs,
) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ImportListSheet(refs: refs),
    );

class ImportListSheet extends ConsumerStatefulWidget {
  const ImportListSheet({super.key, required this.refs});

  final List<SharedTitleRef> refs;

  @override
  ConsumerState<ImportListSheet> createState() => _ImportListSheetState();
}

class _ImportListSheetState extends ConsumerState<ImportListSheet> {
  /// Null while loading.
  List<MediaItem>? _titles;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final repository = ref.read(mediaRepositoryProvider);
    final found = <MediaItem>[];
    for (final shared in widget.refs) {
      // Only the id and the kind come from the link. Everything shown is
      // what the catalogue returns for that id.
      final stub = MediaItem(
        id: shared.mediaId,
        title: '',
        year: 0,
        language: '',
        type: shared.type,
        genres: const [],
        rating: 0,
        runtimeOrEpisodes: '',
        overview: '',
        posterUrl: '',
        tmdbId: shared.tmdbId,
      );
      try {
        final item = await repository.refreshed(stub);
        if (item != null && item.title.isNotEmpty) found.add(item);
      } on Exception {
        // Unknown id, removed title or no connection: leave it out.
      }
      if (!mounted) return;
    }
    setState(() => _titles = found);
  }

  Future<void> _import(List<MediaItem> fresh) async {
    setState(() => _importing = true);
    final library = ref.read(libraryProvider.notifier);
    for (final item in fresh) {
      await library.record(item, SwipeAction.saved);
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    showAppToast(
      'Added ${fresh.length} '
      '${fresh.length == 1 ? 'title' : 'titles'} to your watchlist',
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = _titles;
    final library = ref.watch(libraryProvider);
    final known = {for (final e in library) e.record.mediaId};
    // Titles already watched, saved or dismissed keep the user's own record.
    final fresh = [
      for (final item in titles ?? const <MediaItem>[])
        if (!known.contains(item.id)) item,
    ];

    final String status;
    if (titles == null) {
      status = 'Looking up ${widget.refs.length} '
          '${widget.refs.length == 1 ? 'title' : 'titles'}…';
    } else if (titles.isEmpty) {
      status = 'These titles could not be loaded. Check your connection and '
          'open the link again.';
    } else if (fresh.isEmpty) {
      status = 'You already have every title in this list.';
    } else if (fresh.length < titles.length) {
      status = '${fresh.length} of ${titles.length} are new to you.';
    } else {
      status = '${titles.length} '
          '${titles.length == 1 ? 'title' : 'titles'} to add.';
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'A list was shared with you',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(status, style: const TextStyle(color: AppColors.textMuted)),
            const SizedBox(height: 14),
            if (titles == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (titles.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: titles.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = titles[index];
                    final have = known.contains(item.id);
                    return Opacity(
                      opacity: have ? 0.45 : 1,
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 44,
                              height: 66,
                              child: PosterImage(
                                item: item,
                                tmdbSize: 'w500',
                                compact: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  [
                                    if (item.year > 0) '${item.year}',
                                    item.type.label,
                                    if (have) 'already in your library',
                                  ].join(' • '),
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: fresh.isEmpty || _importing
                  ? null
                  : () => _import(fresh),
              child: Text(
                fresh.isEmpty
                    ? 'Add to watchlist'
                    : 'Add ${fresh.length} to watchlist',
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(fresh.isEmpty && titles != null ? 'Close' : 'Not now'),
            ),
          ],
        ),
      ),
    );
  }
}
