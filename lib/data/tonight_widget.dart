import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';

import '../core/safe_url.dart';
import 'models/models.dart';
import 'tmdb_media_repository.dart';

/// One title as the home screen widget shows it.
class TonightPick {
  const TonightPick({
    required this.id,
    required this.title,
    required this.meta,
    required this.posterUrl,
  });

  final String id;
  final String title;
  final String meta;
  final String posterUrl;
}

/// Keeps the "Pick for Tonight" home screen widget supplied with titles.
///
/// The app hands the widget a few watchlist titles; the widget shows one and
/// moves on each day by itself. There is no server and no notification.
class TonightWidget {
  TonightWidget({this.fetchPoster});

  /// Most titles handed to the widget: a week of daily picks. Must match
  /// `MAX_PICKS` in TonightWidgetProvider.kt.
  static const int maxPicks = 7;

  static const String androidProvider = 'TonightWidgetProvider';

  /// Returns the image file for a poster address. Replaceable in tests.
  final Future<File> Function(String url)? fetchPoster;

  String? _lastSignature;

  /// What the widget should hold for [watchlist] (newest first). Nothing is
  /// shown to someone who is signed out.
  @visibleForTesting
  static List<TonightPick> picksFor(
    List<MediaItem> watchlist, {
    required bool signedIn,
  }) {
    if (!signedIn) return const [];
    return [
      for (final item in watchlist.take(maxPicks))
        TonightPick(
          id: item.id,
          title: item.title,
          meta: [
            if (item.year > 0) '${item.year}',
            item.type.label,
            if (item.rating > 0) '★ ${item.rating.toStringAsFixed(1)}',
          ].join(' • '),
          posterUrl: item.posterUrl,
        ),
    ];
  }

  /// Sends the current picks to the widget. Safe to call often: it does
  /// nothing when the picks have not changed, and never throws.
  Future<void> update(
    List<MediaItem> watchlist, {
    required bool signedIn,
  }) async {
    final picks = picksFor(watchlist, signedIn: signedIn);
    final signature = picks.map((p) => '${p.id}|${p.posterUrl}').join('\n');
    if (signature == _lastSignature) return;
    _lastSignature = signature;

    try {
      final folder = await _posterFolder();
      await HomeWidget.saveWidgetData<int>('tonight_count', picks.length);
      for (var i = 0; i < maxPicks; i++) {
        final pick = i < picks.length ? picks[i] : null;
        await HomeWidget.saveWidgetData<String>(
          'tonight_title_$i',
          pick?.title,
        );
        await HomeWidget.saveWidgetData<String>('tonight_meta_$i', pick?.meta);
        final file = File('${folder.path}/poster_$i.jpg');
        final saved = pick == null ? false : await _savePoster(pick, file);
        if (!saved && file.existsSync()) file.deleteSync();
        await HomeWidget.saveWidgetData<String>(
          'tonight_poster_$i',
          saved ? file.path : null,
        );
      }
      await HomeWidget.updateWidget(androidName: androidProvider);
    } catch (_) {
      // The widget is optional, and absent on platforms without one. Let the
      // next change try again.
      _lastSignature = null;
    }
  }

  Future<Directory> _posterFolder() async {
    final support = await getApplicationSupportDirectory();
    final folder = Directory('${support.path}/tonight_widget');
    if (!folder.existsSync()) folder.createSync(recursive: true);
    return folder;
  }

  /// Copies the poster into the app's own files so the widget can show it
  /// without going online. Only https addresses are fetched.
  Future<bool> _savePoster(TonightPick pick, File target) async {
    final url = parseHttpsUrl(
      TmdbMediaRepository.resizePoster(pick.posterUrl, 'w342'),
    );
    if (url == null) return false;
    try {
      final fetch = fetchPoster ?? DefaultCacheManager().getSingleFile;
      final source = await fetch(url.toString()).timeout(
        const Duration(seconds: 8),
      );
      await source.copy(target.path);
      return true;
    } catch (_) {
      return false;
    }
  }
}
