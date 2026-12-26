import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:swipenext/core/providers.dart';
import 'package:swipenext/data/auth_repository.dart';
import 'package:swipenext/data/local_db.dart';
import 'package:swipenext/data/media_repository.dart';
import 'package:swipenext/data/models/models.dart';

/// Signs in as whoever [next] names.
class _SwitchingAuthRepository implements AuthRepository {
  _SwitchingAuthRepository({this.current});

  AppUser? current;
  AppUser? next;

  @override
  AppUser? get currentUser => current;

  @override
  Future<AuthResult> signInWithGoogle() async {
    current = next;
    return AuthResult(user: next, failed: next == null);
  }

  @override
  Future<void> signOut() async => current = null;

  @override
  Future<DeleteAccountResult> deleteAccount() async {
    current = null;
    return DeleteAccountResult.deleted;
  }
}

const _asha = AppUser(id: 'uid-asha', displayName: 'Asha', email: 'a@x.test');
const _ben = AppUser(id: 'uid-ben', displayName: 'Ben', email: 'b@x.test');

void main() {
  sqfliteFfiInit();

  Future<(ProviderContainer, LocalDb, _SwitchingAuthRepository)> start({
    AppUser? signedInAs,
    Map<String, Object> stored = const {},
  }) async {
    SharedPreferences.setMockInitialValues(stored);
    final prefs = await SharedPreferences.getInstance();
    final db = LocalDb(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    await db.open();
    addTearDown(db.close);
    final auth = _SwitchingAuthRepository(current: signedInAs);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(db),
        authRepositoryProvider.overrideWithValue(auth),
        mediaRepositoryProvider.overrideWithValue(const MockMediaRepository()),
      ],
    );
    addTearDown(container.dispose);
    return (container, db, auth);
  }

  Future<void> useTheApp(ProviderContainer container) async {
    await container.read(preferencesProvider.notifier).save(
          const UserPreferences(
            languages: ['English'],
            onboardingComplete: true,
          ),
        );
    final item = (await const MockMediaRepository().discover(
      const DiscoverFilters(),
    ))
        .first;
    await container
        .read(libraryProvider.notifier)
        .record(item, SwipeAction.saved);
  }

  Future<void> signIn(
    ProviderContainer container,
    _SwitchingAuthRepository auth,
    AppUser user,
  ) async {
    auth.next = user;
    await container.read(authControllerProvider.notifier).signInWithGoogle();
  }

  test('the same person keeps their data across sign-out and sign-in',
      () async {
    final (container, db, auth) = await start();
    await signIn(container, auth, _asha);
    await useTheApp(container);

    await container.read(authControllerProvider.notifier).signOut();
    expect(await db.loadAll(), hasLength(1));

    await signIn(container, auth, _asha);
    expect(await db.loadAll(), hasLength(1));
    expect(container.read(libraryProvider), hasLength(1));
    expect(container.read(preferencesProvider).onboardingComplete, isTrue);
  });

  test('a different account does not inherit the previous one\'s data',
      () async {
    final (container, db, auth) = await start();
    await signIn(container, auth, _asha);
    await useTheApp(container);
    await container.read(authControllerProvider.notifier).signOut();

    await signIn(container, auth, _ben);

    expect(await db.loadAll(), isEmpty);
    expect(container.read(libraryProvider), isEmpty);
    expect(container.read(preferencesProvider).onboardingComplete, isFalse);
    expect(container.read(authControllerProvider)?.id, _ben.id);

    // And the first person does not get the second one's data back either.
    await useTheApp(container);
    await container.read(authControllerProvider.notifier).signOut();
    await signIn(container, auth, _asha);
    expect(await db.loadAll(), isEmpty);
  });

  test('a failed sign-in erases nothing', () async {
    final (container, db, auth) = await start();
    await signIn(container, auth, _asha);
    await useTheApp(container);
    await container.read(authControllerProvider.notifier).signOut();

    auth.next = null;
    final result =
        await container.read(authControllerProvider.notifier).signInWithGoogle();

    expect(result.failed, isTrue);
    expect(await db.loadAll(), hasLength(1));
  });

  test('someone already signed in before this build keeps their data',
      () async {
    final (container, db, auth) = await start(signedInAs: _asha);
    expect(container.read(authControllerProvider)?.id, _asha.id);
    await useTheApp(container);
    await Future<void>.delayed(Duration.zero);

    await container.read(authControllerProvider.notifier).signOut();
    await signIn(container, auth, _asha);
    expect(await db.loadAll(), hasLength(1));

    await container.read(authControllerProvider.notifier).signOut();
    await signIn(container, auth, _ben);
    expect(await db.loadAll(), isEmpty);
  });

  test('deleting the account forgets who owned the data', () async {
    final (container, _, auth) = await start();
    await signIn(container, auth, _asha);
    await container.read(authControllerProvider.notifier).deleteAccount();
    final prefs = container.read(sharedPreferencesProvider);
    expect(prefs.getString(AuthController.dataOwnerKey), isNull);
  });
}
