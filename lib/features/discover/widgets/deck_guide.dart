import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme.dart';

/// The first-use guide laid over Discover: what each swipe does and where
/// the three tabs lead. Shown once for Films and once for Books, each with
/// its own wording, and closed with "Got it".
///
/// It covers the Discover tab only, so the tab bar under it stays visible
/// and the arrows at the bottom point at the real tabs.
class DeckGuide extends ConsumerWidget {
  const DeckGuide({super.key, required this.deck});

  final DeckKind deck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = deck == DeckKind.books;
    final canSwitch = ref.watch(booksEnabledProvider);

    return Material(
      color: AppColors.background.withValues(alpha: 0.96),
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Column(
                  children: [
                    Text(
                      books ? 'How Books works' : 'How Films works',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Swipe the card, or use the buttons under it.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 24),
                    _SwipePicture(books: books),
                    const SizedBox(height: 24),
                    const _Tip(
                      icon: Icons.info_outline_rounded,
                      text:
                          'Tap the info button on a card to read more '
                          'before you decide.',
                    ),
                    _Tip(
                      icon: Icons.tune_rounded,
                      text: books
                          ? 'You see everything until you filter. Use the chips at the '
                                'top to pick genres or languages.'
                          : 'You see everything until you filter. Use the chips at the '
                                'top to pick languages, types or genres.',
                    ),
                    if (canSwitch)
                      _Tip(
                        icon: books
                            ? Icons.movie_outlined
                            : Icons.menu_book_outlined,
                        text: books
                            ? 'Switch back to Films with the toggle at the '
                                  'top.'
                            : 'Switch to Books with the toggle at the top.',
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () =>
                      ref.read(deckGuidesSeenProvider.notifier).markSeen(deck),
                  child: const Text('Got it'),
                ),
              ),
            ),
            _TabsHint(books: books),
          ],
        ),
      ),
    );
  }
}

/// A card in the middle with one labelled arrow for each swipe.
class _SwipePicture extends StatelessWidget {
  const _SwipePicture({required this.books});

  final bool books;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const _Tag(
          icon: Icons.schedule_rounded,
          color: AppColors.later,
          gesture: 'Swipe up',
          meaning: 'Later',
        ),
        const ExcludeSemantics(
          child: Icon(
            Icons.arrow_upward_rounded,
            color: AppColors.later,
            size: 24,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Expanded(
              child: _Tag(
                icon: Icons.close_rounded,
                color: AppColors.hide,
                gesture: 'Swipe left',
                meaning: 'Not interested',
              ),
            ),
            const ExcludeSemantics(
              child: Icon(
                Icons.arrow_back_rounded,
                color: AppColors.hide,
                size: 24,
              ),
            ),
            const SizedBox(width: 4),
            ExcludeSemantics(
              child: Container(
                width: 92,
                height: 124,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF3D4A9A), Color(0xFF0E1130)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white24),
                ),
                child: Icon(
                  books ? Icons.menu_book_rounded : Icons.movie_rounded,
                  color: Colors.white54,
                  size: 32,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const ExcludeSemantics(
              child: Icon(
                Icons.arrow_forward_rounded,
                color: AppColors.watched,
                size: 24,
              ),
            ),
            Expanded(
              child: _Tag(
                icon: Icons.check_rounded,
                color: AppColors.watched,
                gesture: 'Swipe right',
                meaning: books ? 'Read' : 'Watched',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _Tag(
          icon: Icons.bookmark_add_rounded,
          color: AppColors.saved,
          gesture: 'Double tap',
          meaning: books ? 'Want to read' : 'Save',
        ),
      ],
    );
  }
}

/// One swipe: its badge, what it means and how to do it.
class _Tag extends StatelessWidget {
  const _Tag({
    required this.icon,
    required this.color,
    required this.gesture,
    required this.meaning,
  });

  final IconData icon;
  final Color color;
  final String gesture;
  final String meaning;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.14),
              border: Border.all(color: color),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 4),
          Text(
            meaning,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            gesture,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.gold, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 14, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// Three columns that line up with the three tabs below the guide.
class _TabsHint extends StatelessWidget {
  const _TabsHint({required this.books});

  final bool books;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _TabHint(
            name: 'Saved',
            what: books ? 'Your reading list' : 'Your watchlist',
          ),
          const _TabHint(name: 'Discover', what: 'You are here'),
          const _TabHint(name: 'Profile', what: 'Stats and settings'),
        ],
      ),
    );
  }
}

class _TabHint extends StatelessWidget {
  const _TabHint({required this.name, required this.what});

  final String name;
  final String what;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        label: '$name tab: $what',
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                what,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Icon(
                Icons.arrow_downward_rounded,
                color: AppColors.gold,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
