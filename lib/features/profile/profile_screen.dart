import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/theme.dart';
import '../../data/auth_repository.dart';
import '../../data/models/models.dart';
import '../onboarding/edit_preferences_screen.dart';

/// Price shown on the Lifetime Pro card. The purchase itself is a local stub.
const String kProPriceLabel = r'$11.99';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider);
    final prefs = ref.watch(preferencesProvider);
    final library = ref.watch(libraryProvider);
    final stats = _LibraryStats.from(library);
    final source = ref.watch(mediaRepositoryProvider).sourceLabel;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (user != null) _AccountHeader(user: user),
          const SizedBox(height: 16),
          Row(
            children: [
              _StatTile(label: 'Watched', value: '${stats.watched}'),
              const SizedBox(width: 10),
              _StatTile(label: 'Saved', value: '${stats.saved}'),
              const SizedBox(width: 10),
              _StatTile(label: 'Top language', value: stats.topLanguage ?? '—'),
            ],
          ),
          const SizedBox(height: 10),
          _ExtraStats(stats: stats, unlocked: prefs.isProUnlocked),
          const _SectionHeader('Edit preferences'),
          _Group(
            children: [
              _PreferenceTile(
                icon: Icons.translate_rounded,
                section: PreferenceSection.languages,
                summary: _summarise(prefs.languages),
              ),
              _PreferenceTile(
                icon: Icons.theater_comedy_outlined,
                section: PreferenceSection.genres,
                summary: _summarise(prefs.genres),
              ),
              _PreferenceTile(
                icon: Icons.video_library_outlined,
                section: PreferenceSection.types,
                summary: _summarise(
                  prefs.types.map((t) => t.pluralLabel).toList(),
                ),
              ),
            ],
          ),
          const _SectionHeader('Lifetime Pro'),
          _ProCard(unlocked: prefs.isProUnlocked),
          const _SectionHeader('Data'),
          _Group(
            children: [
              ListTile(
                leading: const Icon(Icons.ios_share_rounded),
                title: const Text('Export watchlist & history'),
                subtitle: const Text('Formatted JSON you can copy'),
                onTap: () => _showExport(context, library),
              ),
              ListTile(
                leading: const Icon(Icons.snooze_rounded),
                title: const Text('Clear snooze cache'),
                subtitle: Text(
                  stats.snoozed == 0
                      ? 'No titles are snoozed'
                      : '${stats.snoozed} snoozed title'
                          '${stats.snoozed == 1 ? '' : 's'} will come back now',
                ),
                onTap: () => _clearSnoozes(ref),
              ),
              ListTile(
                leading: const Icon(Icons.restart_alt_rounded,
                    color: AppColors.hide),
                title: const Text(
                  'Reset demo data',
                  style: TextStyle(color: AppColors.hide),
                ),
                subtitle: const Text('Erase swipes, preferences and Pro'),
                onTap: () => _confirmReset(context, ref),
              ),
            ],
          ),
          const _SectionHeader('Account'),
          _Group(
            children: [
              ListTile(
                leading: const Icon(Icons.delete_forever_rounded,
                    color: AppColors.hide),
                title: const Text(
                  'Delete account',
                  style: TextStyle(color: AppColors.hide),
                ),
                subtitle: const Text(
                  'Permanently erase your account and all your data',
                ),
                onTap: () => _confirmDeleteAccount(context, ref, user),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'Catalogue: $source',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          if (source.contains('TMDB')) ...[
            const SizedBox(height: 6),
            // Required by the TMDB API terms of use.
            const Text(
              'This product uses the TMDB API but is not endorsed or '
              'certified by TMDB.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ],
      ),
    );
  }

  static String _summarise(List<String> values) {
    if (values.isEmpty) return 'None selected';
    if (values.length <= 3) return values.join(', ');
    return '${values.take(3).join(', ')} +${values.length - 3}';
  }

  Future<void> _clearSnoozes(WidgetRef ref) async {
    final released = await ref.read(libraryProvider.notifier).clearSnoozes();
    showAppToast(
      released == 0
          ? 'No snoozed titles to clear'
          : 'Cleared $released snoozed title${released == 1 ? '' : 's'}',
    );
  }

  Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset demo data?'),
        content: const Text(
          'This erases your swipe history, watchlist, preferences and Pro '
          'unlock on this device, and starts onboarding again. You stay '
          'signed in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.hide),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref.read(libraryProvider.notifier).clearAll();
    // Clearing the onboarding flag makes the router show onboarding again.
    await ref.read(preferencesProvider.notifier).reset();
    showAppToast('Demo data reset');
  }

  Future<void> _confirmDeleteAccount(
    BuildContext context,
    WidgetRef ref,
    AppUser? user,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Text(
          'This permanently deletes your CineSwipe account, swipe history, '
          'watchlist, preferences and Pro unlock. It cannot be undone.'
          '${user?.isDemo ?? true ? '' : '\n\nYou will be asked to confirm '
              'with your Google account first.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.hide),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final result =
        await ref.read(authControllerProvider.notifier).deleteAccount();
    switch (result) {
      case DeleteAccountResult.deleted:
        // Posters of the titles the user was shown.
        try {
          await DefaultCacheManager().emptyCache();
        } catch (_) {
          // The cache is not personal data on its own; leave it if it fails.
        }
        showAppToast('Your account and data were deleted');
      case DeleteAccountResult.cancelled:
        showAppToast('Account not deleted');
      case DeleteAccountResult.failed:
        showAppToast(
          "Couldn't delete your account. Check your connection, confirm "
          'with the same Google account, and try again.',
        );
    }
  }

  void _showExport(BuildContext context, List<LibraryEntry> library) {
    List<Map<String, dynamic>> only(SwipeAction action) => [
          for (final entry in library)
            if (entry.record.action == action) entry.toJson(),
        ];

    final json = const JsonEncoder.withIndent('  ').convert({
      'exportedAt': DateTime.now().toIso8601String(),
      'watchlist': only(SwipeAction.saved),
      'watched': only(SwipeAction.watched),
      'notInterested': only(SwipeAction.notInterested),
      'snoozed': only(SwipeAction.snoozed),
    });

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Export'),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                json,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: json));
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              showAppToast('Copied ${library.length} records to the clipboard');
            },
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Copy JSON'),
          ),
        ],
      ),
    );
  }
}

class _LibraryStats {
  const _LibraryStats({
    required this.watched,
    required this.saved,
    required this.loved,
    required this.hidden,
    required this.snoozed,
    required this.topLanguage,
    required this.topGenre,
    required this.averageWatchedRating,
  });

  final int watched;
  final int saved;
  final int loved;
  final int hidden;
  final int snoozed;
  final String? topLanguage;
  final String? topGenre;
  final double? averageWatchedRating;

  factory _LibraryStats.from(List<LibraryEntry> library) {
    var watched = 0, saved = 0, loved = 0, hidden = 0, snoozed = 0;
    var ratingSum = 0.0;
    final languages = <String, int>{};
    final genres = <String, int>{};

    for (final entry in library) {
      final action = entry.record.action;
      switch (action) {
        case SwipeAction.watched:
          watched++;
          ratingSum += entry.item.rating;
          if (entry.record.quickRating == QuickRating.loved) loved++;
        case SwipeAction.saved:
          saved++;
        case SwipeAction.notInterested:
          hidden++;
        case SwipeAction.snoozed:
          snoozed++;
      }
      // Taste comes from what was watched or saved, not from what was hidden.
      if (action == SwipeAction.watched || action == SwipeAction.saved) {
        languages.update(entry.item.language, (n) => n + 1, ifAbsent: () => 1);
        for (final genre in entry.item.genres) {
          genres.update(genre, (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }

    return _LibraryStats(
      watched: watched,
      saved: saved,
      loved: loved,
      hidden: hidden,
      snoozed: snoozed,
      topLanguage: _top(languages),
      topGenre: _top(genres),
      averageWatchedRating: watched == 0 ? null : ratingSum / watched,
    );
  }

  /// Most frequent key; ties go to the alphabetically first one.
  static String? _top(Map<String, int> counts) {
    String? best;
    for (final key in counts.keys.toList()..sort()) {
      if (best == null || counts[key]! > counts[best]!) best = key;
    }
    return best;
  }
}

class _AccountHeader extends ConsumerWidget {
  const _AccountHeader({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photoUrl = user.photoUrl;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppColors.gold,
            foregroundImage: (photoUrl == null || photoUrl.isEmpty)
                ? null
                : CachedNetworkImageProvider(photoUrl),
            child: Text(
              user.initials,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Color(0xFF1B1400),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  user.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.textMuted),
                ),
                if (user.isDemo)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Local demo account',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.gold,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () =>
                ref.read(authControllerProvider.notifier).signOut(),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.gold,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Extra stats that come with Lifetime Pro; a locked teaser otherwise.
class _ExtraStats extends StatelessWidget {
  const _ExtraStats({required this.stats, required this.unlocked});

  final _LibraryStats stats;
  final bool unlocked;

  @override
  Widget build(BuildContext context) {
    if (!unlocked) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          children: [
            Icon(Icons.lock_outline_rounded,
                size: 18, color: AppColors.textMuted),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Top genre, loved count and more unlock with Lifetime Pro',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
            ),
          ],
        ),
      );
    }

    final average = stats.averageWatchedRating;
    return Column(
      children: [
        Row(
          children: [
            _StatTile(label: 'Loved', value: '${stats.loved}'),
            const SizedBox(width: 10),
            _StatTile(label: 'Hidden', value: '${stats.hidden}'),
            const SizedBox(width: 10),
            _StatTile(label: 'Snoozed', value: '${stats.snoozed}'),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _StatTile(label: 'Top genre', value: stats.topGenre ?? '—'),
            const SizedBox(width: 10),
            _StatTile(
              label: 'Avg rating watched',
              value: average == null ? '—' : '★ ${average.toStringAsFixed(1)}',
            ),
          ],
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
      child: Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(indent: 56),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _PreferenceTile extends StatelessWidget {
  const _PreferenceTile({
    required this.icon,
    required this.section,
    required this.summary,
  });

  final IconData icon;
  final PreferenceSection section;
  final String summary;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(section.title),
      subtitle: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => context.push(AppRoutes.editPreferences(section)),
    );
  }
}

class _ProCard extends ConsumerWidget {
  const _ProCard({required this.unlocked});

  final bool unlocked;

  Future<void> _unlock(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Unlock Lifetime Pro'),
        content: const Text(
          'One-time purchase of $kProPriceLabel.\n\n'
          'This build has no billing connected: confirming unlocks Pro on '
          'this device for testing, and nothing is charged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(preferencesProvider.notifier).setProUnlocked(true);
    showAppToast('Lifetime Pro unlocked');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4A3410), Color(0xFF1E1730)],
        ),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.workspace_premium_rounded,
                  color: AppColors.gold, size: 28),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'CineSwipe Pro',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                ),
              ),
              Text(
                unlocked ? 'Unlocked' : kProPriceLabel,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: AppColors.gold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const _ProPerk('Unlimited watchlist (free is $kFreeWatchlistLimit)'),
          const _ProPerk('Extra stats: top genre, loved, hidden, snoozed'),
          const _ProPerk('Pay once, keep it for life'),
          const SizedBox(height: 14),
          if (unlocked)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                const Text(
                  '✓ Pro is unlocked',
                  style: TextStyle(
                    color: AppColors.watched,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton(
                  onPressed: () => ref
                      .read(preferencesProvider.notifier)
                      .setProUnlocked(false),
                  child: const Text('Lock again (testing)'),
                ),
              ],
            )
          else
            FilledButton(
              onPressed: () => _unlock(context, ref),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Unlock for $kProPriceLabel'),
            ),
        ],
      ),
    );
  }
}

class _ProPerk extends StatelessWidget {
  const _ProPerk(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Icon(Icons.check_rounded, size: 18, color: AppColors.gold),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
