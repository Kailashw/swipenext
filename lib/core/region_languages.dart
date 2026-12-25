import 'package:flutter/widgets.dart';

/// Display name → ISO 639-1 code, as used by TMDB's `with_original_language`.
const Map<String, String> kLanguageCodes = {
  'English': 'en',
  'Hindi': 'hi',
  'Malayalam': 'ml',
  'Tamil': 'ta',
  'Telugu': 'te',
  'Kannada': 'kn',
  'Bengali': 'bn',
  'Arabic': 'ar',
  'Korean': 'ko',
  'Japanese': 'ja',
  'Spanish': 'es',
  'French': 'fr',
  'Tagalog': 'tl',
  'German': 'de',
  'Italian': 'it',
  'Portuguese': 'pt',
  'Mandarin': 'zh',
  'Cantonese': 'cn',
  'Turkish': 'tr',
  'Russian': 'ru',
  'Thai': 'th',
  'Indonesian': 'id',
  'Persian': 'fa',
  'Urdu': 'ur',
  'Marathi': 'mr',
  'Punjabi': 'pa',
  'Gujarati': 'gu',
  'Swedish': 'sv',
  'Danish': 'da',
  'Polish': 'pl',
};

const Map<String, List<String>> _regionLanguages = {
  'AE': ['English', 'Hindi', 'Arabic', 'Malayalam', 'Tamil', 'Tagalog'],
  'IN': [
    'English',
    'Hindi',
    'Malayalam',
    'Tamil',
    'Telugu',
    'Kannada',
    'Bengali',
  ],
  'US': ['English', 'Spanish', 'French', 'Korean', 'Japanese', 'Hindi'],
};

/// Country code reported by the device, or null when it is unavailable.
String? deviceCountryCode() =>
    WidgetsBinding.instance.platformDispatcher.locale.countryCode;

/// Top languages for the given region; unknown regions get the US list.
List<String> regionalLanguages(String? countryCode) {
  final key = countryCode?.toUpperCase();
  return _regionLanguages[key] ?? _regionLanguages['US']!;
}

/// Everything not already shown as a regional chip, for "More languages...".
List<String> additionalLanguages(String? countryCode) {
  final regional = regionalLanguages(countryCode).toSet();
  final rest = kLanguageCodes.keys.where((l) => !regional.contains(l)).toList()
    ..sort();
  return rest;
}

String? languageCodeFor(String name) => kLanguageCodes[name];

/// ISO code → display name. Unknown codes are shown upper-cased.
String languageNameFor(String code) {
  for (final entry in kLanguageCodes.entries) {
    if (entry.value == code) return entry.key;
  }
  return code.toUpperCase();
}
