import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/member_pictures.dart';
import '../api/models.dart';
import '../api/ride_names.dart';
import 'account_data.dart';

enum AuthStatus { loading, signedOut, signedIn, unavailable }

enum SignedOutReason { deactivated, deletionRequested, sessionEnded }

/// Why the rider was just signed out, for the sign-in screen. [recoveryUntil] comes from the server.
class SignedOutNotice {
  const SignedOutNotice(this.reason, [this.recoveryUntil, this.byPhone = false]);
  final SignedOutReason reason;
  final DateTime? recoveryUntil;

  /// The account had no password, so it signs in and recovers with its phone number.
  final bool byPhone;
}

/// Where the session token is kept: the Keychain or Keystore-backed storage on phones. A browser keeps it for its tab
/// only (session storage), as the Expo web build did, so closing the tab signs the rider out.
const sessionTokenStorage = FlutterSecureStorage(webOptions: WebOptions(useSessionStorage: true));

/// Owns the bearer session: restores it on start, checks it with /v1/auth/session, and revokes it on sign out.
class AuthController extends ChangeNotifier {
  AuthController({FlutterSecureStorage? storage, FlutterSecureStorage? accountData, ApiClient? api})
      : _storage = storage ?? sessionTokenStorage, _accountData = accountData ?? accountDataStorage {
    this.api = api ?? ApiClient(tokenProvider: () => _token);
  }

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

  Future<void> verify(String challengeId, String code) async => _signIn(await api.verify(challengeId, code));

  // ---- Phone sign-in ----

  Future<String> startPhone(String phone) => api.startPhone(phone);

  /// Checks a phone code. True when the rider is signed in now; false for a new number, which [registerPhone] turns
  /// into an account with the same challenge.
  Future<bool> verifyPhone(String challengeId, String code) async {
    final result = await api.verifyPhone(challengeId, code);
    if (result == null) return false;
    await _signIn(result);
    return true;
  }

  Future<void> registerPhone(String challengeId, String username, String displayName) async =>
      _signIn(await api.registerPhone(challengeId, username, displayName));

  Future<String> startPhoneLink(String phone) => api.startPhoneLink(phone);

  /// Adds the phone number to the signed-in account.
  Future<void> confirmPhoneLink(String challengeId, String code) async {
    account = await api.confirmPhoneLink(challengeId, code);
    notifyListeners();
  }

  Future<void> _signIn(({String token, Account account}) result) async {
    await _storage.write(key: _tokenKey, value: result.token);
    _token = result.token;
    account = result.account;
    notice = null;
    status = AuthStatus.signedIn;
    await _remember(result.account.accountId);
    notifyListeners();
  }

  Future<void> signOut() async {
    final current = _token;
    if (current != null) await api.logout(current);
    await _storage.delete(key: _tokenKey);
    _setSignedOut();
  }

  // ---- Deactivation, deletion request and recovery ----

  /// [password] is null for an account without one; the code then goes to its phone.
  Future<String> startDeactivation(String? password) => api.startDeactivation(password);
  Future<String> startDeletion(String? password) => api.startDeletion(password);
  Future<String> startRecovery(String username, String password) => api.startRecovery(username, password);
  Future<String> startPhoneRecovery(String phone) => api.startPhoneRecovery(phone);
  Future<void> confirmRecovery(String challengeId, String code) => api.confirmRecovery(challengeId, code);

  /// Deactivates the account. Every session ends, so this phone forgets its session and the rows it kept for the account.
  Future<void> confirmDeactivation(String challengeId, String code) =>
      _close(() => api.confirmDeactivation(challengeId, code), SignedOutReason.deactivated);

  /// Requests deletion: the account is deactivated now and erased after the recovery period.
  Future<void> confirmDeletion(String challengeId, String code) =>
      _close(() => api.confirmDeletion(challengeId, code), SignedOutReason.deletionRequested);

  Future<void> _close(Future<DateTime> Function() confirm, SignedOutReason reason) async {
    final accountId = account?.accountId;
    final byPhone = account?.hasPassword == false;
    final DateTime until;
    try {
      until = await confirm();
    } on ApiException catch (error) {
      // When an earlier answer was lost, the account is already closed and its session revoked, so a retry is refused.
      if (error.kind == ApiFailure.authentication && await _sessionEnded()) {
        await _forget(accountId);
        notice = SignedOutNotice(SignedOutReason.sessionEnded, null, byPhone);
        _setSignedOut();
        return;
      }
      rethrow;
    }
    await _forget(accountId);
    notice = SignedOutNotice(reason, until, byPhone);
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
    _token = null;
    account = null;
    // Other riders' names and pictures are for this account's communities only.
    RideNames.clear();
    clearMemberPictures();
    status = AuthStatus.signedOut;
    notifyListeners();
  }
}
