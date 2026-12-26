// Renders the launcher icons from the BrandMark widget.
//
//   flutter test tool/render_icons.dart
//
// Writes the Android mipmaps and store/icon-512.png. Run it again after
// changing BrandMark.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:swipenext/core/brand_mark.dart';
import 'package:swipenext/core/theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _res = 'android/app/src/main/res';

/// Android density buckets and their scale relative to mdpi.
const _densities = {
  'mdpi': 1.0,
  'hdpi': 1.5,
  'xhdpi': 2.0,
  'xxhdpi': 3.0,
  'xxxhdpi': 4.0,
};

/// Adaptive-icon foreground: a 108dp transparent canvas. Launchers crop to
/// the middle 66dp at most, so the mark is kept within about 60dp.
Widget _foreground() => const SizedBox.square(
      dimension: 108,
      child: Center(
        child: SizedBox(
          width: 62,
          height: 62,
          child: FittedBox(child: BrandMark()),
        ),
      ),
    );

/// Complete icon for Android 7 and older, and for the Play Store listing.
Widget _fullIcon({required double radius}) => Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const RadialGradient(
          center: Alignment(0, -0.2),
          radius: 0.9,
          colors: [Color(0xFF3A1B24), Color(0xFF14101C), AppColors.background],
        ),
      ),
      child: const Center(
        child: SizedBox(
          width: 38,
          height: 38,
          child: FittedBox(child: BrandMark()),
        ),
      ),
    );

void main() {
  testWidgets('render launcher icons', (tester) async {
    // Tests draw icons as boxes unless the icon font is loaded by hand.
    final flutterRoot = Platform.environment['FLUTTER_ROOT']!;
    final font = File(
      '$flutterRoot/bin/cache/artifacts/material_fonts/'
      'MaterialIcons-Regular.otf',
    ).readAsBytesSync();
    await tester.runAsync(() async {
      final loader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(font)));
      await loader.load();
    });

    Future<void> render(Widget child, double pixelRatio, String path) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: RepaintBoundary(key: key, child: child)),
        ),
      );
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: pixelRatio);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File(path)..createSync(recursive: true);
        file.writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    for (final MapEntry(key: name, value: scale) in _densities.entries) {
      await render(
        _foreground(),
        scale,
        '$_res/mipmap-$name/ic_launcher_foreground.png',
      );
      await render(
        _fullIcon(radius: 10),
        scale,
        '$_res/mipmap-$name/ic_launcher.png',
      );
    }
    // Google Play applies its own corner mask, so this one is square.
    await render(_fullIcon(radius: 0), 512 / 48, 'store/icon-512.png');
  });
}
