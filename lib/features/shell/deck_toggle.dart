import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';

/// The Films | Books switch in the Discover and Saved headers.
///
/// Takes no space at all while the Books deck is switched off, so the
/// headers look exactly as they did before books existed.
class DeckToggle extends ConsumerWidget {
  const DeckToggle({super.key, this.compact = false});

  /// Icons only, for a header that has little room.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(booksEnabledProvider)) return const SizedBox.shrink();
    final deck = ref.watch(currentDeckProvider);

    ButtonSegment<DeckKind> segment(
      DeckKind kind,
      IconData icon,
      String name,
    ) => ButtonSegment(
      value: kind,
      icon: compact ? null : Icon(icon, size: 18),
      label: compact ? Icon(icon, size: 20) : Text(name),
      tooltip: name,
    );

    return SegmentedButton<DeckKind>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      segments: [
        segment(DeckKind.films, Icons.movie_outlined, 'Films'),
        segment(DeckKind.books, Icons.menu_book_outlined, 'Books'),
      ],
      selected: {deck},
      onSelectionChanged: (selection) =>
          ref.read(selectedDeckProvider.notifier).select(selection.first),
    );
  }
}
