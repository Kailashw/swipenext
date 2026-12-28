import 'package:material_ui/material_ui.dart';

import '../../../core/genres.dart';
import '../../../core/region_languages.dart';
import '../../../core/theme.dart';
import '../../../data/models/models.dart';

/// Regional language chips plus a searchable "More languages..." sheet.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  void _toggle(String language) {
    final next = {...selected};
    if (!next.remove(language)) next.add(language);
    onChanged(next);
  }

  Future<void> _openMore(BuildContext context, String? countryCode) async {
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MoreLanguagesSheet(
        options: additionalLanguages(countryCode),
        initial: selected,
      ),
    );
    if (result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final countryCode = deviceCountryCode();
    final regional = regionalLanguages(countryCode);
    // Languages picked from the sheet are shown as chips too.
    final extras = selected.where((l) => !regional.contains(l)).toList()
      ..sort();

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final language in [...regional, ...extras])
          FilterChip(
            label: Text(language),
            selected: selected.contains(language),
            onSelected: (_) => _toggle(language),
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 18, color: AppColors.gold),
          label: const Text('More languages...'),
          onPressed: () => _openMore(context, countryCode),
        ),
      ],
    );
  }
}

class _MoreLanguagesSheet extends StatefulWidget {
  const _MoreLanguagesSheet({required this.options, required this.initial});

  final List<String> options;
  final Set<String> initial;

  @override
  State<_MoreLanguagesSheet> createState() => _MoreLanguagesSheetState();
}

class _MoreLanguagesSheetState extends State<_MoreLanguagesSheet> {
  late final Set<String> _selected = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final visible = widget.options
        .where((l) => l.toLowerCase().contains(query))
        .toList();

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'More languages',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(_selected),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'Search languages',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: AppColors.surfaceHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: visible.isEmpty
                  ? const Center(
                      child: Text(
                        'No language matches that search',
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final language = visible[index];
                        return CheckboxListTile(
                          value: _selected.contains(language),
                          title: Text(language),
                          activeColor: AppColors.gold,
                          onChanged: (checked) => setState(() {
                            if (checked ?? false) {
                              _selected.add(language);
                            } else {
                              _selected.remove(language);
                            }
                          }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class GenrePicker extends StatelessWidget {
  const GenrePicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final genre in kGenres)
          FilterChip(
            label: Text(genre),
            selected: selected.contains(genre),
            onSelected: (_) {
              final next = {...selected};
              if (!next.remove(genre)) next.add(genre);
              onChanged(next);
            },
          ),
      ],
    );
  }
}

class TypePicker extends StatelessWidget {
  const TypePicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final Set<MediaType> selected;
  final ValueChanged<Set<MediaType>> onChanged;

  static IconData iconFor(MediaType type) => switch (type) {
    MediaType.movie => Icons.movie_outlined,
    MediaType.webSeries => Icons.live_tv_outlined,
    MediaType.documentary => Icons.public_outlined,
    MediaType.anime => Icons.auto_awesome_outlined,
    MediaType.book => Icons.menu_book_outlined,
  };

  static String _blurb(MediaType type) => switch (type) {
    MediaType.movie => 'Feature films for one sitting',
    MediaType.webSeries => 'Shows to binge over a few nights',
    MediaType.documentary => 'True stories and the real world',
    MediaType.anime => 'Japanese animated films and series',
    MediaType.book => 'Books to read next',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final type in MediaTypeX.filmTypes)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _TypeCard(
              icon: iconFor(type),
              title: type.pluralLabel,
              subtitle: _blurb(type),
              selected: selected.contains(type),
              onTap: () {
                final next = {...selected};
                if (!next.remove(type)) next.add(type);
                onChanged(next);
              },
            ),
          ),
      ],
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.gold.withValues(alpha: 0.14)
          : AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? AppColors.gold
                  : Colors.white.withValues(alpha: 0.1),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 30,
                color: selected ? AppColors.gold : Colors.white70,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle : Icons.circle_outlined,
                color: selected ? AppColors.gold : Colors.white30,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
