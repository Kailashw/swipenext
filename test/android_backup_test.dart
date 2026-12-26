import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Android restores an app's backed-up data when it is reinstalled. With
/// backups on, someone who deleted CineSwipe and installed it again got their
/// old languages, genres and swipes back instead of a fresh start.
void main() {
  test('Android backup and device transfer stay switched off', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:fullBackupContent="false"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );

    final rules = File(
      'android/app/src/main/res/xml/data_extraction_rules.xml',
    ).readAsStringSync();
    for (final section in ['cloud-backup', 'device-transfer']) {
      final body = RegExp('<$section>(.*?)</$section>', dotAll: true)
          .firstMatch(rules)
          ?.group(1);
      expect(body, isNotNull, reason: section);
      expect(body, isNot(contains('<include')), reason: section);
      for (final domain in ['root', 'file', 'database', 'sharedpref']) {
        expect(body, contains('<exclude domain="$domain"'), reason: section);
      }
    }
  });
}
