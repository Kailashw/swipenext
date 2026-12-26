/// The app's version, shown at the bottom of the Profile screen so a build
/// can be identified at a glance. Must match `version:` in pubspec.yaml; a
/// test fails when the two drift apart.
const String kAppVersion = '1.0.2';

/// The build number: the part after `+` in pubspec.yaml.
const int kAppBuild = 3;

/// For example "Version 1.0.2 (3)".
const String kAppVersionLabel = 'Version $kAppVersion ($kAppBuild)';
