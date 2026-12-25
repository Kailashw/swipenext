import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../data/models/models.dart';
import '../../../data/recommendation_engine.dart';
import 'media_swipe_card.dart';

/// Card stack with four gestures on the top card:
/// right = watched, left = not interested, up = snooze, double tap = save.
///
/// Built only from [GestureDetector], [AnimatedContainer] and transforms.
/// Buttons can drive the same animations through [SwipeDeckState.trigger].
class SwipeDeck extends StatefulWidget {
  const SwipeDeck({
    super.key,
    required this.cards,
    required this.onSwiped,
    this.onInfo,
    this.canPerform,
  });

  /// Ranked cards; the first one is on top.
  final List<DeckCard> cards;

  /// Called once the card has left the screen.
  final void Function(DeckCard card, SwipeAction action) onSwiped;

  final void Function(DeckCard card)? onInfo;

  /// Return false to refuse an action (the card then springs back).
  final bool Function(DeckCard card, SwipeAction action)? canPerform;

  @override
  State<SwipeDeck> createState() => SwipeDeckState();
}

class SwipeDeckState extends State<SwipeDeck> {
  static const Duration _settle = Duration(milliseconds: 260);
  static const double _horizontalThreshold = 96;
  static const double _verticalThreshold = 110;
  static const double _flingVelocity = 850;

  Offset _offset = Offset.zero;
  bool _dragging = false;
  Size _size = Size.zero;

  /// Action whose exit animation is running.
  SwipeAction? _exiting;

  /// True while the save burst plays, before the card leaves.
  bool _bursting = false;

  bool get isBusy => _exiting != null;

  String? _topId(SwipeDeck deck) =>
      deck.cards.isEmpty ? null : deck.cards.first.item.id;

  @override
  void didUpdateWidget(SwipeDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different card is on top (swipe finished, undo, or filters changed):
    // drop any drag or exit that belonged to the previous one.
    if (_topId(oldWidget) != _topId(widget)) {
      _offset = Offset.zero;
      _dragging = false;
      _exiting = null;
      _bursting = false;
    }
  }

  /// Plays the animation for [action] on the top card, then reports it.
  void trigger(SwipeAction action) {
    if (_exiting != null || widget.cards.isEmpty) return;
    final card = widget.cards.first;

    if (!(widget.canPerform?.call(card, action) ?? true)) {
      setState(() {
        _dragging = false;
        _offset = Offset.zero;
      });
      return;
    }

    setState(() {
      _dragging = false;
      _exiting = action;
      if (action == SwipeAction.saved) {
        // The burst plays first; the card leaves when it finishes.
        _bursting = true;
        _offset = Offset.zero;
      } else {
        _offset = _exitTarget(action);
      }
    });
  }

  Offset _exitTarget(SwipeAction action) {
    final width = _size.width == 0 ? 400.0 : _size.width;
    final height = _size.height == 0 ? 700.0 : _size.height;
    return switch (action) {
      SwipeAction.watched => Offset(width * 1.6, _offset.dy),
      SwipeAction.notInterested => Offset(-width * 1.6, _offset.dy),
      SwipeAction.snoozed => Offset(_offset.dx, -height * 1.4),
      // Towards the Saved tab in the bottom-left corner.
      SwipeAction.saved => Offset(-width * 0.7, height * 1.3),
    };
  }

  void _onBurstEnd() {
    if (!mounted || !_bursting) return;
    setState(() {
      _bursting = false;
      _offset = _exitTarget(SwipeAction.saved);
    });
  }

  void _onTopAnimationEnd() {
    final action = _exiting;
    if (action == null || _bursting || widget.cards.isEmpty) return;
    final card = widget.cards.first;
    setState(() {
      _exiting = null;
      _offset = Offset.zero;
    });
    widget.onSwiped(card, action);
  }

  void _onPanStart(DragStartDetails details) {
    if (_exiting != null) return;
    setState(() => _dragging = true);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_exiting != null || !_dragging) return;
    setState(() => _offset += details.delta);
  }

  void _onPanEnd(DragEndDetails details) {
    if (_exiting != null || !_dragging) return;
    final velocity = details.velocity.pixelsPerSecond;
    final mostlyVertical = _offset.dy.abs() > _offset.dx.abs();

    SwipeAction? action;
    if (mostlyVertical) {
      if (_offset.dy < -_verticalThreshold || velocity.dy < -_flingVelocity) {
        action = SwipeAction.snoozed;
      }
    } else if (_offset.dx > _horizontalThreshold ||
        (velocity.dx > _flingVelocity && _offset.dx > 0)) {
      action = SwipeAction.watched;
    } else if (_offset.dx < -_horizontalThreshold ||
        (velocity.dx < -_flingVelocity && _offset.dx < 0)) {
      action = SwipeAction.notInterested;
    }

    if (action == null) {
      // Not far enough: spring back to the centre.
      setState(() {
        _dragging = false;
        _offset = Offset.zero;
      });
    } else {
      trigger(action);
    }
  }

  /// Stamp to draw on the top card for the current drag or exit.
  (SwipeAction?, double) get _stamp {
    final exiting = _exiting;
    if (exiting != null) {
      return exiting == SwipeAction.saved ? (null, 0) : (exiting, 1);
    }
    final dx = _offset.dx;
    final dy = _offset.dy;
    if (dy < 0 && dy.abs() > dx.abs()) {
      return (SwipeAction.snoozed, (dy.abs() / _verticalThreshold).clamp(0, 1));
    }
    if (dx > 0) {
      return (SwipeAction.watched, (dx / _horizontalThreshold).clamp(0, 1));
    }
    if (dx < 0) {
      return (
        SwipeAction.notInterested,
        (dx.abs() / _horizontalThreshold).clamp(0, 1),
      );
    }
    return (null, 0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        final visible = widget.cards.take(3).toList();

        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            // Painted back to front, so the top card is last.
            for (var depth = visible.length - 1; depth >= 0; depth--)
              _buildLayer(visible[depth], depth),
          ],
        );
      },
    );
  }

  Widget _buildLayer(DeckCard card, int depth) {
    final isTop = depth == 0;

    final Matrix4 transform;
    if (isTop) {
      final width = _size.width == 0 ? 400.0 : _size.width;
      transform = Matrix4.translationValues(_offset.dx, _offset.dy, 0)
        ..rotateZ((_offset.dx / width) * 0.32);
    } else {
      final scale = 1 - depth * 0.05;
      // Far enough down that a sliver of each card shows under the one above.
      transform = Matrix4.translationValues(0, depth * 22.0, 0)
          .multiplied(Matrix4.diagonal3Values(scale, scale, 1));
    }

    final (stampAction, stampOpacity) = isTop ? _stamp : (null, 0.0);

    // Every layer is an AnimatedContainer with a stable key, so when the top
    // card leaves, the next one glides forward instead of jumping.
    return AnimatedContainer(
      key: ValueKey(card.item.id),
      duration: isTop && _dragging ? Duration.zero : _settle,
      curve: Curves.easeOutCubic,
      transform: transform,
      transformAlignment: Alignment.center,
      onEnd: isTop ? _onTopAnimationEnd : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MediaSwipeCard(
            card: card,
            stampAction: stampAction,
            stampOpacity: stampOpacity.toDouble(),
            onPanStart: isTop ? _onPanStart : null,
            onPanUpdate: isTop ? _onPanUpdate : null,
            onPanEnd: isTop ? _onPanEnd : null,
            onDoubleTap: isTop ? () => trigger(SwipeAction.saved) : null,
            onInfo: isTop && widget.onInfo != null
                ? () => widget.onInfo!(card)
                : null,
          ),
          if (isTop && _bursting)
            ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: _SaveBurst(onEnd: _onBurstEnd),
            ),
        ],
      ),
    );
  }
}

/// Bookmark that pops in and fades, with a ring of small hearts flying out.
class _SaveBurst extends StatelessWidget {
  const _SaveBurst({required this.onEnd});

  final VoidCallback onEnd;

  static const List<Alignment> _directions = [
    Alignment(-1, -0.6),
    Alignment(1, -0.6),
    Alignment(-0.8, 0.7),
    Alignment(0.8, 0.7),
    Alignment(0, -1),
    Alignment(0, 1),
  ];

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 520),
        onEnd: onEnd,
        builder: (context, t, _) {
          final pop = Curves.easeOutBack.transform((t / 0.55).clamp(0, 1));
          final fade = t < 0.7 ? 1.0 : (1 - (t - 0.7) / 0.3).clamp(0.0, 1.0);
          final spread = Curves.easeOut.transform(t);

          return Opacity(
            opacity: fade,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: AppColors.saved.withValues(alpha: 0.14 * fade),
                ),
                for (final direction in _directions)
                  Align(
                    alignment: Alignment(
                      direction.x * 0.55 * spread,
                      direction.y * 0.38 * spread - 0.05,
                    ),
                    child: Icon(
                      Icons.favorite,
                      size: 22 + 10 * spread,
                      color: AppColors.saved.withValues(alpha: 0.9),
                    ),
                  ),
                Align(
                  alignment: const Alignment(0, -0.05),
                  child: Transform.scale(
                    scale: 0.4 + 0.6 * pop,
                    child: const Icon(
                      Icons.bookmark_rounded,
                      size: 130,
                      color: AppColors.saved,
                      shadows: [
                        Shadow(color: Colors.black54, blurRadius: 24),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
