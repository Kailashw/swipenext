import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/crash_reporting.dart';
import 'core/providers.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'core/toast.dart';
import 'data/auth_repository.dart';
import 'data/local_db.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final db = LocalDb();
  await db.open();
  final library = await db.loadAll();
  // Debug builds without Firebase get a local demo account; release builds
  // never do.
  final auth = await createAuthRepository(prefs);
  await startCrashReporting();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(db),
        initialLibraryProvider.overrideWithValue(library),
        authRepositoryProvider.overrideWithValue(auth),
      ],
      child: const SwipeNextApp(),
    ),
  );
}

class SwipeNextApp extends ConsumerStatefulWidget {
  const SwipeNextApp({super.key});

  @override
  ConsumerState<SwipeNextApp> createState() => _SwipeNextAppState();
}

class _SwipeNextAppState extends ConsumerState<SwipeNextApp> {
  @override
  void initState() {
    super.initState();
    // After the first frame, so start-up never waits on the network.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(libraryProvider.notifier).refreshStale());
    });
    unawaited(_listenForLinks());
  }

  StreamSubscription<Uri>? _links;

  /// Shared-list links that open the app, whether it was closed or running.
  /// Anything that is not a well-formed list link is ignored.
  Future<void> _listenForLinks() async {
    final pending = ref.read(pendingSharedListProvider.notifier);
    try {
      final appLinks = AppLinks();
      _links = appLinks.uriLinkStream.listen(
        pending.offer,
        onError: (Object _) {},
      );
    } on Exception {
      // Links are optional; the app works without them.
    }
  }

  @override
  void dispose() {
    unawaited(_links?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the home screen widget up to date for as long as the app runs.
    ref.watch(tonightWidgetSyncProvider);
    return MaterialApp.router(
      title: 'SwipeNext',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      builder: (context, child) =>
          ToastHost(child: child ?? const SizedBox.shrink()),
      routerConfig: ref.watch(routerProvider),
    );
  }
}
