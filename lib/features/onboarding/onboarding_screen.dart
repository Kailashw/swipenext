import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import 'widgets/preference_pickers.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _stepCount = 3;

  final PageController _pages = PageController();
  int _step = 0;

  late Set<String> _languages;
  late Set<String> _genres;
  late Set<MediaType> _types;

  @override
  void initState() {
    super.initState();
    // Keeps earlier picks when onboarding is shown again after a reset.
    final prefs = ref.read(preferencesProvider);
    _languages = prefs.languages.toSet();
    _genres = prefs.genres.toSet();
    _types = prefs.types.toSet();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  bool get _stepValid => switch (_step) {
        0 => _languages.isNotEmpty,
        1 => _genres.isNotEmpty,
        _ => _types.isNotEmpty,
      };

  void _goTo(int step) {
    setState(() => _step = step);
    _pages.animateToPage(
      step,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _next() async {
    if (!_stepValid) return;
    if (_step < _stepCount - 1) {
      _goTo(_step + 1);
      return;
    }
    final current = ref.read(preferencesProvider);
    // A new user is shown the tutorial before Discover.
    await ref.read(tutorialPendingProvider.notifier).request();
    // The router moves the user on once this flag is set.
    await ref.read(preferencesProvider.notifier).save(
          current.copyWith(
            languages: _languages.toList(),
            genres: _genres.toList(),
            types: _types.toList(),
            onboardingComplete: true,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _step == _stepCount - 1;

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(_step - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _step == 0 ? null : () => _goTo(_step - 1),
                      icon: const Icon(Icons.arrow_back),
                      tooltip: 'Back',
                    ),
                    Expanded(child: _StepProgress(step: _step)),
                    const SizedBox(width: 12),
                    Text(
                      '${_step + 1}/$_stepCount',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _StepPage(
                      title: 'Which languages do you watch in?',
                      subtitle:
                          'Picked for your region. Choose as many as you like.',
                      child: LanguagePicker(
                        selected: _languages,
                        onChanged: (value) =>
                            setState(() => _languages = value),
                      ),
                    ),
                    _StepPage(
                      title: 'What are you in the mood for?',
                      subtitle: 'Your genres shape what shows up first.',
                      child: GenrePicker(
                        selected: _genres,
                        onChanged: (value) => setState(() => _genres = value),
                      ),
                    ),
                    _StepPage(
                      title: 'What do you want to see?',
                      subtitle: 'You can change this any time in Profile.',
                      child: TypePicker(
                        selected: _types,
                        onChanged: (value) => setState(() => _types = value),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: FilledButton(
                  onPressed: _stepValid ? _next : null,
                  child: Text(isLast ? 'Start Swiping' : 'Next'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepProgress extends StatelessWidget {
  const _StepProgress({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < _OnboardingScreenState._stepCount; i++)
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 5,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: i <= step
                    ? AppColors.gold
                    : Colors.white.withValues(alpha: 0.14),
              ),
            ),
          ),
      ],
    );
  }
}

class _StepPage extends StatelessWidget {
  const _StepPage({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 15, color: AppColors.textMuted),
          ),
          const SizedBox(height: 24),
          child,
        ],
      ),
    );
  }
}
