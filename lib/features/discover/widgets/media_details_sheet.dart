import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/links.dart';
import '../../../core/providers.dart';
import '../../../core/theme.dart';
import '../../../data/models/models.dart';
import 'poster_image.dart';

/// Opens the bottom sheet with the full synopsis, cast, runtime and keywords.
Future<void> showMediaDetailsSheet(BuildContext context, MediaItem item) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => MediaDetailsSheet(item: item),
  );
}

class MediaDetailsSheet extends ConsumerStatefulWidget {
  const MediaDetailsSheet({super.key, required this.item});

  final MediaItem item;

  @override
  ConsumerState<MediaDetailsSheet> createState() => _MediaDetailsSheetState();
}

class _MediaDetailsSheetState extends ConsumerState<MediaDetailsSheet> {
  late MediaItem _item = widget.item;
  bool _loading = false;

  /// Null while loading and when it could not be found out.
  List<StreamingOption>? _watchOptions;
  bool _watchLoading = true;

  @override
  void initState() {
    super.initState();
    if (_item.type.isBook) {
      // Books have nowhere to "watch"; nothing is looked up.
      _watchLoading = false;
    } else {
      _loadWhereToWatch();
    }
    // Discover results carry no cast or runtime (TMDB) and no description
    // (books); fetch them here, once the user has opened the title.
    if (_item.type.isBook
        ? _item.overview.isEmpty
        : _item.cast.isEmpty || _item.runtimeOrEpisodes.isEmpty) {
      _loading = true;
      _loadDetails();
    }
  }

  Future<void> _loadDetails() async {
    try {
      final detailed = await repositoryFor(
        ref,
        widget.item,
      ).details(widget.item);
      if (mounted) setState(() => _item = detailed);
    } on Exception {
      // Keep showing what we already have.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Asked once, when the sheet opens, and remembered on the phone for a week.
  Future<void> _loadWhereToWatch() async {
    List<StreamingOption>? options;
    try {
      options =
          await ref.read(whereToWatchLoaderProvider).load(widget.item);
    } catch (_) {
      // Shown as "couldn't check" below.
    }
    if (!mounted) return;
    setState(() {
      _watchOptions = options;
      _watchLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.94,
      builder: (context, scrollController) => ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 96,
                  height: 140,
                  child: PosterImage(
                    item: item,
                    tmdbSize: 'w500',
                    compact: true,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (item.year > 0) '${item.year}',
                        item.type.label,
                        item.language,
                      ].join(' • '),
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 10),
                    // A book too few readers have rated shows no rating.
                    if (!(item.type.isBook && item.rating <= 0))
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: AppColors.gold,
                            size: 22,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            item.rating.toStringAsFixed(1),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            ' / 10',
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (item.runtimeOrEpisodes.isNotEmpty)
                      Row(
                        children: [
                          Icon(
                            item.type.isBook
                                ? Icons.menu_book_outlined
                                : Icons.schedule,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(child: Text(item.runtimeOrEpisodes)),
                        ],
                      )
                    else if (_loading)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (item.genres.isNotEmpty) ...[
            const SizedBox(height: 18),
            _ChipWrap(labels: item.genres, highlighted: true),
          ],
          if (!item.type.isBook) ...[
            const _SectionTitle('Where to watch'),
            _WhereToWatch(options: _watchOptions, loading: _watchLoading),
          ],
          _SectionTitle(item.type.isBook ? 'About this book' : 'Synopsis'),
          Text(
            item.overview.isNotEmpty
                ? item.overview
                : item.type.isBook
                ? (_loading
                      ? 'Loading description…'
                      : 'No description is available for this book yet.')
                : 'No synopsis is available for this title yet.',
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
          _SectionTitle(
            !item.type.isBook
                ? 'Cast'
                : item.cast.length == 1
                ? 'Author'
                : 'Authors',
          ),
          if (item.cast.isNotEmpty)
            _ChipWrap(labels: item.cast)
          else
            Text(
              _loading ? 'Loading cast…' : 'Cast details are not available.',
              style: const TextStyle(color: AppColors.textMuted),
            ),
          if (item.keywords.isNotEmpty) ...[
            const _SectionTitle('Keywords'),
            Text(
              item.keywords.map((k) => '#${k.replaceAll(' ', '-')}').join('  '),
              style: const TextStyle(color: AppColors.gold, height: 1.6),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _ChipWrap extends StatelessWidget {
  const _ChipWrap({required this.labels, this.highlighted = false});

  final List<String> labels;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final label in labels)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: highlighted
                  ? AppColors.gold.withValues(alpha: 0.14)
                  : AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: highlighted ? AppColors.gold : Colors.white,
              ),
            ),
          ),
      ],
    );
  }
}

class _WhereToWatch extends StatelessWidget {
  const _WhereToWatch({required this.options, required this.loading});

  final List<StreamingOption>? options;
  final bool loading;

  static const _headings = {
    'subscription': 'Stream',
    'free': 'Free',
    'rent': 'Rent',
    'buy': 'Buy',
  };

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: AppColors.textMuted);
    final options = this.options;

    if (loading) return const Text('Checking…', style: muted);
    if (options == null) {
      return const Text("Couldn't check right now.", style: muted);
    }
    if (options.isEmpty) {
      return const Text(
        'Not on any streaming service in your country yet.',
        style: muted,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final heading in _headings.entries)
          if (options.any((o) => o.type == heading.key)) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(heading.value, style: muted),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option
                    in options.where((o) => o.type == heading.key))
                  _ServiceChip(option: option),
              ],
            ),
            const SizedBox(height: 10),
          ],
        const Text(
          'Availability data from JustWatch. Tap a service for links.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      ],
    );
  }
}

class _ServiceChip extends StatelessWidget {
  const _ServiceChip({required this.option});

  final StreamingOption option;

  @override
  Widget build(BuildContext context) {
    final logo = option.logoUrl;
    return Material(
      color: AppColors.surfaceHigh,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openExternalLink(Uri.parse(option.deepLink)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: logo == null
                      ? const Icon(Icons.play_circle_outline, size: 20)
                      : CachedNetworkImage(
                          imageUrl: logo,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) =>
                              const Icon(Icons.play_circle_outline, size: 20),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  option.serviceName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
