import 'package:swipenext/core/providers.dart';
import 'package:swipenext/data/auth_repository.dart';
import 'package:swipenext/data/local_db.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/main.dart';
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

  test('the demo switch works in a debug build and never in a release one',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final debug = await createAuthRepository(
      prefs,
      allowDemo: true,
      forceDemo: true,
    );
    expect(debug, isA<MockAuthRepository>());

    final release = await createAuthRepository(
      prefs,
      allowDemo: false,
      forceDemo: true,
    );
    expect(release, isNot(isA<MockAuthRepository>()));
    expect((await release.signInWithGoogle()).user, isNull);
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
