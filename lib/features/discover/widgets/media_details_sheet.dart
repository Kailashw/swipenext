import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  @override
  void initState() {
    super.initState();
    // Discover results from TMDB carry no cast or runtime; fetch them here.
    if (_item.cast.isEmpty || _item.runtimeOrEpisodes.isEmpty) {
      _loading = true;
      _loadDetails();
    }
  }

  Future<void> _loadDetails() async {
    try {
      final detailed =
          await ref.read(mediaRepositoryProvider).details(widget.item);
      if (mounted) setState(() => _item = detailed);
    } on Exception {
      // Keep showing what we already have.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
                    Row(
                      children: [
                        const Icon(Icons.star_rounded,
                            color: AppColors.gold, size: 22),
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
                          const Icon(Icons.schedule,
                              size: 18, color: AppColors.textMuted),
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
          const _SectionTitle('Synopsis'),
          Text(
            item.overview.isEmpty
                ? 'No synopsis is available for this title yet.'
                : item.overview,
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
          const _SectionTitle('Cast'),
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
