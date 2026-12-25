import 'media_type.dart';

class UserPreferences {
  const UserPreferences({
    this.languages = const [],
    this.genres = const [],
    this.types = const [],
    this.onboardingComplete = false,
  });

  final List<String> languages;
  final List<String> genres;
  final List<MediaType> types;
  final bool onboardingComplete;

  UserPreferences copyWith({
    List<String>? languages,
    List<String>? genres,
    List<MediaType>? types,
    bool? onboardingComplete,
  }) {
    return UserPreferences(
      languages: languages ?? this.languages,
      genres: genres ?? this.genres,
      types: types ?? this.types,
      onboardingComplete: onboardingComplete ?? this.onboardingComplete,
    );
  }
}
