import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Longest chat text the server accepts, in Unicode code points.
const chatTextLimit = 2000;

/// Cleans a typed message the way the server will judge it: Windows line endings become plain new lines. Returns null
/// when the text is blank, too long or holds control characters the server refuses.
String? chatText(String input) {
  final text = input.replaceAll('\r\n', '\n');
  if (text.trim().isEmpty || text.runes.length > chatTextLimit) return null;
  for (final rune in text.runes) {
    final control = (rune < 32 && rune != 9 && rune != 10) || rune == 127;
    if (control || (rune >= 0xD800 && rune <= 0xDFFF)) return null;
  }
  return text;
}

/// A ride chat message written on this phone that the server has not confirmed yet. The request key is the server's
/// idempotency key, so sending it again with the same text cannot create a second copy.
@immutable
class ChatDraft {
  const ChatDraft({required this.requestKey, required this.text, required this.announcement, required this.createdAt});
  final String requestKey;
  final String text;
  final bool announcement;
  final DateTime createdAt;

  Map<String, Object> toJson() => {'requestKey': requestKey, 'kind': announcement ? 'announcement' : 'text', 'text': text,
    'createdAt': createdAt.toUtc().toIso8601String()};

  static ChatDraft? fromJson(Object? json) {
    if (json is! Map || json.length != 4) return null;
    final key = json['requestKey'], kind = json['kind'], text = json['text'], created = json['createdAt'];
    if (key is! String || !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(key) ||
        (kind != 'text' && kind != 'announcement') || text is! String || chatText(text) != text || created is! String) {
      return null;
    }
    final at = DateTime.tryParse(created);
    if (at == null || !at.isUtc) return null;
    return ChatDraft(requestKey: key, text: text, announcement: kind == 'announcement', createdAt: at);
  }
}

/// Keeps one rider's unsent messages for one ride until the server confirms them
/// ([ADR-065](../../../docs/01-architecture/architecture-decisions/ADR-065-flutter-chat-drafts.md)). A message is saved
/// before it is sent and removed once the server stored it.
abstract class ChatQueue {
  /// Whether saved messages survive the app being closed.
  bool get persistent;

  /// The saved messages of [scope], oldest first.
  Future<List<ChatDraft>> read(String scope);

  /// Replaces the saved messages of [scope]; an empty list removes them.
  Future<void> write(String scope, List<ChatDraft> drafts);

  /// At most this many messages wait for one ride.
  static const maxDrafts = 100;

  /// Encrypted storage on phones: Android Keystore keys, and the iOS Keychain on this device only. A browser cannot keep
  /// it encrypted, so on the web unsent messages stay in memory only, while the page is open.
  static ChatQueue platform() => kIsWeb ? _web : SecureChatQueue();
  static final _web = MemoryChatQueue();
}

class SecureChatQueue implements ChatQueue {
  SecureChatQueue({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));
  final FlutterSecureStorage _storage;

  @override
  bool get persistent => true;

  /// The scope starts with the signed-in account id, so closing the account or finding its session revoked removes these
  /// rows with the rest of that account's data on the phone.
  String _key(String scope) => 'groupify.chat.v1.$scope';

  @override
  Future<List<ChatDraft>> read(String scope) async {
    final raw = await _storage.read(key: _key(scope));
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) throw const FormatException('drafts');
      return [
        for (final item in list) ChatDraft.fromJson(item) ?? (throw const FormatException('draft')),
      ];
    } on FormatException {
      // Rows this version cannot read cannot be sent again safely, so they are removed rather than guessed at.
      await _storage.delete(key: _key(scope));
      return const [];
    }
  }

  @override
  Future<void> write(String scope, List<ChatDraft> drafts) => drafts.isEmpty
      ? _storage.delete(key: _key(scope))
      : _storage.write(key: _key(scope), value: jsonEncode([for (final draft in drafts) draft.toJson()]));
}

/// Keeps unsent messages only while the app runs. Nothing is written to disk.
class MemoryChatQueue implements ChatQueue {
  final _rows = <String, List<ChatDraft>>{};

  @override
  bool get persistent => false;

  @override
  Future<List<ChatDraft>> read(String scope) async => List.of(_rows[scope] ?? const []);

  @override
  Future<void> write(String scope, List<ChatDraft> drafts) async {
    if (drafts.isEmpty) {
      _rows.remove(scope);
    } else {
      _rows[scope] = List.of(drafts);
    }
  }
}
