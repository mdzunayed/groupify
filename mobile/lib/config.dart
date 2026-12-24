import 'package:flutter/foundation.dart';

/// API origin of the existing Groupify backend. Pass it at build time:
///   flutter run --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
/// Debug builds default to the local backend on loopback (Android: run `adb reverse tcp:3000 tcp:3000`).
/// Release builds have no default and must use a trusted HTTPS origin.
const _configured = String.fromEnvironment('GROUPIFY_API_URL');

String get apiBaseUrl =>
    checkedApiBaseUrl(_configured.isNotEmpty ? _configured : (kReleaseMode ? '' : 'http://127.0.0.1:3000'), allowLocalHttp: !kReleaseMode);

/// Keeps bearer-token requests on HTTPS. Debug and profile builds may also use plain HTTP to an API on the same computer:
/// loopback (an Android device reaches it through `adb reverse`) or 10.0.2.2, the Android emulator's address for the
/// computer, the same hosts the debug network security config allows. The traffic never leaves the machine. An address
/// with a user name, password, query or fragment is refused too. A refused address gives '' and the app says it is not
/// connected.
String checkedApiBaseUrl(String value, {required bool allowLocalHttp}) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return '';
  final localHttp = allowLocalHttp && uri.scheme == 'http' && const {'127.0.0.1', 'localhost', '::1', '10.0.2.2'}.contains(uri.host);
  if (uri.scheme != 'https' && !localHttp) return '';
  return uri.toString().replaceFirst(RegExp(r'/+$'), '');
}

/// The app's Geoapify key for map tiles (ADR-067). Phones and browsers ask Geoapify for tiles themselves, so this key
/// ships inside the app like any map key: it is the app's own key, restricted in the Geoapify project (an HTTP Origin
/// filter for the web app), never a key meant for a server. Without it the maps draw a plain coordinate canvas and make
/// no tile request.
const geoapifyKey = String.fromEnvironment('GROUPIFY_GEOAPIFY_KEY');

/// Account deactivation, deletion requests and recovery. The backend serves these routes only on development and test
/// servers that set GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED=true (deletion also needs GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED=true),
/// so the controls stay hidden unless the build passes --dart-define=GROUPIFY_DEV_ACCOUNT_LIFECYCLE=true.
const accountLifecycle = bool.fromEnvironment('GROUPIFY_DEV_ACCOUNT_LIFECYCLE');

/// Firebase identifiers for notifications while Groupify is closed (ADR-083), from the Firebase project's Android or iOS
/// app. They identify the app to Firebase and ship inside it like any client identifier; restrict the API key to
/// Firebase Cloud Messaging in Google Cloud. The server's service account key never goes here. Without all four, the app
/// asks for no notification permission and registers nothing.
const firebaseApiKey = String.fromEnvironment('GROUPIFY_FIREBASE_API_KEY');
const firebaseAppId = String.fromEnvironment('GROUPIFY_FIREBASE_APP_ID');
const firebaseProjectId = String.fromEnvironment('GROUPIFY_FIREBASE_PROJECT_ID');
const firebaseSenderId = String.fromEnvironment('GROUPIFY_FIREBASE_SENDER_ID');

/// Whether this build can receive notifications: phones only, with every Firebase identifier set.
bool get pushConfigured => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) &&
    firebaseApiKey.isNotEmpty && firebaseAppId.isNotEmpty && firebaseProjectId.isNotEmpty && firebaseSenderId.isNotEmpty;

/// Whether this platform can carry push-to-talk voice (ADR-084): Android and iOS. Whether the server has a voice service is
/// asked when the PTT screen opens.
bool get voicePlatform => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
