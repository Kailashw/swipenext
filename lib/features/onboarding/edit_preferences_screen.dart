import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/router.dart';
import '../../data/models/models.dart';
import 'widgets/preference_pickers.dart';

enum PreferenceSection {
  languages,
  genres,
  types;

  static PreferenceSection fromName(String? name) =>
      PreferenceSection.values.firstWhere(
        (section) => section.name == name,
        orElse: () => PreferenceSection.languages,
      );

  String get title => switch (this) {
        PreferenceSection.languages => 'Languages',
        PreferenceSection.genres => 'Genres',
        PreferenceSection.types => 'Content types',
      };
}

/// Re-opens one onboarding picker from the Profile tab.
class EditPreferencesScreen extends ConsumerStatefulWidget {
  const EditPreferencesScreen({super.key, required this.section});

  final PreferenceSection section;

  @override
  ConsumerState<EditPreferencesScreen> createState() =>
      _EditPreferencesScreenState();
}

class _EditPreferencesScreenState extends ConsumerState<EditPreferencesScreen> {
  late Set<String> _languages;
  late Set<String> _genres;
  late Set<MediaType> _types;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(preferencesProvider);
    _languages = prefs.languages.toSet();
    _genres = prefs.genres.toSet();
    _types = prefs.types.toSet();
  }

  bool get _valid => switch (widget.section) {
        PreferenceSection.languages => _languages.isNotEmpty,
        PreferenceSection.genres => _genres.isNotEmpty,
        PreferenceSection.types => _types.isNotEmpty,
      };

  Future<void> _save() async {
    final current = ref.read(preferencesProvider);
    await ref.read(preferencesProvider.notifier).save(
          current.copyWith(
            languages: _languages.toList(),
            genres: _genres.toList(),
            types: _types.toList(),
          ),
        );
    showAppToast('${widget.section.title} updated');
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final picker = switch (widget.section) {
      PreferenceSection.languages => LanguagePicker(
          selected: _languages,
          onChanged: (value) => setState(() => _languages = value),
        ),
      PreferenceSection.genres => GenrePicker(
          selected: _genres,
          onChanged: (value) => setState(() => _genres = value),
        ),
      PreferenceSection.types => TypePicker(
          selected: _types,
          onChanged: (value) => setState(() => _types = value),
        ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(widget.section.title)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Align(alignment: Alignment.topLeft, child: picker),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton(
                onPressed: _valid ? _save : null,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
