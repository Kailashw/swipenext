import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Sends uncaught errors to Firebase Crashlytics.
///
/// Only release builds report, and only when Firebase started: debug and
/// profile builds, and builds without google-services.json, send nothing.
/// No user id, name or email is attached to a report, and nothing the app
/// stores (swipes, watchlist, preferences) is included.
///
/// Call after Firebase has been initialised. Never throws: a problem starting
/// crash reporting must not stop the app from opening.
Future<void> startCrashReporting({bool enabled = kReleaseMode}) async {
  try {
    if (Firebase.apps.isEmpty) return;
    final crashlytics = FirebaseCrashlytics.instance;
    await crashlytics.setCrashlyticsCollectionEnabled(enabled);
    if (!enabled) return;

    // Errors thrown while building, laying out or painting widgets.
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      unawaited(crashlytics.recordFlutterFatalError(details));
    };

    // Everything else that nothing caught, such as a failed Future.
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(crashlytics.recordError(error, stack, fatal: true));
      return true;
    };
  } catch (_) {
    // Crash reporting is optional.
  }
}
