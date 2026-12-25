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

abstract class AuthRepository {
  /// The signed-in user restored from the last session, if any.
  AppUser? get currentUser;

  Future<AuthResult> signInWithGoogle();

  Future<void> signOut();
}

/// Returns the real repository when Firebase is configured.
///
/// Without Firebase, debug builds get the local demo account so the app can be
/// developed offline. Release builds never get it: sign-in reports a failure
/// instead of letting anyone in as a made-up user.
Future<AuthRepository> createAuthRepository(
  SharedPreferences prefs, {
  bool allowDemo = !kReleaseMode,
}) async {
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
      final google = GoogleSignIn.instance;
      if (!_googleInitialized) {
        await google.initialize();
        _googleInitialized = true;
      }
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      final credential = fb.GoogleAuthProvider.credential(idToken: idToken);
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

  /// Logs only the kind of failure, and only in debug builds, so no account
  /// details reach the device log.
  void _logFailure(Object kind) {
    if (kDebugMode) debugPrint('Google sign-in failed: $kind');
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
