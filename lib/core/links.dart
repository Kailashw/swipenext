import 'package:url_launcher/url_launcher.dart';

import 'router.dart';
import 'safe_url.dart';

/// Public pages, served by GitHub Pages from the repo's docs/ folder.
abstract final class AppLinks {
  static final privacyPolicy = Uri.parse(
    'https://kailashw.github.io/swipenext/privacy.html',
  );
}

/// Opens [url] in the browser, and tells the user if that was not possible.
Future<void> openExternalLink(Uri url) async {
  var opened = false;
  try {
    // Only plain https:// addresses are ever handed to the system.
    final safe = parseHttpsUrl(url.toString());
    if (safe != null) {
      opened = await launchUrl(safe, mode: LaunchMode.externalApplication);
    }
  } catch (_) {
    // No browser, or the platform refused; handled below.
  }
  if (!opened) {
    showAppToast("Couldn't open the page. Visit ${url.host}${url.path}");
  }
}
