import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../data/recommendation_engine.dart';
import 'widgets/deck_guide.dart';
import '../shell/deck_toggle.dart';
import 'widgets/filter_bar.dart';
import 'widgets/media_details_sheet.dart';
import 'widgets/swipe_deck.dart';

/// One swipe that can still be undone.
class _UndoEntry {
  const _UndoEntry({required this.card, required this.previous});

  final DeckCard card;

  /// What the library held for this title before the swipe (an expired
  /// snooze, usually nothing).
  final LibraryEntry? previous;
}

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  static const Duration _pillDuration = Duration(milliseconds: 1500);
  static const int _maxUndo = 20;

  final GlobalKey<SwipeDeckState> _deckKey = GlobalKey<SwipeDeckState>();
  final List<_UndoEntry> _undoStack = [];

  Timer? _pillTimer;

  /// Title waiting for an optional quick rating.
  MediaItem? _rateTarget;

  /// Short confirmation text, e.g. after saving.
  String? _pillMessage;

  @override
  void dispose() {
    _pillTimer?.cancel();
    super.dispose();
  }

  void _showPill({MediaItem? rateTarget, String? message}) {
    _pillTimer?.cancel();
    setState(() {
      _rateTarget = rateTarget;
      _pillMessage = message;
    });
    _pillTimer = Timer(_pillDuration, _hidePill);
  }

  void _hidePill() {
    _pillTimer?.cancel();
    if (!mounted || (_rateTarget == null && _pillMessage == null)) return;
    setState(() {
      _rateTarget = null;
      _pillMessage = null;
    });
  }

  void _onSwiped(DeckCard card, SwipeAction action) {
    final library = ref.read(libraryProvider.notifier);

    _undoStack.add(
      _UndoEntry(card: card, previous: library.entryFor(card.item.id)),
    );
    if (_undoStack.length > _maxUndo) _undoStack.removeAt(0);

    // Keep the card that is already visible underneath on top after re-rank.
    ref.read(deckProvider.notifier).pinNextCard();
    unawaited(library.record(card.item, action));

    switch (action) {
      case SwipeAction.watched:
        _showPill(rateTarget: card.item);
      case SwipeAction.saved:
        _showPill(
          message: card.item.type.isBook
              ? '🔖 Added to Want to read'
              : '🔖 Saved to Watchlist',
        );
      case SwipeAction.snoozed:
        _showPill(message: '⏳ Back in 3 weeks');
      case SwipeAction.notInterested:
        _showPill(message: '🚫 Hidden');
    }
  }

  void _rate(QuickRating rating) {
    final target = _rateTarget;
    if (target == null) return;
    unawaited(ref.read(libraryProvider.notifier).setRating(target.id, rating));
    _showPill(message: '${rating.emoji} Rated ${rating.label}');
  }

  void _undo() {
    if (_undoStack.isEmpty || (_deckKey.currentState?.isBusy ?? false)) return;
    final entry = _undoStack.removeLast();
    _hidePill();
    ref.read(deckProvider.notifier).pinCard(entry.card.item.id);
    unawaited(
      ref
          .read(libraryProvider.notifier)
          .restore(entry.card.item.id, entry.previous),
    );
    setState(() {});
  }

  void _trigger(SwipeAction action) => _deckKey.currentState?.trigger(action);

  Future<void> _releaseSnoozed() async {
    final released = await ref.read(libraryProvider.notifier).clearSnoozes();
    showAppToast(
      released == 0
          ? 'No snoozed titles to bring back'
          : 'Brought back $released snoozed title${released == 1 ? '' : 's'}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final deck = ref.watch(deckProvider);
    final hasCards = deck.cards.isNotEmpty;
    final books = ref.watch(currentDeckProvider) == DeckKind.books;
    // A swipe made in one deck cannot be undone from the other.
    ref.listen(currentDeckProvider, (_, _) {
      _undoStack.clear();
      _hidePill();
    });

    final currentDeck = books ? DeckKind.books : DeckKind.films;
    final showGuide = !ref.watch(deckGuidesSeenProvider).contains(currentDeck);

    return Stack(
      children: [
        _buildScreen(deck, hasCards, books),
        // The first time a deck is opened, explain it over the real screen.
        if (showGuide) Positioned.fill(child: DeckGuide(deck: currentDeck)),
      ],
    );
  }

  Widget _buildScreen(DeckState deck, bool hasCards, bool books) {
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
            child: Row(
              children: [
                Icon(
                  books ? Icons.menu_book_rounded : Icons.movie_filter_rounded,
                  color: AppColors.gold,
                ),
                const SizedBox(width: 10),
                const Text(
                  'Discover',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                ),
                const Spacer(),
                const DeckToggle(),
              ],
            ),
          ),
          const DiscoverFilterBar(),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 26),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: _buildDeckArea(deck)),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: -18,
                    child: Center(child: _buildPill()),
                  ),
                ],
              ),
            ),
          ),
          _ActionRow(
            enabled: hasCards,
            canUndo: _undoStack.isNotEmpty,
            onUndo: _undo,
            onAction: _trigger,
            books: books,
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _buildDeckArea(DeckState deck) {
    if (deck.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (deck.error != null) {
      return _DeckMessage(
        icon: Icons.cloud_off_rounded,
        title: ref.read(currentDeckProvider) == DeckKind.books
            ? 'Could not load books'
            : 'Could not load titles',
        body: 'Check your connection and try again.',
        primaryLabel: 'Retry',
        onPrimary: ref.read(deckProvider.notifier).reload,
      );
    }
    if (deck.cards.isEmpty) {
      return _DeckMessage(
        icon: Icons.check_circle_outline_rounded,
        title: 'You are all caught up',
        body:
            'Nothing left for these filters. Widen them, or bring back '
            'the titles you skipped for later.',
        primaryLabel: 'Clear filters',
        onPrimary: ref
            .read(filtersProviderFor(ref.read(currentDeckProvider)).notifier)
            .clear,
        secondaryLabel: 'Bring back snoozed',
        onSecondary: _releaseSnoozed,
      );
    }
    return SwipeDeck(
      key: _deckKey,
      cards: deck.cards,
      onSwiped: _onSwiped,
      onInfo: (card) => showMediaDetailsSheet(context, card.item),
    );
  }

  Widget _buildPill() {
    final Widget child;
    if (_rateTarget != null) {
      child = _PillShell(
        key: ValueKey('rate-${_rateTarget!.id}'),
        // Scales down on narrow phones instead of overflowing.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final rating in QuickRating.values)
                TextButton(
                  onPressed: () => _rate(rating),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 40),
                  ),
                  child: Text('${rating.emoji} ${rating.label}'),
                ),
            ],
          ),
        ),
      );
    } else if (_pillMessage != null) {
      child = _PillShell(
        key: ValueKey('msg-$_pillMessage'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            _pillMessage!,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    } else {
      child = const SizedBox.shrink(key: ValueKey('none'));
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.9, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

class _PillShell extends StatelessWidget {
  const _PillShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceHigh,
      elevation: 8,
      shadowColor: Colors.black,
      shape: StadiumBorder(
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _DeckMessage extends StatelessWidget {
  const _DeckMessage({
    required this.icon,
    required this.title,
    required this.body,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String body;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: AppColors.gold),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMuted, height: 1.4),
            ),
            const SizedBox(height: 22),
            FilledButton(onPressed: onPrimary, child: Text(primaryLabel)),
            if (secondaryLabel != null) ...[
              const SizedBox(height: 10),
              TextButton(onPressed: onSecondary, child: Text(secondaryLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Buttons that drive the same four actions as the gestures, plus undo.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.enabled,
    required this.canUndo,
    required this.onUndo,
    required this.onAction,
    this.books = false,
  });

  /// True on the Books deck, where the actions are named for reading.
  final bool books;
  final bool enabled;
  final bool canUndo;
  final VoidCallback onUndo;
  final ValueChanged<SwipeAction> onAction;

  @override
  Widget build(BuildContext context) {
    VoidCallback? action(SwipeAction a) => enabled ? () => onAction(a) : null;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _RoundButton(
          icon: Icons.undo_rounded,
          color: Colors.white70,
          tooltip: 'Undo',
          size: 44,
          onPressed: canUndo ? onUndo : null,
        ),
        _RoundButton(
          icon: Icons.close_rounded,
          color: AppColors.hide,
          tooltip: 'Not interested',
          onPressed: action(SwipeAction.notInterested),
        ),
        _RoundButton(
          icon: Icons.schedule_rounded,
          color: AppColors.later,
          tooltip: 'Skip for now',
          size: 48,
          onPressed: action(SwipeAction.snoozed),
        ),
        _RoundButton(
          icon: Icons.bookmark_add_rounded,
          color: AppColors.saved,
          tooltip: books ? 'Want to read' : 'Save to watchlist',
          size: 48,
          onPressed: action(SwipeAction.saved),
        ),
        _RoundButton(
          icon: Icons.check_rounded,
          color: AppColors.watched,
          tooltip: books ? 'Read' : 'Watched',
          onPressed: action(SwipeAction.watched),
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onPressed,
    this.size = 56,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final active = onPressed != null;
    final tint = active ? color : Colors.white24;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.surface,
        shape: CircleBorder(
          side: BorderSide(color: tint.withValues(alpha: 0.6)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: tint, size: size * 0.48),
          ),
        ),
      ),
    );
  }
}
