import 'package:cineswipe/core/providers.dart';
import 'package:cineswipe/data/auth_repository.dart';
import 'package:cineswipe/data/local_db.dart';
import 'package:cineswipe/data/media_repository.dart';
import 'package:cineswipe/data/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A signed-in account whose deletion ends the way the test asks.
class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.outcome);

  final DeleteAccountResult outcome;
  bool signedIn = true;

  @override
  AppUser? get currentUser => signedIn ? MockAuthRepository.demoUser : null;

  @override
  Future<AuthResult> signInWithGoogle() async =>
      const AuthResult(failed: true);

  @override
  Future<void> signOut() async => signedIn = false;

  @override
  Future<DeleteAccountResult> deleteAccount() async {
    if (outcome == DeleteAccountResult.deleted) signedIn = false;
    return outcome;
  }
}

void main() {
  sqfliteFfiInit();

  /// A signed-in user who finished onboarding, unlocked Pro and swiped once.
  Future<(ProviderContainer, LocalDb)> signedInWithData(
    DeleteAccountResult outcome,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalDb(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    await db.open();
    addTearDown(db.close);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localDbProvider.overrideWithValue(db),
        authRepositoryProvider.overrideWithValue(_FakeAuthRepository(outcome)),
        mediaRepositoryProvider.overrideWithValue(const MockMediaRepository()),
      ],
    );
    addTearDown(container.dispose);

    await container.read(preferencesProvider.notifier).save(
          const UserPreferences(
            languages: ['English'],
            onboardingComplete: true,
            isProUnlocked: true,
          ),
        );
    final item = (await const MockMediaRepository().discover(
      const DiscoverFilters(),
    ))
        .first;
    await container
        .read(libraryProvider.notifier)
        .record(item, SwipeAction.saved);
    expect(await db.loadAll(), hasLength(1));
    return (container, db);
  }

  test('deleting the account erases local data and signs out', () async {
    final (container, db) = await signedInWithData(
      DeleteAccountResult.deleted,
    );

    final result =
        await container.read(authControllerProvider.notifier).deleteAccount();

    expect(result, DeleteAccountResult.deleted);
    expect(container.read(authControllerProvider), isNull);
    expect(container.read(libraryProvider), isEmpty);
    expect(await db.loadAll(), isEmpty);

    final prefs = container.read(preferencesProvider);
    expect(prefs.onboardingComplete, isFalse);
    expect(prefs.isProUnlocked, isFalse);
    expect(prefs.languages, isEmpty);
    // What is on disk, not just what is in memory.
    final stored = container.read(preferencesStoreProvider).load();
    expect(stored.onboardingComplete, isFalse);
    expect(stored.isProUnlocked, isFalse);
  });

  for (final outcome in [
    DeleteAccountResult.cancelled,
    DeleteAccountResult.failed,
  ]) {
    test('a ${outcome.name} deletion keeps the account and its data',
        () async {
      final (container, db) = await signedInWithData(outcome);

      final result = await container
          .read(authControllerProvider.notifier)
          .deleteAccount();

      expect(result, outcome);
      expect(container.read(authControllerProvider), isNotNull);
      expect(container.read(libraryProvider), hasLength(1));
      expect(await db.loadAll(), hasLength(1));
      expect(container.read(preferencesProvider).isProUnlocked, isTrue);
    });
  }

  test('deleting the demo account forgets the demo sign-in', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repository = MockAuthRepository(prefs);
    await repository.signInWithGoogle();
    expect(repository.currentUser, isNotNull);

    expect(await repository.deleteAccount(), DeleteAccountResult.deleted);
    expect(repository.currentUser, isNull);
  });

  test('without Firebase there is no account to delete', () async {
    expect(
      await const UnavailableAuthRepository().deleteAccount(),
      DeleteAccountResult.failed,
    );
  });
}
