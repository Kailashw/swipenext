import 'media_type.dart';

class UserPreferences {
  const UserPreferences({
    this.languages = const [],
    this.genres = const [],
    this.types = const [],
    this.onboardingComplete = false,
    this.isProUnlocked = false,
  });

  final List<String> languages;
  final List<String> genres;
  final List<MediaType> types;
  final bool onboardingComplete;
  final bool isProUnlocked;

  UserPreferences copyWith({
    List<String>? languages,
    List<String>? genres,
    List<MediaType>? types,
    bool? onboardingComplete,
    bool? isProUnlocked,
  }) {
    return UserPreferences(
      languages: languages ?? this.languages,
      genres: genres ?? this.genres,
      types: types ?? this.types,
      onboardingComplete: onboardingComplete ?? this.onboardingComplete,
      isProUnlocked: isProUnlocked ?? this.isProUnlocked,
    );
  }
}
