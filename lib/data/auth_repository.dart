import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppUser {
  const AppUser({
    required this.id,
    required this.displayName,
    required this.email,
    this.photoUrl,
    this.isDemo = false,
  });

  final String id;
  final String displayName;
  final String email;
  final String? photoUrl;

  /// True for the simulated account used when Firebase is not configured.
  final bool isDemo;

  String get initials {
    final parts = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

class AuthResult {
  const AuthResult({
    this.user,
    this.usedDemoFallback = false,
    this.failed = false,
  });

  /// Null when the user dismissed the Google account picker or sign-in failed.
  final AppUser? user;

  /// True when the sign-in was simulated locally (debug builds only).
  final bool usedDemoFallback;

  /// True when sign-in was attempted and did not succeed. Never set together
  /// with a [user]: a failed sign-in leaves the app signed out.
  final bool failed;
}

enum DeleteAccountResult {
  /// The account no longer exists and the app is signed out.
  deleted,

  /// The user backed out of confirming with Google. Nothing changed.
  cancelled,

  /// The account could not be deleted. Nothing changed.
  failed,
}

abstract class AuthRepository {
  /// The signed-in user restored from the last session, if any.
  AppUser? get currentUser;

  Future<AuthResult> signInWithGoogle();

  Future<void> signOut();

  /// Permanently deletes the signed-in account. On anything other than
  /// [DeleteAccountResult.deleted] the account and the session are untouched.
  Future<DeleteAccountResult> deleteAccount();
}

/// Debug builds only: `--dart-define=DEMO_SIGN_IN=true` uses the local demo
/// account instead of Google sign-in. Not a secret, and release builds
/// ignore it.
const bool kDemoSignIn = bool.fromEnvironment('DEMO_SIGN_IN');

/// Returns the real repository when Firebase is configured.
///
/// Without Firebase, debug builds get the local demo account so the app can be
/// developed offline. Release builds never get it: sign-in reports a failure
/// instead of letting anyone in as a made-up user.
///
/// [forceDemo] picks the demo account even when Firebase is configured, for
/// trying a debug build on an emulator that has no Google account. It does
/// nothing unless [allowDemo] is also true, so a release build ignores it.
Future<AuthRepository> createAuthRepository(
  SharedPreferences prefs, {
  bool allowDemo = !kReleaseMode,
  bool forceDemo = kDemoSignIn,
}) async {
  if (forceDemo && allowDemo) return MockAuthRepository(prefs);
  try {
    await Firebase.initializeApp().timeout(const Duration(seconds: 4));
    return FirebaseAuthRepository();
  } catch (_) {
    // No google-services.json, or Firebase could not start.
    return allowDemo
        ? MockAuthRepository(prefs)
        : const UnavailableAuthRepository();
  }
}

/// Used by release builds that have no working Firebase: nobody can sign in.
class UnavailableAuthRepository implements AuthRepository {
  const UnavailableAuthRepository();

  @override
  AppUser? get currentUser => null;

  @override
  Future<AuthResult> signInWithGoogle() async =>
      const AuthResult(failed: true);

  @override
  Future<void> signOut() async {}

  @override
  Future<DeleteAccountResult> deleteAccount() async =>
      DeleteAccountResult.failed;
}

/// Simulated Google account, remembered across launches. Debug builds only.
class MockAuthRepository implements AuthRepository {
  MockAuthRepository(this._prefs);

  final SharedPreferences _prefs;

  static const _signedInKey = 'demo_signed_in';

  static const AppUser demoUser = AppUser(
    id: 'demo-google-user',
    displayName: 'Demo Viewer',
    email: 'demo.viewer@example.com',
    isDemo: true,
  );

  @override
  AppUser? get currentUser =>
      (_prefs.getBool(_signedInKey) ?? false) ? demoUser : null;

  @override
  Future<AuthResult> signInWithGoogle() async {
    // A short pause so the button's loading state is visible, as with a real
    // account picker.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    await _prefs.setBool(_signedInKey, true);
    return const AuthResult(user: demoUser, usedDemoFallback: true);
  }

  @override
  Future<void> signOut() async {
    await _prefs.setBool(_signedInKey, false);
  }

  @override
  Future<DeleteAccountResult> deleteAccount() async {
    await _prefs.remove(_signedInKey);
    return DeleteAccountResult.deleted;
  }
}

/// Google Sign-In through Firebase Auth. A failure is reported to the caller
/// and leaves the app signed out; it never signs anyone in as a demo user.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository();

  bool _googleInitialized = false;

  fb.FirebaseAuth get _auth => fb.FirebaseAuth.instance;

  @override
  AppUser? get currentUser {
    final user = _auth.currentUser;
    return user != null ? _toAppUser(user) : null;
  }

  @override
  Future<AuthResult> signInWithGoogle() async {
    try {
      final credential = await _googleCredential();
      final result = await _auth.signInWithCredential(credential);
      final user = result.user;
      if (user == null) return const AuthResult(failed: true);
      return AuthResult(user: _toAppUser(user));
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return const AuthResult();
      }
      _logFailure(error.code);
      return const AuthResult(failed: true);
    } catch (error) {
      _logFailure(error.runtimeType);
      return const AuthResult(failed: true);
    }
  }

  /// Shows the Google account picker and returns a Firebase credential for
  /// the chosen account.
  Future<fb.AuthCredential> _googleCredential() async {
    final google = GoogleSignIn.instance;
    if (!_googleInitialized) {
      await google.initialize();
      _googleInitialized = true;
    }
    final account = await google.authenticate();
    return fb.GoogleAuthProvider.credential(
      idToken: account.authentication.idToken,
    );
  }

  /// Logs only the kind of failure, and only in debug builds, so no account
  /// details reach the device log.
  void _logFailure(Object kind) {
    if (kDebugMode) debugPrint('Google account request failed: $kind');
  }

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
      if (_googleInitialized) await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Already signed out locally; nothing else to undo.
    }
  }

  @override
  Future<DeleteAccountResult> deleteAccount() async {
    final user = _auth.currentUser;
    if (user == null) return DeleteAccountResult.failed;
    try {
      // Firebase only deletes an account right after a sign-in, so the user
      // confirms with Google first. Picking a different Google account makes
      // the re-authentication fail, and nothing is deleted.
      final credential = await _googleCredential();
      await user.reauthenticateWithCredential(credential);
      await user.delete();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return DeleteAccountResult.cancelled;
      }
      _logFailure(error.code);
      return DeleteAccountResult.failed;
    } catch (error) {
      _logFailure(error.runtimeType);
      return DeleteAccountResult.failed;
    }

    // The account is gone. Also withdraw the app's access to the Google
    // account; a failure here does not bring the account back.
    try {
      await GoogleSignIn.instance.disconnect();
    } catch (_) {}
    try {
      await _auth.signOut();
    } catch (_) {}
    return DeleteAccountResult.deleted;
  }

  AppUser _toAppUser(fb.User user) {
    final email = user.email ?? '';
    final name = user.displayName;
    return AppUser(
      id: user.uid,
      displayName: (name == null || name.isEmpty)
          ? (email.isEmpty ? 'Google user' : email.split('@').first)
          : name,
      email: email,
      photoUrl: user.photoURL,
    );
  }
}
