import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/brand_mark.dart';
import '../../core/theme.dart';
import '../../core/toast.dart';
import '../../data/models/models.dart';
import '../../data/shared_list.dart';
import '../../data/tmdb_media_repository.dart';

/// Lets the user send their watchlist as a link, a QR code or a picture.
/// Everything is made on the phone; nothing is uploaded by the app.
Future<void> showShareListSheet(
  BuildContext context,
  List<MediaItem> watchlist,
) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ShareListSheet(watchlist: watchlist),
    );

class ShareListSheet extends ConsumerStatefulWidget {
  const ShareListSheet({super.key, required this.watchlist});

  /// Newest first.
  final List<MediaItem> watchlist;

  @override
  ConsumerState<ShareListSheet> createState() => _ShareListSheetState();
}

class _ShareListSheetState extends ConsumerState<ShareListSheet> {
  final GlobalKey _cardKey = GlobalKey();
  bool _busy = false;
  bool _postersReady = false;

  /// The titles the link carries, in the same order as [_refs].
  late final List<MediaItem> _shareable;
  late final List<SharedTitleRef> _refs;
  late final Uri? _link;
  late final List<MediaItem> _cardTitles;

  @override
  void initState() {
    super.initState();
    _refs = SharedList.refsFor(widget.watchlist);
    final ids = {for (final r in _refs) r.mediaId};
    final seen = <String>{};
    _shareable = [
      for (final item in widget.watchlist)
        if (ids.contains(item.id) && seen.add(item.id)) item,
    ];
    _link = SharedList.linkFor(_refs);
    _cardTitles = widget.watchlist.take(ShareCard.maxPosters).toList();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_postersReady) unawaited(_loadPosters());
  }

  /// The picture is captured from what is on screen, so the posters must be
  /// in memory first. A poster that fails to load keeps its text fallback.
  Future<void> _loadPosters() async {
    await Future.wait([
      for (final item in _cardTitles)
        if (item.posterUrl.isNotEmpty)
          precacheImage(
            CachedNetworkImageProvider(ShareCard.posterUrlFor(item)),
            context,
            onError: (_, _) {},
          ),
    ]);
    if (mounted) setState(() => _postersReady = true);
  }

  Future<void> _shareLink() async {
    final link = _link;
    if (link == null || _busy) return;
    setState(() => _busy = true);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: SharedList.messageFor(_shareable, link),
          subject: 'My SwipeNext watchlist',
        ),
      );
    } on Exception {
      showAppToast('Could not open the share menu');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('card not laid out');
      // The preview is small; scale the capture up to the full card size.
      final image = await boundary.toImage(
        pixelRatio: ShareCard.size.width / boundary.size.width,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('no image data');

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/swipenext-watchlist.png');
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: 'My SwipeNext watchlist',
        ),
      );
    } on Exception {
      showAppToast('Could not create the picture');
    } on StateError {
      showAppToast('Could not create the picture');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    final left = widget.watchlist.length - _shareable.length;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Share your watchlist',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              link == null
                  ? 'These titles come from the built-in demo catalogue, so '
                        'they cannot be sent as a link. You can still share '
                        'the picture.'
                  : 'A friend scans the code or opens the link, and adds '
                        '${_shareable.length == 1 ? 'the title' : 'all ${_shareable.length} titles'} '
                        'in one tap.'
                        '${left > 0 ? ' The link carries your ${_shareable.length} newest.' : ''}',
              style: const TextStyle(color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            if (link != null) ...[
              Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: QrImageView(
                    data: link.toString(),
                    size: 190,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    semanticsLabel: 'QR code for your watchlist',
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _busy ? null : _shareLink,
                icon: const Icon(Icons.link_rounded),
                label: const Text('Share link'),
              ),
              const SizedBox(height: 22),
            ],
            const Text(
              'Or share a picture',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Center(
              child: SizedBox(
                width: 180,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: ShareCard.size.aspectRatio,
                    child: FittedBox(
                      child: RepaintBoundary(
                        key: _cardKey,
                        child: ShareCard(titles: _cardTitles),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: _busy || !_postersReady ? null : _shareImage,
              icon: const Icon(Icons.image_outlined),
              label: Text(_postersReady ? 'Share picture' : 'Loading posters…'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture that gets shared: a poster grid sized for a phone story
/// (1080 × 1920). Drawn by the app; no image service is involved.
class ShareCard extends StatelessWidget {
  const ShareCard({super.key, required this.titles});

  final List<MediaItem> titles;

  static const Size size = Size(1080, 1920);
  static const int maxPosters = 9;

  static String posterUrlFor(MediaItem item) =>
      TmdbMediaRepository.resizePoster(item.posterUrl, 'w500');

  @override
  Widget build(BuildContext context) {
    final columns = titles.length <= 4 ? 2 : 3;
    return SizedBox.fromSize(
      size: size,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2A1420), AppColors.background],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(70, 150, 70, 110),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'On my watchlist',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 84,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                titles.isEmpty
                    ? 'Nothing saved yet'
                    : '${titles.length} ${titles.length == 1 ? 'pick' : 'picks'} '
                          'I want to watch',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 40,
                ),
              ),
              const SizedBox(height: 60),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    const gap = 24.0;
                    final rows = (titles.length / columns).ceil().clamp(1, 3);
                    // Posters are 2:3. Fit the grid to whichever of width
                    // and height runs out first.
                    final byWidth =
                        (box.maxWidth - gap * (columns - 1)) / columns;
                    final byHeight =
                        (box.maxHeight - gap * (rows - 1)) / rows / 1.5;
                    final width = byWidth < byHeight ? byWidth : byHeight;
                    return Align(
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: width * columns + gap * (columns - 1),
                        child: Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final item in titles)
                              _CardPoster(item: item, width: width),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 50),
              Row(
                children: [
                  const SizedBox(
                    width: 120,
                    height: 95,
                    child: FittedBox(child: BrandMark()),
                  ),
                  const SizedBox(width: 26),
                  const Expanded(
                    child: Text(
                      'SwipeNext',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 54,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Text(
                    'Posters: TMDB',
                    style: TextStyle(
                      color: AppColors.textMuted.withValues(alpha: 0.8),
                      fontSize: 28,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardPoster extends StatelessWidget {
  const _CardPoster({required this.item, required this.width});

  final MediaItem item;
  final double width;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: AppColors.surfaceHigh,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
            item.title,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        width: width,
        height: width * 1.5,
        child: item.posterUrl.isEmpty
            ? fallback
            : Image(
                image: CachedNetworkImageProvider(ShareCard.posterUrlFor(item)),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
