import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/book_genres.dart';
import '../../../core/genres.dart';
import '../../../core/providers.dart';
import '../../../core/region_languages.dart';
import '../../../core/theme.dart';
import '../../../data/models/models.dart';

/// Sticky row of filter chips above the card stack. Every change is applied
/// at once, which re-queries the catalogue and re-ranks the deck.
class DiscoverFilterBar extends ConsumerWidget {
  const DiscoverFilterBar({super.key});

  static const List<double> _ratingSteps = [6, 7, 8, 9];
  static const List<int> _yearSteps = [2020, 2010, 2000, 1990];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Each deck has its own filters; books have no "Type" and their own
    // genres and languages.
    final deck = ref.watch(currentDeckProvider);
    final books = deck == DeckKind.books;
    final filters = ref.watch(filtersProviderFor(deck));
    final controller = ref.read(filtersProviderFor(deck).notifier);
    final preferred = ref.watch(preferencesProvider.select((p) => p.languages));
    final allLanguages = books ? kBookLanguageCodes.keys : kLanguageCodes.keys;

    // The user's own languages come first in the list.
    final languageOptions = [
      ...preferred.where(allLanguages.contains),
      ...allLanguages.where((l) => !preferred.contains(l)),
    ];

    final anyActive = filters.languages.isNotEmpty ||
        filters.types.isNotEmpty ||
        filters.genres.isNotEmpty ||
        filters.minRating != null ||
        filters.minYear != null;

    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: [
          _FilterChipButton(
            label: _summary('Language', filters.languages),
            active: filters.languages.isNotEmpty,
            onTap: () => _showMultiSelect<String>(
              context,
              title: 'Language',
              options: languageOptions,
              initial: filters.languages.toSet(),
              labelOf: (l) => l,
              onChanged: (value) => controller.setLanguages(value.toList()),
            ),
          ),
          if (!books)
            _FilterChipButton(
              label: _summary(
                'Type',
                filters.types.map((t) => t.pluralLabel).toList(),
              ),
              active: filters.types.isNotEmpty,
              onTap: () => _showMultiSelect<MediaType>(
                context,
                title: 'Type',
                options: MediaTypeX.filmTypes,
                initial: filters.types.toSet(),
                labelOf: (t) => t.pluralLabel,
                onChanged: (value) => controller.setTypes(value.toList()),
              ),
            ),
          _FilterChipButton(
            label: _summary('Genre', filters.genres),
            active: filters.genres.isNotEmpty,
            onTap: () => _showMultiSelect<String>(
              context,
              title: 'Genre',
              options: books ? kBookGenres : kGenres,
              initial: filters.genres.toSet(),
              labelOf: (g) => g,
              onChanged: (value) => controller.setGenres(value.toList()),
            ),
          ),
          _FilterChipButton(
            label: filters.minRating == null
                ? 'Min Rating'
                : '★ ${filters.minRating!.toStringAsFixed(0)}+',
            active: filters.minRating != null,
            onTap: () => _showSingleSelect<double>(
              context,
              title: 'Minimum rating',
              options: _ratingSteps,
              current: filters.minRating,
              labelOf: (r) => '★ ${r.toStringAsFixed(0)} and above',
              onChanged: controller.setMinRating,
            ),
          ),
          _FilterChipButton(
            label: filters.minYear == null ? 'Year' : '${filters.minYear}+',
            active: filters.minYear != null,
            onTap: () => _showSingleSelect<int>(
              context,
              title: books ? 'First published since' : 'Released since',
              options: _yearSteps,
              current: filters.minYear,
              labelOf: (y) => '$y or later',
              onChanged: controller.setMinYear,
            ),
          ),
          if (anyActive)
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: ActionChip(
                avatar: const Icon(Icons.close, size: 16),
                label: const Text('Clear'),
                onPressed: controller.clear,
              ),
            ),
        ],
      ),
    );
  }

  static String _summary(String name, List<String> selected) {
    if (selected.isEmpty) return name;
    if (selected.length == 1) return selected.first;
    return '$name · ${selected.length}';
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            const SizedBox(width: 2),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
        selected: active,
        showCheckmark: false,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

Future<void> _showMultiSelect<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required Set<T> initial,
  required String Function(T) labelOf,
  required ValueChanged<Set<T>> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _MultiSelectSheet<T>(
      title: title,
      options: options,
      initial: initial,
      labelOf: labelOf,
      onChanged: onChanged,
    ),
  );
}

class _MultiSelectSheet<T> extends StatefulWidget {
  const _MultiSelectSheet({
    required this.title,
    required this.options,
    required this.initial,
    required this.labelOf,
    required this.onChanged,
  });

  final String title;
  final List<T> options;
  final Set<T> initial;
  final String Function(T) labelOf;
  final ValueChanged<Set<T>> onChanged;

  @override
  State<_MultiSelectSheet<T>> createState() => _MultiSelectSheetState<T>();
}

class _MultiSelectSheetState<T> extends State<_MultiSelectSheet<T>> {
  late final Set<T> _selected = {...widget.initial};

  void _apply(VoidCallback change) {
    setState(change);
    widget.onChanged({..._selected});
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton(
                  onPressed:
                      _selected.isEmpty ? null : () => _apply(_selected.clear),
                  child: const Text('Any'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: Align(
                alignment: Alignment.topLeft,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final option in widget.options)
                      FilterChip(
                        label: Text(widget.labelOf(option)),
                        selected: _selected.contains(option),
                        onSelected: (_) => _apply(() {
                          if (!_selected.remove(option)) _selected.add(option);
                        }),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showSingleSelect<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required T? current,
  required String Function(T) labelOf,
  required ValueChanged<T?> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) {
      Widget tile(String label, T? value) {
        final selected = value == current;
        return ListTile(
          title: Text(label),
          trailing: selected
              ? const Icon(Icons.check, color: AppColors.gold)
              : null,
          onTap: () {
            onChanged(value);
            Navigator.of(sheetContext).pop();
          },
        );
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),
            tile('Any', null),
            for (final option in options) tile(labelOf(option), option),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
