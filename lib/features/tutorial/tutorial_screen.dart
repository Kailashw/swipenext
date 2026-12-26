import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/theme.dart';

/// A short tour of how the app works: the four swipe actions, the details
/// sheet and the watchlist.
///
/// New users see it once, right after onboarding. Anyone can open it again
/// from Profile. It only explains; nothing on it changes any data.
class TutorialScreen extends ConsumerStatefulWidget {
  const TutorialScreen({super.key});

  @override
  ConsumerState<TutorialScreen> createState() => _TutorialScreenState();
}

class _TutorialScreenState extends ConsumerState<TutorialScreen> {
  static const int _pageCount = 3;

  final PageController _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    _pages.animateToPage(
      page,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  /// Leaves the tour: back to Profile when it was opened from there,
  /// otherwise on to Discover. Either way it does not come back by itself.
  Future<void> _finish() async {
    await ref.read(tutorialPendingProvider.notifier).done();
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _page == _pageCount - 1;

    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(_page - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(child: _Dots(page: _page, count: _pageCount)),
                    TextButton(
                      onPressed: _finish,
                      child: Text(isLast ? 'Close' : 'Skip'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (page) => setState(() => _page = page),
                  children: const [
                    _SwipePage(),
                    _DetailsPage(),
                    _WatchlistPage(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: isLast ? _finish : () => _goTo(_page + 1),
                    child: Text(isLast ? 'Got it' : 'Next'),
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

class _Dots extends StatelessWidget {
  const _Dots({required this.page, required this.count});

  final int page;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${page + 1} of $count',
      child: Row(
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(right: 6),
              height: 6,
              width: i == page ? 22 : 6,
              decoration: BoxDecoration(
                color: i == page ? AppColors.gold : AppColors.surfaceHigh,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// One page of the tour: a picture, a heading, a line of text and a few
/// points. Scrolls on small screens and with large text.
class _TourPage extends StatelessWidget {
  const _TourPage({
    required this.picture,
    required this.title,
    required this.subtitle,
    required this.points,
  });

  final Widget picture;
  final String title;
  final String subtitle;
  final List<_Point> points;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(child: picture),
          const SizedBox(height: 28),
          Text(
            title,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 15, color: AppColors.textMuted),
          ),
          const SizedBox(height: 20),
          for (final point in points) point,
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.5)),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SwipePage extends StatelessWidget {
  const _SwipePage();

  @override
  Widget build(BuildContext context) {
    return const _TourPage(
      picture: _SwipePicture(),
      title: 'Swipe to sort',
      subtitle: 'One title at a time. Each swipe teaches the app your taste.',
      points: [
        _Point(
          icon: Icons.check_rounded,
          color: AppColors.watched,
          title: 'Swipe right: Watched',
          text: "You've seen it. You can add a quick rating.",
        ),
        _Point(
          icon: Icons.close_rounded,
          color: AppColors.hide,
          title: 'Swipe left: Not interested',
          text: "It won't be shown again.",
        ),
        _Point(
          icon: Icons.schedule_rounded,
          color: AppColors.later,
          title: 'Swipe up: Skip for now',
          text: 'It comes back later.',
        ),
        _Point(
          icon: Icons.bookmark_add_rounded,
          color: AppColors.saved,
          title: 'Double tap: Save',
          text: 'It goes to your watchlist.',
        ),
      ],
    );
  }
}

/// A card with an arrow for each direction it can be swiped.
class _SwipePicture extends StatelessWidget {
  const _SwipePicture();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 250,
        height: 190,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 104,
              height: 140,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF3D4A9A), Color(0xFF0E1130)],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white24),
              ),
              child: const Icon(
                Icons.bookmark_add_rounded,
                color: AppColors.saved,
                size: 34,
              ),
            ),
            const Positioned(
              left: 0,
              child: _Arrow(
                icon: Icons.arrow_back_rounded,
                mark: Icons.close_rounded,
                color: AppColors.hide,
              ),
            ),
            const Positioned(
              right: 0,
              child: _Arrow(
                icon: Icons.arrow_forward_rounded,
                mark: Icons.check_rounded,
                color: AppColors.watched,
                markFirst: false,
              ),
            ),
            const Positioned(
              top: 0,
              child: Icon(
                Icons.arrow_upward_rounded,
                color: AppColors.later,
                size: 26,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.icon,
    required this.mark,
    required this.color,
    this.markFirst = true,
  });

  final IconData icon;
  final IconData mark;
  final Color color;
  final bool markFirst;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color),
      ),
      child: Icon(mark, color: color, size: 18),
    );
    final arrow = Icon(icon, color: color, size: 24);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: markFirst
          ? [badge, const SizedBox(width: 4), arrow]
          : [arrow, const SizedBox(width: 4), badge],
    );
  }
}

class _DetailsPage extends StatelessWidget {
  const _DetailsPage();

  @override
  Widget build(BuildContext context) {
    return const _TourPage(
      picture: _IconPicture(
        icon: Icons.info_outline_rounded,
        color: AppColors.gold,
      ),
      title: 'Look before you swipe',
      subtitle: 'Not sure about a title? Open it first.',
      points: [
        _Point(
          icon: Icons.info_outline_rounded,
          color: AppColors.gold,
          title: 'Tap the info button',
          text: 'See the synopsis, the cast and where to watch it in your '
              'country.',
        ),
        _Point(
          icon: Icons.tune_rounded,
          color: AppColors.gold,
          title: 'Filter the deck',
          text: 'Use the chips above the card for language, type, genre, '
              'rating and year.',
        ),
        _Point(
          icon: Icons.undo_rounded,
          color: Colors.white70,
          title: 'Changed your mind?',
          text: 'Undo brings back the card you just swiped. The buttons '
              'under the card do the same as the swipes.',
        ),
      ],
    );
  }
}

class _WatchlistPage extends StatelessWidget {
  const _WatchlistPage();

  @override
  Widget build(BuildContext context) {
    return const _TourPage(
      picture: _IconPicture(
        icon: Icons.bookmark_rounded,
        color: AppColors.saved,
      ),
      title: 'Your watchlist',
      subtitle: 'Everything you save waits in the Saved tab.',
      points: [
        _Point(
          icon: Icons.casino_outlined,
          color: AppColors.gold,
          title: 'Pick for Tonight',
          text: "Can't decide? Let the app choose one title from your "
              'watchlist.',
        ),
        _Point(
          icon: Icons.ios_share_rounded,
          color: AppColors.saved,
          title: 'Share your list',
          text: 'Send your watchlist as a link, a QR code or a picture.',
        ),
        _Point(
          icon: Icons.person_outline_rounded,
          color: Colors.white70,
          title: 'Make it yours',
          text: 'Change languages, genres and types in Profile. This '
              'tutorial is there too.',
        ),
      ],
    );
  }
}

class _IconPicture extends StatelessWidget {
  const _IconPicture({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 132,
        height: 132,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.12),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Icon(icon, color: color, size: 60),
      ),
    );
  }
}
