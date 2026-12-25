import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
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
  const AuthResult({this.user, this.usedDemoFallback = false});

  /// Null when the user dismissed the Google account picker.
  final AppUser? user;

  /// True when the sign-in was simulated locally.
  final bool usedDemoFallback;
}

abstract class AuthRepository {
  /// The signed-in user restored from the last session, if any.
  AppUser? get currentUser;

  Future<AuthResult> signInWithGoogle();

  Future<void> signOut();
}

/// Tries Firebase and returns the real repository when it is configured;
/// otherwise returns the local demo repository so the app still boots.
Future<AuthRepository> createAuthRepository(SharedPreferences prefs) async {
  final mock = MockAuthRepository(prefs);
  try {
    await Firebase.initializeApp().timeout(const Duration(seconds: 4));
    return FirebaseAuthRepository(fallback: mock);
  } catch (_) {
    // No google-services.json (or no Firebase at all): run in demo mode.
    return mock;
  }
}

/// Simulated Google account, remembered across launches.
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

/// Google Sign-In through Firebase Auth. Any failure other than the user
/// cancelling falls back to the demo account, so sign-in never dead-ends.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({required this._fallback});

  final MockAuthRepository _fallback;
  bool _googleInitialized = false;

  fb.FirebaseAuth get _auth => fb.FirebaseAuth.instance;

  @override
  AppUser? get currentUser {
    final user = _auth.currentUser;
    return user != null ? _toAppUser(user) : _fallback.currentUser;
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
      if (user == null) return await _fallback.signInWithGoogle();
      return AuthResult(user: _toAppUser(user));
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return const AuthResult();
      }
      return _fallback.signInWithGoogle();
    } catch (_) {
      return _fallback.signInWithGoogle();
    }
  }

  @override
  Future<void> signOut() async {
    await _fallback.signOut();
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
