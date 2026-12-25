import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/models/models.dart';
import '../../../data/tmdb_media_repository.dart';
import '../../onboarding/widgets/preference_pickers.dart';

/// Poster for a title. Falls back to a gradient with the title when there is
/// no poster, the image fails, or the device is offline.
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.item,
    this.tmdbSize = 'w780',
    this.compact = false,
  });

  final MediaItem item;

  /// TMDB width bucket: `w780` for swipe cards, `w500` for grid cards.
  final String tmdbSize;

  /// Smaller fallback typography for grid cards.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fallback = PosterFallback(item: item, compact: compact);
    if (item.posterUrl.isEmpty) return fallback;

    return CachedNetworkImage(
      imageUrl: TmdbMediaRepository.resizePoster(item.posterUrl, tmdbSize),
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (context, url) => fallback,
      errorWidget: (context, url, error) => fallback,
    );
  }
}

class PosterFallback extends StatelessWidget {
  const PosterFallback({super.key, required this.item, this.compact = false});

  final MediaItem item;
  final bool compact;

  static const List<List<Color>> _palettes = [
    [Color(0xFF5B247A), Color(0xFF1B1035)],
    [Color(0xFF8E2D3F), Color(0xFF200B14)],
    [Color(0xFF1F5F8B), Color(0xFF0A1726)],
    [Color(0xFF2F6F4F), Color(0xFF0B1D16)],
    [Color(0xFF9A5B1E), Color(0xFF21130A)],
    [Color(0xFF3D4A9A), Color(0xFF0E1130)],
    [Color(0xFF7A2E6B), Color(0xFF1E0B1B)],
    [Color(0xFF2B6C73), Color(0xFF081A1C)],
  ];

  @override
  Widget build(BuildContext context) {
    // The same title always gets the same colours.
    final seed = item.title.codeUnits.fold<int>(0, (sum, unit) => sum + unit);
    final colors = _palettes[seed % _palettes.length];

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: compact ? -18 : -36,
            top: compact ? -10 : 40,
            child: Icon(
              TypePicker.iconFor(item.type),
              size: compact ? 110 : 260,
              color: Colors.white.withValues(alpha: 0.07),
            ),
          ),
          Align(
            alignment: const Alignment(0, -0.2),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 28),
              child: Text(
                item.title,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 17 : 34,
                  height: 1.1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                  color: Colors.white.withValues(alpha: 0.92),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
