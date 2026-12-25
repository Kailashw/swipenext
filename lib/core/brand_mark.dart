import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The CineSwipe mark: three fanned cards, the gold one in front.
///
/// Drawn in code so the sign-in screen and the launcher icon (rendered from
/// this widget by `tool/render_icons.dart`) cannot drift apart.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key});

  /// Size the mark is designed at. Wrap it in a [FittedBox] to scale it.
  static const Size designSize = Size(190, 150);

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: designSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          _tiltedCard(-0.22, const Offset(-44, 10), const Color(0xFF7A2E3A)),
          _tiltedCard(0.22, const Offset(44, 10), const Color(0xFF2E4A7A)),
          _tiltedCard(0, Offset.zero, AppColors.gold, icon: true),
        ],
      ),
    );
  }

  Widget _tiltedCard(
    double angle,
    Offset offset,
    Color color, {
    bool icon = false,
  }) {
    return Transform.translate(
      offset: offset,
      child: Transform.rotate(
        angle: angle,
        child: Container(
          width: 92,
          height: 132,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color, Color.lerp(color, Colors.black, 0.55)!],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 18,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: icon
              ? const Icon(
                  Icons.movie_filter_rounded,
                  size: 44,
                  color: Color(0xFF1B1400),
                )
              : null,
        ),
      ),
    );
  }
}
