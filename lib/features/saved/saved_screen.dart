import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../discover/widgets/media_details_sheet.dart';
import '../discover/widgets/poster_image.dart';
import '../share/share_list_sheet.dart';
import '../shell/deck_toggle.dart';

class SavedScreen extends ConsumerStatefulWidget {
  const SavedScreen({super.key});

  @override
  ConsumerState<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends ConsumerState<SavedScreen> {
  SwipeAction _segment = SwipeAction.saved;
  MediaType? _typeFilter;
  String? _languageFilter;

  void _markWatched(LibraryEntry entry) {
    unawaited(
      ref
          .read(libraryProvider.notifier)
          .record(entry.item, SwipeAction.watched),
    );
    showAppToast(
      'Moved "${entry.item.title}" to '
      '${SwipeAction.watched.labelFor(entry.item.type)}',
    );
  }

  void _moveToWatchlist(LibraryEntry entry) {
    unawaited(
      ref.read(libraryProvider.notifier).record(entry.item, SwipeAction.saved),
    );
    showAppToast(
      'Moved "${entry.item.title}" to '
      '${entry.item.type.isBook ? 'Want to read' : 'Watchlist'}',
    );
  }

  void _remove(LibraryEntry entry) {
    unawaited(ref.read(libraryProvider.notifier).remove(entry.item.id));
    showAppToast(
      'Removed "${entry.item.title}". It can show up in Discover again.',
    );
  }

  void _openPicker(List<LibraryEntry> watchlist) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PickForTonightSheet(
        watchlist: watchlist.map((e) => e.item).toList(),
        books: ref.read(currentDeckProvider) == DeckKind.books,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Films and books are kept apart: this shows the deck picked with the
    // Films | Books toggle, and only films while books are switched off.
    final library = ref.watch(deckLibraryProvider);
    final books = ref.watch(currentDeckProvider) == DeckKind.books;

    final watchlist = library
        .where((e) => e.record.action == SwipeAction.saved)
        .toList();
    final watched = library
        .where((e) => e.record.action == SwipeAction.watched)
        .toList();
    final inSegment = _segment == SwipeAction.saved ? watchlist : watched;

    // The Books half holds one type only, so it gets no type chips.
    final types = books
        ? const <MediaType>[]
        : ({for (final e in inSegment) e.item.type}.toList()
          ..sort((a, b) => a.index.compareTo(b.index)));
    final languages = {for (final e in inSegment) e.item.language}.toList()
      ..sort();

    // A filter whose last title was removed no longer applies.
    final typeFilter = types.contains(_typeFilter) ? _typeFilter : null;
    final languageFilter = languages.contains(_languageFilter)
        ? _languageFilter
        : null;

    final visible = inSegment
        .where((e) => typeFilter == null || e.item.type == typeFilter)
        .where(
          (e) => languageFilter == null || e.item.language == languageFilter,
        )
        .toList();

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
            child: Row(
              children: [
                const Text(
                  'Saved',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                ),
                const SizedBox(width: 4),
                // A shared list is a set of film ids; books have none.
                if (!books)
                  IconButton(
                    tooltip: 'Share watchlist',
                    onPressed: watchlist.isEmpty
                        ? null
                        : () => showShareListSheet(
                            context,
                            watchlist.map((e) => e.item).toList(),
                          ),
                    icon: const Icon(Icons.ios_share_rounded),
                  ),
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: DeckToggle(compact: true),
                ),
                // The button takes what is left, so the title never wraps.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _openPicker(watchlist),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      icon: const Icon(Icons.casino_outlined, size: 20),
                      label: Text(
                        // With the deck switch in the header there is no
                        // room for the full name next to the share button.
                        books
                            ? 'Pick a Book'
                            : ref.watch(booksEnabledProvider)
                            ? 'Tonight'
                            : 'Pick for Tonight',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<SwipeAction>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: SwipeAction.saved,
                  label: Text(
                    '${books ? 'Want to read' : 'Watchlist'} '
                    '(${watchlist.length})',
                  ),
                ),
                ButtonSegment(
                  value: SwipeAction.watched,
                  label: Text(
                    '${books ? 'Read' : 'Watched'} (${watched.length})',
                  ),
                ),
              ],
              selected: {_segment},
              onSelectionChanged: (selection) =>
                  setState(() => _segment = selection.first),
            ),
          ),
          if (types.length + languages.length > 1)
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                children: [
                  for (final type in types)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(type.pluralLabel),
                        selected: typeFilter == type,
                        onSelected: (on) =>
                            setState(() => _typeFilter = on ? type : null),
                      ),
                    ),
                  for (final language in languages)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(language),
                        selected: languageFilter == language,
                        onSelected: (on) => setState(
                          () => _languageFilter = on ? language : null,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            const SizedBox(height: 12),
          Expanded(
            child: visible.isEmpty
                ? _EmptyState(
                    segment: _segment,
                    filtered: inSegment.isNotEmpty,
                    books: books,
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.56,
                        ),
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final entry = visible[index];
                      return _LibraryCard(
                        key: ValueKey(entry.item.id),
                        entry: entry,
                        onOpen: () =>
                            showMediaDetailsSheet(context, entry.item),
                        onMarkWatched: () => _markWatched(entry),
                        onMoveToWatchlist: () => _moveToWatchlist(entry),
                        onRemove: () => _remove(entry),
                        onRate: (rating) => unawaited(
                          ref
                              .read(libraryProvider.notifier)
                              .setRating(entry.item.id, rating),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.segment,
    required this.filtered,
    this.books = false,
  });

  final bool books;

  final SwipeAction segment;

  /// True when titles exist but the chips above hide them all.
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final isWatchlist = segment == SwipeAction.saved;
    final String body;
    if (filtered) {
      body = 'No titles match these filters.';
    } else if (isWatchlist) {
      body = 'Double tap a card in Discover to save it here.';
    } else {
      body = books
          ? 'Swipe a card right in Discover once you have read it.'
          : 'Swipe a card right in Discover once you have seen it.';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isWatchlist
                  ? Icons.bookmark_border_rounded
                  : Icons.check_circle_outline_rounded,
              size: 60,
              color: Colors.white24,
            ),
            const SizedBox(height: 14),
            Text(
              isWatchlist ? 'Your watchlist is empty' : 'Nothing watched yet',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

enum _CardMenu { markWatched, moveToWatchlist, remove }

class _LibraryCard extends StatelessWidget {
  const _LibraryCard({
    super.key,
    required this.entry,
    required this.onOpen,
    required this.onMarkWatched,
    required this.onMoveToWatchlist,
    required this.onRemove,
    required this.onRate,
  });

  final LibraryEntry entry;
  final VoidCallback onOpen;
  final VoidCallback onMarkWatched;
  final VoidCallback onMoveToWatchlist;
  final VoidCallback onRemove;
  final ValueChanged<QuickRating?> onRate;

  @override
  Widget build(BuildContext context) {
    final item = entry.item;
    final isWatched = entry.record.action == SwipeAction.watched;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              fit: StackFit.expand,
              children: [
                PosterImage(item: item, tmdbSize: 'w500', compact: true),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onOpen),
                ),
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      item.type.isBook && item.rating <= 0
                          ? item.type.label
                          : '★ ${item.rating.toStringAsFixed(1)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.gold,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 2,
                  top: 2,
                  child: PopupMenuButton<_CardMenu>(
                    tooltip: 'Options',
                    icon: const Icon(
                      Icons.more_vert,
                      color: Colors.white,
                      shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                    ),
                    onSelected: (choice) => switch (choice) {
                      _CardMenu.markWatched => onMarkWatched(),
                      _CardMenu.moveToWatchlist => onMoveToWatchlist(),
                      _CardMenu.remove => onRemove(),
                    },
                    itemBuilder: (context) => [
                      if (isWatched)
                        PopupMenuItem(
                          value: _CardMenu.moveToWatchlist,
                          child: Text(
                            entry.item.type.isBook
                                ? 'Move to Want to read'
                                : 'Move to Watchlist',
                          ),
                        )
                      else
                        PopupMenuItem(
                          value: _CardMenu.markWatched,
                          child: Text(
                            entry.item.type.isBook
                                ? 'Mark as read'
                                : 'Mark as watched',
                          ),
                        ),
                      const PopupMenuItem(
                        value: _CardMenu.remove,
                        child: Text('Remove'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          [
            if (item.year > 0) '${item.year}',
            // A book is better told apart by who wrote it than by "Book".
            if (item.type.isBook && item.cast.isNotEmpty)
              item.cast.first
            else ...[item.type.label, item.language],
          ].join(' • '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
        if (isWatched) ...[
          const SizedBox(height: 6),
          _RatingRow(current: entry.record.quickRating, onRate: onRate),
        ],
      ],
    );
  }
}

/// 👍 / 😐 / 👎 toggles. Tapping the active one clears the rating.
class _RatingRow extends StatelessWidget {
  const _RatingRow({required this.current, required this.onRate});

  final QuickRating? current;
  final ValueChanged<QuickRating?> onRate;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final rating in QuickRating.values)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Tooltip(
                message: rating.label,
                child: Material(
                  color: current == rating
                      ? AppColors.gold.withValues(alpha: 0.24)
                      : AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: current == rating
                          ? AppColors.gold
                          : Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onRate(current == rating ? null : rating),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        rating.emoji,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Picks one random watchlist title, optionally narrowed by type or genre.
class _PickForTonightSheet extends StatefulWidget {
  const _PickForTonightSheet({required this.watchlist, this.books = false});

  final bool books;

  final List<MediaItem> watchlist;

  @override
  State<_PickForTonightSheet> createState() => _PickForTonightSheetState();
}

class _PickForTonightSheetState extends State<_PickForTonightSheet> {
  final Random _random = Random();

  MediaType? _type;
  String? _genre;
  MediaItem? _pick;

  @override
  void initState() {
    super.initState();
    _pick = _draw();
  }

  List<MediaItem> get _pool => widget.watchlist
      .where((item) => _type == null || item.type == _type)
      .where((item) => _genre == null || item.genres.contains(_genre))
      .toList();

  /// A random title from the pool, avoiding the current one when possible.
  MediaItem? _draw() {
    final pool = _pool;
    if (pool.isEmpty) return null;
    if (pool.length == 1) return pool.first;
    final others = pool.where((item) => item.id != _pick?.id).toList();
    return others[_random.nextInt(others.length)];
  }

  void _setFilter({MediaType? type, String? genre}) {
    setState(() {
      _type = type;
      _genre = genre;
      _pick = null;
      _pick = _draw();
    });
  }

  @override
  Widget build(BuildContext context) {
    final types = {for (final item in widget.watchlist) item.type}.toList()
      ..sort((a, b) => a.index.compareTo(b.index));

    // Most common genres in the watchlist, at most six.
    final genreCounts = <String, int>{};
    for (final item in widget.watchlist) {
      for (final genre in item.genres) {
        genreCounts.update(genre, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final genres = genreCounts.keys.toList()
      ..sort((a, b) {
        final byCount = genreCounts[b]!.compareTo(genreCounts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });

    final pick = _pick;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.books ? 'Pick a Book' : 'Pick for Tonight',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              widget.books
                  ? 'One book from your list, chosen at random.'
                  : 'One title from your watchlist, chosen at random.',
              style: TextStyle(color: AppColors.textMuted),
            ),
            if (widget.watchlist.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _chip(
                      'Anything',
                      _type == null && _genre == null,
                      () => _setFilter(),
                    ),
                    for (final type in types)
                      _chip(
                        type.pluralLabel,
                        _type == type,
                        () => _setFilter(type: type),
                      ),
                    for (final genre in genres.take(6))
                      _chip(
                        genre,
                        _genre == genre,
                        () => _setFilter(genre: genre),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (pick == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  widget.watchlist.isEmpty
                      ? 'Your watchlist is empty. Double tap a card in '
                            'Discover to save something first.'
                      : 'Nothing in your watchlist matches that filter.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              )
            else
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _PickResult(key: ValueKey(pick.id), item: pick),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pool.length > 1
                        ? () => setState(() => _pick = _draw())
                        : null,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    icon: const Icon(Icons.casino_outlined),
                    label: const Text('Pick another'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: pick == null
                        ? null
                        : () {
                            // The sheet's own context dies with the pop, so
                            // open the details from the navigator's.
                            final navigator = Navigator.of(context);
                            navigator.pop();
                            showMediaDetailsSheet(navigator.context, pick);
                          },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    child: const Text('See details'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _PickResult extends StatelessWidget {
  const _PickResult({super.key, required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 104,
            height: 152,
            child: PosterImage(item: item, tmdbSize: 'w500', compact: true),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 21,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  if (item.year > 0) '${item.year}',
                  if (item.type.isBook && item.cast.isNotEmpty)
                    item.cast.first
                  else ...[item.type.label, item.language],
                  if (!(item.type.isBook && item.rating <= 0))
                    '★ ${item.rating.toStringAsFixed(1)}',
                ].join(' • '),
                style: const TextStyle(color: AppColors.textMuted),
              ),
              if (item.runtimeOrEpisodes.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  item.runtimeOrEpisodes,
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                item.overview,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
