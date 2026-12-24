import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../config.dart';

/// What a tapped notification is about (ADR-083).
enum PushKind { sos, rideStarted, chat }

/// A notification the rider tapped: which ride to open.
class PushOpen {
  const PushOpen(this.kind, this.communityId, this.rideId);
  final PushKind kind;
  final String communityId;
  final String rideId;

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

  /// The notification's data, or null when it is not one of Groupify's.
  static PushOpen? fromData(Map<String, dynamic> data) {
    final kind = switch (data['type']) {
      'sos' => PushKind.sos,
      'ride_started' => PushKind.rideStarted,
      'chat' => PushKind.chat,
      _ => null,
    };
    final community = data['communityId'], ride = data['rideId'];
    if (kind == null || community is! String || ride is! String || !_uuid.hasMatch(community) || !_uuid.hasMatch(ride)) {
      return null;
    }
    return PushOpen(kind, community.toLowerCase(), ride.toLowerCase());
  }
}

/// The phone's notification service. Firebase Cloud Messaging on phones; a fake in tests.
abstract class PushMessaging {
  /// Asks to show notifications. True when the rider allows them.
  Future<bool> requestPermission();
  Future<String?> token();
  Stream<String> get tokenRefresh;

  /// Notifications tapped while Groupify was running in the background.
  Stream<Map<String, dynamic>> get opened;

  /// The notification that started Groupify, if one did.
  Future<Map<String, dynamic>?> initialOpen();

  /// Deletes this phone's token, so Firebase refuses it and the server forgets it at the next send.
  Future<void> forget();

  /// 'android' or 'ios'.
  String get platform;
}

/// Firebase Cloud Messaging, set up from the build's Firebase identifiers (`lib/config.dart`).
class FirebasePushMessaging implements PushMessaging {
  Future<FirebaseMessaging>? _ready;

  Future<FirebaseMessaging> _messaging() => _ready ??= () async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: const FirebaseOptions(apiKey: firebaseApiKey, appId: firebaseAppId,
        messagingSenderId: firebaseSenderId, projectId: firebaseProjectId));
    }
    return FirebaseMessaging.instance;
  }();

  @override
  String get platform => defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  @override
  Future<bool> requestPermission() async {
    final settings = await (await _messaging()).requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  // The backend sends to FCM registration tokens (ADR-083). Firebase's newer installation-ID registration is opt-in and
  // turns this token API off, so the token API stays until the backend moves to installation IDs.
  @override
  // ignore: deprecated_member_use
  Future<String?> token() async => (await _messaging()).getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefresh => Stream.fromFuture(_messaging()).asyncExpand((messaging) => messaging.onTokenRefresh);

  @override
  Stream<Map<String, dynamic>> get opened =>
      Stream.fromFuture(_messaging()).asyncExpand((_) => FirebaseMessaging.onMessageOpenedApp.map((message) => message.data));

  @override
  // ignore: deprecated_member_use
  Future<void> forget() async => (await _messaging()).deleteToken();

  @override
  Future<Map<String, dynamic>?> initialOpen() async => (await (await _messaging()).getInitialMessage())?.data;
}

/// Keeps this phone registered for the signed-in rider's notifications (ADR-083): after sign in it asks for permission,
/// registers the token and registers it again whenever Firebase changes it; on sign out it unregisters with the session
/// that is about to end. Every step is best effort: notifications never stop a rider from using the app.
class PushRegistration {
  PushRegistration({required this.api, required this.messaging});

  final ApiClient api;
  final PushMessaging messaging;
  final _opened = StreamController<PushOpen>.broadcast();
  StreamSubscription<String>? _refresh;
  StreamSubscription<Map<String, dynamic>>? _taps;
  String? _registered;
  PushOpen? _pending;
  bool _started = false;

  /// Notifications the rider tapped, to open the ride.
  Stream<PushOpen> get opened => _opened.stream;

  /// The token registered for this session, if any.
  String? get registered => _registered;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      _taps ??= messaging.opened.listen(_tapped, onError: (_) {});
      final initial = await messaging.initialOpen();
      if (initial != null) _tapped(initial);
      if (!await messaging.requestPermission()) return;
      final token = await messaging.token();
      if (token != null) await _register(token);
      _refresh ??= messaging.tokenRefresh.listen((token) => unawaited(_register(token)), onError: (_) {});
    } catch (_) {
      // No Google Play services, no network, or a refusal: the app works the same without notifications.
    }
  }

  Future<void> _register(String token) async {
    if (!_started) return;
    try {
      await api.registerPushDevice(token, messaging.platform);
      _registered = token;
    } catch (_) {}
  }

  void _tapped(Map<String, dynamic> data) {
    final open = PushOpen.fromData(data);
    if (open == null || _opened.isClosed) return;
    // A tap that started the app arrives before any screen listens; the shell takes it when it opens.
    if (_opened.hasListener) {
      _opened.add(open);
    } else {
      _pending = open;
    }
  }

  /// The tap that arrived while nothing listened, once.
  PushOpen? takePending() {
    final open = _pending;
    _pending = null;
    return open;
  }

  /// Stops following token changes and hands back the registered token, if any. Called as the session ends.
  String? detach() {
    _started = false;
    unawaited(_refresh?.cancel());
    _refresh = null;
    final token = _registered;
    _registered = null;
    return token;
  }

  /// Forgets [token]: on the server with [session], the session being signed out, while it still works; and on the phone,
  /// so a session that ended elsewhere (and cannot tell the server) gets no more notifications either.
  Future<void> release(String token, {String? session}) async {
    if (session != null) {
      try {
        await api.removePushDevice(token, session: session).timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    try {
      await messaging.forget().timeout(const Duration(seconds: 5));
    } catch (_) {}
  }
}
