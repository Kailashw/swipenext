import 'package:shared_preferences/shared_preferences.dart';

import 'models/models.dart';

/// Reads and writes [UserPreferences] in shared_preferences.
class PreferencesStore {
  PreferencesStore(this._prefs);

  final SharedPreferences _prefs;

  static const _languages = 'pref_languages';
  static const _genres = 'pref_genres';
  static const _types = 'pref_types';
  static const _onboarding = 'pref_onboarding_complete';
  static const _pro = 'pref_pro_unlocked';

  UserPreferences load() {
    return UserPreferences(
      languages: _prefs.getStringList(_languages) ?? const [],
      genres: _prefs.getStringList(_genres) ?? const [],
      types: (_prefs.getStringList(_types) ?? const [])
          .map(MediaTypeX.fromName)
          .toSet()
          .toList(),
      onboardingComplete: _prefs.getBool(_onboarding) ?? false,
      isProUnlocked: _prefs.getBool(_pro) ?? false,
    );
  }

  Future<void> save(UserPreferences value) async {
    await _prefs.setStringList(_languages, value.languages);
    await _prefs.setStringList(_genres, value.genres);
    await _prefs.setStringList(
      _types,
      value.types.map((t) => t.name).toList(),
    );
    await _prefs.setBool(_onboarding, value.onboardingComplete);
    await _prefs.setBool(_pro, value.isProUnlocked);
  }
}
