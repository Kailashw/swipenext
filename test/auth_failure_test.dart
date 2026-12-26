import 'package:cineswipe/core/providers.dart';
import 'package:cineswipe/data/auth_repository.dart';
import 'package:cineswipe/data/local_db.dart';
import 'package:cineswipe/data/media_repository.dart';
import 'package:cineswipe/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('without Firebase, a release build cannot sign anyone in', () async {
    SharedPreferences.setMockInitialValues({'demo_signed_in': true});
    final prefs = await SharedPreferences.getInstance();

    // Firebase.initializeApp() throws here, as it does with no config file.
    final auth = await createAuthRepository(prefs, allowDemo: false);

    expect(auth, isA<UnavailableAuthRepository>());
    expect(auth.currentUser, isNull);
    final result = await auth.signInWithGoogle();
    expect(result.failed, isTrue);
    expect(result.user, isNull);
  });

  test('without Firebase, a debug build gets the demo account', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final auth = await createAuthRepository(prefs, allowDemo: true);

    expect(auth, isA<MockAuthRepository>());
  });

  testWidgets('a failed sign-in shows an error and stays signed out',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalDb(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    await tester.runAsync(db.open);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localDbProvider.overrideWithValue(db),
          authRepositoryProvider
              .overrideWithValue(const UnavailableAuthRepository()),
          mediaRepositoryProvider.overrideWithValue(const MockMediaRepository()),
        ],
        child: const SwipeNextApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue with Google'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.text("Couldn't sign in. Check your connection and try again."),
      findsOneWidget,
    );
    expect(find.text('Running in local demo mode'), findsNothing);
    expect(find.text('Which languages do you watch in?'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SwipeNextApp)),
    );
    expect(container.read(authControllerProvider), isNull);

    // Let the toast's dismiss timer finish before the test ends.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
