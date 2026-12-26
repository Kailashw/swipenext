import 'dart:async';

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
      child: const CineSwipeApp(),
    ),
  );
}

class CineSwipeApp extends ConsumerStatefulWidget {
  const CineSwipeApp({super.key});

  @override
  ConsumerState<CineSwipeApp> createState() => _CineSwipeAppState();
}

class _CineSwipeAppState extends ConsumerState<CineSwipeApp> {
  @override
  void initState() {
    super.initState();
    // After the first frame, so start-up never waits on the network.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(libraryProvider.notifier).refreshStale());
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'CineSwipe',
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
