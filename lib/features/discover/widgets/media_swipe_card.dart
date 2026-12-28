import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../data/models/models.dart';
import '../../../data/recommendation_engine.dart';
import 'poster_image.dart';

/// The visual swipe card: poster, "why shown" pill, rating, title, overview
/// and the info button. Gestures are optional so the same widget can be used
/// for the non-interactive cards behind the top one.
class MediaSwipeCard extends StatelessWidget {
  const MediaSwipeCard({
    super.key,
    required this.card,
    this.stampAction,
    this.stampOpacity = 0,
    this.onPanStart,
    this.onPanUpdate,
    this.onPanEnd,
    this.onDoubleTap,
    this.onInfo,
  });

  final DeckCard card;

  /// Which stamp ("WATCHED", "HIDE", "LATER") to show, if any.
  final SwipeAction? stampAction;
  final double stampOpacity;

  /// Runtime or episode count; for a book, its author and page count.
  String get _lengthLine {
    final item = card.item;
    if (!item.type.isBook) return item.runtimeOrEpisodes;
    return [
      if (item.cast.isNotEmpty) item.cast.first,
      if (item.runtimeOrEpisodes.isNotEmpty) item.runtimeOrEpisodes,
    ].join(' • ');
  }

  final GestureDragStartCallback? onPanStart;
  final GestureDragUpdateCallback? onPanUpdate;
  final GestureDragEndCallback? onPanEnd;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onInfo;

  @override
  Widget build(BuildContext context) {
    final item = card.item;

    final content = Stack(
      fit: StackFit.expand,
      children: [
        PosterImage(item: item),
        // Scrim: transparent at the top, black at the bottom, so white text
        // stays readable on any poster.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x66000000),
                Color(0x00000000),
                Color(0x00000000),
                Color(0xCC000000),
                Color(0xF2000000),
              ],
              stops: [0, 0.18, 0.42, 0.74, 1],
            ),
          ),
        ),
        Positioned(
          top: 14,
          left: 14,
          right: 14,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: _Pill(text: card.reason),
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // A book too few readers have rated shows no rating.
                  if (!(item.type.isBook && item.rating <= 0))
                    _Pill(
                      text: '★ ${item.rating.toStringAsFixed(1)}',
                      foreground: AppColors.gold,
                      bold: true,
                    ),
                  if (card.skippedEarlier) ...[
                    const SizedBox(height: 8),
                    const _Pill(
                      text: 'Skipped earlier',
                      background: AppColors.later,
                      foreground: Color(0xFF241800),
                      bold: true,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        Positioned(
          left: 18,
          right: 66,
          bottom: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                TextSpan(
                  text: item.title,
                  children: [
                    if (item.year > 0)
                      TextSpan(
                        text: '  ${item.year}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 26,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              if (_lengthLine.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  _lengthLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                ),
              ],
              if (item.overview.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  item.overview,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    color: Colors.white.withValues(alpha: 0.88),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (stampAction != null && stampOpacity > 0)
          _Stamp(
            action: stampAction!,
            opacity: stampOpacity,
            book: item.type.isBook,
          ),
      ],
    );

    final interactive = onPanStart != null ||
        onPanUpdate != null ||
        onPanEnd != null ||
        onDoubleTap != null;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (interactive)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: onPanStart,
                onPanUpdate: onPanUpdate,
                onPanEnd: onPanEnd,
                onDoubleTap: onDoubleTap,
                child: content,
              )
            else
              content,
            // Kept outside the gesture area so a tap on it is instant and
            // never mistaken for the first half of a double tap.
            if (onInfo != null)
              Positioned(
                right: 10,
                bottom: 12,
                child: IconButton(
                  onPressed: onInfo,
                  tooltip: 'More info',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                  ),
                  icon: const Icon(Icons.info_outline, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    this.background,
    this.foreground = Colors.white,
    this.bold = false,
  });

  final String text;
  final Color? background;
  final Color foreground;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: background ?? Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
        border: background == null
            ? Border.all(color: Colors.white.withValues(alpha: 0.18))
            : null,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          color: foreground,
        ),
      ),
    );
  }
}

class _Stamp extends StatelessWidget {
  const _Stamp({
    required this.action,
    required this.opacity,
    this.book = false,
  });

  final bool book;
  final SwipeAction action;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final (label, color, alignment, angle) = switch (action) {
      SwipeAction.watched => (
        book ? 'READ' : 'WATCHED',
        AppColors.watched,
        const Alignment(-0.75, -0.55),
        -0.28,
      ),
      SwipeAction.notInterested => (
          'HIDE',
          AppColors.hide,
          const Alignment(0.75, -0.55),
          0.28,
        ),
      SwipeAction.snoozed => (
          'LATER',
          AppColors.later,
          const Alignment(0, 0.15),
          0.0,
        ),
      SwipeAction.saved => (
          'SAVED',
          AppColors.saved,
          const Alignment(0, -0.2),
          0.0,
        ),
    };

    return IgnorePointer(
      child: Opacity(
        opacity: opacity.clamp(0, 1).toDouble(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: color.withValues(alpha: 0.16)),
            Align(
              alignment: alignment,
              child: Transform.rotate(
                angle: angle,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    border: Border.all(color: color, width: 4),
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.black.withValues(alpha: 0.25),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
