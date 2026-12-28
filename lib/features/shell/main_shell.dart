import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';

import '../discover/discover_screen.dart';
import '../profile/profile_screen.dart';
import '../saved/saved_screen.dart';
import '../share/import_list_sheet.dart';

/// Three-tab shell. Always opens on the centre Discover tab.
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  static const int savedTab = 0;
  static const int discoverTab = 1;
  static const int profileTab = 2;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _index = MainShell.discoverTab;

  @override
  void initState() {
    super.initState();
    // A link opened before sign-in or onboarding has been waiting for this.
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerSharedList());
  }

  void _offerSharedList() {
    if (!mounted) return;
    final refs = ref.read(pendingSharedListProvider.notifier).take();
    if (refs == null) return;
    setState(() => _index = MainShell.savedTab);
    showImportListSheet(context, refs);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pendingSharedListProvider, (_, next) {
      if (next != null) _offerSharedList();
    });
    ref.listen(openDiscoverRequestProvider, (_, asked) {
      if (!asked) return;
      ref.read(openDiscoverRequestProvider.notifier).handled();
      setState(() => _index = MainShell.discoverTab);
    });
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [SavedScreen(), DiscoverScreen(), ProfileScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.bookmark_border_rounded),
            selectedIcon: Icon(Icons.bookmark_rounded),
            label: 'Saved',
          ),
          NavigationDestination(
            icon: Icon(Icons.layers_outlined),
            selectedIcon: Icon(Icons.style_rounded),
            label: 'Discover',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
