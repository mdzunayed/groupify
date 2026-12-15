import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/models.dart';

enum AuthStatus { loading, signedOut, signedIn, unavailable }

/// Owns the bearer session: restores it on start, checks it with /v1/auth/session, and revokes it on sign out.
class AuthController extends ChangeNotifier {
  AuthController({FlutterSecureStorage? storage, ApiClient? api}) : _storage = storage ?? const FlutterSecureStorage() {
    this.api = api ?? ApiClient(tokenProvider: () => _token);
  }

  static const _tokenKey = 'groupify.session';
  final FlutterSecureStorage _storage;
  late final ApiClient api;

  AuthStatus status = AuthStatus.loading;
  Account? account;
  String? _token;

  String? get token => _token;

  Future<void> restore() async {
    status = AuthStatus.loading;
    notifyListeners();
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
    } on ApiException catch (error) {
      if (error.kind == ApiFailure.authentication) {
        await _storage.delete(key: _tokenKey);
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
    status = AuthStatus.signedIn;
    notifyListeners();
  }

  Future<void> signOut() async {
    final current = _token;
    if (current != null) await api.logout(current);
    await _storage.delete(key: _tokenKey);
    _setSignedOut();
  }

  void _setSignedOut() {
    _token = null;
    account = null;
    status = AuthStatus.signedOut;
    notifyListeners();
  }
}
