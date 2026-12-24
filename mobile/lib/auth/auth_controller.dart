import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/member_pictures.dart';
import '../api/models.dart';
import '../api/ride_names.dart';
import '../config.dart';
import '../live/push.dart';
import '../live/ride_signals.dart';
import '../live/voice.dart';
import '../live/voice_agora.dart';
import 'account_data.dart';

enum AuthStatus { loading, signedOut, signedIn, unavailable }

enum SignedOutReason { deactivated, deletionRequested, sessionEnded }

/// Why the rider was just signed out, for the sign-in screen. [recoveryUntil] comes from the server.
class SignedOutNotice {
  const SignedOutNotice(this.reason, [this.recoveryUntil]);
  final SignedOutReason reason;
  final DateTime? recoveryUntil;
}

/// Where the session token is kept: the Keychain or Keystore-backed storage on phones. A browser keeps it for its tab
/// only (session storage), as the Expo web build did, so closing the tab signs the rider out.
const sessionTokenStorage = FlutterSecureStorage(webOptions: WebOptions(useSessionStorage: true));

/// Owns the bearer session: restores it on start, checks it with /v1/auth/session, and revokes it on sign out.
class AuthController extends ChangeNotifier {
  /// [signals] makes the ride events socket for a session. By default the app's own client gets the real socket and a
  /// test's client gets none, so tests never open a connection.
  ///
  /// [push] keeps the phone registered for notifications (ADR-083). By default only the app's own client on a build with
  /// Firebase identifiers gets one.
  AuthController({FlutterSecureStorage? storage, FlutterSecureStorage? accountData, ApiClient? api,
    RideSignalFeed Function(String? Function() token)? signals, PushRegistration Function(ApiClient api)? push,
    VoiceTransport Function()? voice})
      : _storage = storage ?? sessionTokenStorage, _accountData = accountData ?? accountDataStorage,
        _makeSignals = signals ?? (api == null ? ((token) => RideSignals(tokenProvider: token)) : null),
        voiceTransport = voice ?? (api == null && voicePlatform ? AgoraVoiceTransport.new : null) {
    this.api = api ?? ApiClient(tokenProvider: () => _token);
    final make = push ?? (api == null && pushConfigured ? ((api) => PushRegistration(api: api, messaging: FirebasePushMessaging())) : null);
    this.push = make?.call(this.api);
  }

  /// Notification registration, or null when this build has none.
  late final PushRegistration? push;

  /// Makes the push-to-talk voice engine (ADR-084): Agora on phones for the app's own client, none in tests or on the web.
  final VoiceTransport Function()? voiceTransport;

  static const _tokenKey = 'groupify.session';
  static const _accountKey = 'groupify.account';
  static const _cleanupKey = 'groupify.cleanup';
  final FlutterSecureStorage _storage;
  final FlutterSecureStorage _accountData;
  late final ApiClient api;

  AuthStatus status = AuthStatus.loading;
  Account? account;
  String? _token;

  /// Set when the account was just deactivated, its deletion requested or its session found revoked.
  SignedOutNotice? notice;

  String? get token => _token;

  final RideSignalFeed Function(String? Function() token)? _makeSignals;
  RideSignalFeed? _signals;

  /// Ride change hints for the signed-in session (ADR-082), or null when there is no session or no socket.
  RideSignalFeed? get signals => _token == null ? null : (_signals ??= _makeSignals?.call(() => _token));

  Future<void> restore() async {
    status = AuthStatus.loading;
    notifyListeners();
    await _finishCleanup();
    String? stored;
    try {
      stored = await _storage.read(key: _tokenKey);
    } catch (_) {
      stored = null;
    }
    if (stored == null || !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(stored)) {
      _setSignedOut();
      return;
    }
    try {
      account = await api.session(stored);
      _token = stored;
      status = AuthStatus.signedIn;
      await _remember(account!.accountId);
      unawaited(push?.start());
    } on ApiException catch (error) {
      if (error.kind == ApiFailure.authentication) {
        // The session was revoked or ran out, possibly because the account was deactivated on another phone.
        String? accountId;
        try {
          accountId = await _storage.read(key: _accountKey);
        } catch (_) {}
        await _forget(accountId);
        _setSignedOut();
        return;
      }
      // The stored session is kept for an explicit retry when the service cannot confirm it.
      status = AuthStatus.unavailable;
    }
    notifyListeners();
  }

  Future<String> register(String username, String displayName, String password) => api.register(username, displayName, password);
  Future<String> login(String username, String password) => api.login(username, password);

  Future<void> verify(String challengeId, String code) async {
    final result = await api.verify(challengeId, code);
    await _storage.write(key: _tokenKey, value: result.token);
    _token = result.token;
    account = result.account;
    notice = null;
    status = AuthStatus.signedIn;
    await _remember(result.account.accountId);
    unawaited(push?.start());
    notifyListeners();
  }

  /// Signs out on this phone first, so a rider is never stuck in an expired session: the stored token and the local
  /// session go, then the server is asked to revoke the old token as a best effort. A 401 or a network error there does
  /// not matter, because this phone no longer holds the token.
  Future<void> signOut() async {
    final current = _token;
    final device = push?.detach();
    try {
      await _storage.delete(key: _tokenKey);
    } catch (_) {}
    _setSignedOut();
    if (current != null) {
      unawaited(_revoke(current, device));
    } else if (device != null) {
      unawaited(push!.release(device));
    }
  }

  Future<void> _revoke(String token, [String? device]) async {
    // Notifications stop first, while the session can still say which phone to forget.
    if (device != null) await push?.release(device, session: token);
    try {
      await api.logout(token);
    } catch (_) {
      // Best effort: the token is already gone from this phone.
    }
  }

  /// Ends a session the server refused with a 401 during use (it was revoked or ran out): this phone forgets the session
  /// and the rows it kept for the account, as a revoked session found at start does, and the rider lands on log in with
  /// a note saying why.
  Future<void> endSession() async {
    if (status != AuthStatus.signedIn) return;
    await _forget(account?.accountId);
    notice = const SignedOutNotice(SignedOutReason.sessionEnded);
    _setSignedOut();
  }

  // ---- Deactivation, deletion request and recovery ----

  Future<String> startDeactivation(String password) => api.startDeactivation(password);
  Future<String> startDeletion(String password) => api.startDeletion(password);
  Future<String> startRecovery(String username, String password) => api.startRecovery(username, password);
  Future<void> confirmRecovery(String challengeId, String code) => api.confirmRecovery(challengeId, code);

  /// Deactivates the account. Every session ends, so this phone forgets its session and the rows it kept for the account.
  Future<void> confirmDeactivation(String challengeId, String code) =>
      _close(() => api.confirmDeactivation(challengeId, code), SignedOutReason.deactivated);

  /// Requests deletion: the account is deactivated now and erased after the recovery period.
  Future<void> confirmDeletion(String challengeId, String code) =>
      _close(() => api.confirmDeletion(challengeId, code), SignedOutReason.deletionRequested);

  Future<void> _close(Future<DateTime> Function() confirm, SignedOutReason reason) async {
    final accountId = account?.accountId;
    final DateTime until;
    try {
      until = await confirm();
    } on ApiException catch (error) {
      // When an earlier answer was lost, the account is already closed and its session revoked, so a retry is refused.
      if (error.kind == ApiFailure.authentication && await _sessionEnded()) {
        await _forget(accountId);
        notice = const SignedOutNotice(SignedOutReason.sessionEnded);
        _setSignedOut();
        return;
      }
      rethrow;
    }
    await _forget(accountId);
    notice = SignedOutNotice(reason, until);
    _setSignedOut();
  }

  Future<bool> _sessionEnded() async {
    final current = _token;
    if (current == null) return true;
    try {
      await api.session(current);
      return false;
    } on ApiException catch (error) {
      return error.kind == ApiFailure.authentication;
    }
  }

  /// Clears the sign-in notice once the rider has read it.
  void dismissNotice() {
    if (notice == null) return;
    notice = null;
    notifyListeners();
  }

  Future<void> _remember(String accountId) async {
    try {
      await _storage.write(key: _accountKey, value: accountId);
    } catch (_) {}
  }

  /// Removes this phone's session and everything it kept for [accountId].
  Future<void> _forget(String? accountId) async {
    if (accountId != null) await _clearAccountData(accountId);
    try {
      await _storage.delete(key: _accountKey);
      await _storage.delete(key: _tokenKey);
    } catch (_) {}
  }

  Future<void> _clearAccountData(String accountId) async {
    try {
      await _storage.write(key: _cleanupKey, value: accountId);
      await clearAccountData(accountId, _accountData);
      await _storage.delete(key: _cleanupKey);
    } catch (_) {
      // The marker stays, so the next start repeats the cleanup. Until then the rows stay encrypted and no other account
      // reads them.
    }
  }

  Future<void> _finishCleanup() async {
    String? pending;
    try {
      pending = await _storage.read(key: _cleanupKey);
    } catch (_) {
      return;
    }
    if (pending != null) await _clearAccountData(pending);
  }

  void _setSignedOut() {
    // A session that ended elsewhere, or an account just closed, cannot tell the server; the phone's token is deleted
    // instead, so Firebase refuses it and the server forgets it at the next send. Sign out has detached it already.
    final device = push?.detach();
    if (device != null) unawaited(push!.release(device));
    final signals = _signals;
    if (signals is RideSignals) signals.close();
    _signals = null;
    _token = null;
    account = null;
    // Other riders' names and pictures are for this account's communities only.
    RideNames.clear();
    clearMemberPictures();
    status = AuthStatus.signedOut;
    notifyListeners();
  }
}
