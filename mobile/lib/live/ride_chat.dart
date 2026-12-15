import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/models.dart';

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

/// A message on its way to the server. The key and the exact text stay together, so a retry after an unclear failure
/// cannot create a second copy.
class PendingMessage {
  PendingMessage({required this.key, required this.text, required this.announcement});
  final String key;
  final String text;
  final bool announcement;
  bool sending = true;
  String? problem;
}

/// The ride's recent messages while the rider has chat open and the app is in the foreground. Messages are cleared
/// when chat closes or a refresh fails. Targeted messages that reach the open chat are acknowledged as delivered;
/// "read" is only sent when the rider asks for it.
class RideChat extends ChangeNotifier {
  RideChat({required this.api, required this.communityId, required this.rideId, this.interval = const Duration(seconds: 10)});

  final ApiClient api;
  final String communityId;
  final String rideId;
  final Duration interval;

  bool open = false;
  bool loading = false;

  /// Set once the ride is no longer open to this rider; chat stays closed after that.
  String? ended;
  List<ChatMessage> messages = const [];
  ApiException? error;

  /// The message being sent, or one whose result is unclear. It survives closing chat while the live screen is open.
  PendingMessage? pending;

  /// Text handed back to the composer after the server definitely refused it, with the reason.
  ({String text, String problem})? returned;

  final Set<String> _delivered = {};
  final Set<String> _read = {};
  bool markingRead = false;
  String? readProblem;

  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void openChat() {
    if (open || ended != null) return;
    open = true;
    _notify();
    unawaited(refresh());
  }

  /// Closes chat for good because the ride ended or the rider is no longer on it.
  void shutDown(String reason) {
    ended = reason;
    pending = null;
    close();
  }

  /// Stops polling and forgets the displayed messages. A pending message is kept for a retry.
  void close() {
    open = false;
    _generation++;
    _timer?.cancel();
    _timer = null;
    messages = const [];
    error = null;
    loading = false;
    readProblem = null;
    _notify();
  }

  Future<void> refresh() async {
    if (!open || _disposed) return;
    _timer?.cancel();
    _timer = null;
    final generation = ++_generation;
    loading = true;
    _notify();
    ApiException? failure;
    List<ChatMessage> result = const [];
    try {
      result = await api.chatMessages(communityId, rideId);
    } on ApiException catch (caught) {
      failure = caught;
    }
    if (_disposed || generation != _generation) return;
    loading = false;
    error = failure;
    messages = failure == null ? List.unmodifiable(result) : const [];
    if (failure == null || failure.kind == ApiFailure.network || failure.kind == ApiFailure.unavailable ||
        failure.kind == ApiFailure.rateLimited) {
      _timer = Timer(interval, refresh);
    }
    _notify();
    if (failure == null) await _acknowledgeDelivered(generation);
  }

  List<ChatMessage> get _targeted => [for (final m in messages) if (m.relation == ChatRelation.recipient) m];

  Future<void> _acknowledgeDelivered(int generation) async {
    final ids = [for (final m in _targeted) if (!_delivered.contains(m.id)) m.id];
    for (var start = 0; start < ids.length; start += 50) {
      if (_disposed || generation != _generation) return;
      final batch = ids.sublist(start, start + 50 > ids.length ? ids.length : start + 50);
      try {
        await api.acknowledgeChat(communityId, rideId, batch);
        _delivered.addAll(batch);
      } on ApiException {
        // Unconfirmed acknowledgements are tried again after the next refresh; the operation is idempotent.
        return;
      }
    }
  }

  /// Messages sent to this rider that are on screen and not yet marked read in this session.
  List<ChatMessage> get unread => [for (final m in _targeted) if (!_read.contains(m.id)) m];

  /// Marks the displayed messages that were sent to this rider as read, because the rider asked to.
  Future<void> markDisplayedRead() async {
    final ids = [for (final m in unread) m.id];
    if (ids.isEmpty || markingRead) return;
    markingRead = true;
    readProblem = null;
    _notify();
    try {
      for (var start = 0; start < ids.length; start += 50) {
        final batch = ids.sublist(start, start + 50 > ids.length ? ids.length : start + 50);
        await api.acknowledgeChat(communityId, rideId, batch, status: 'read');
        _read.addAll(batch);
        _delivered.addAll(batch);
      }
    } on ApiException catch (failure) {
      readProblem = 'Not all messages were marked read. ${failure.message}';
    }
    markingRead = false;
    _notify();
  }

  /// Sends [text] (already checked with [chatText]). Only one message is in flight or unclear at a time.
  Future<void> send(String text, {bool announcement = false}) async {
    if (pending != null) return;
    returned = null;
    pending = PendingMessage(key: newRequestKey(), text: text, announcement: announcement);
    await _deliver();
  }

  /// Sends the unclear message again with the same key and text.
  Future<void> retry() async {
    final message = pending;
    if (message == null || message.sending) return;
    await _deliver();
  }

  /// Gives up on an unclear message. It may still have reached the server.
  void discard() {
    if (pending?.sending ?? true) return;
    pending = null;
    _notify();
  }

  Future<void> _deliver() async {
    final message = pending!;
    message
      ..sending = true
      ..problem = null;
    _notify();
    try {
      final stored = await api.sendChatMessage(communityId, rideId, requestKey: message.key, text: message.text,
        announcement: message.announcement);
      if (_disposed) return;
      pending = null;
      if (open && !messages.any((m) => m.id == stored.id)) {
        messages = List.unmodifiable([...messages, stored]..sort((a, b) => a.sequence.compareTo(b.sequence)));
      }
    } on ApiException catch (failure) {
      if (_disposed) return;
      message.sending = false;
      final unclear = failure.kind == ApiFailure.network || failure.kind == ApiFailure.unavailable ||
          failure.kind == ApiFailure.protocol || failure.kind == ApiFailure.rateLimited;
      if (unclear) {
        message.problem = 'Not confirmed. ${failure.message}';
      } else {
        pending = null;
        returned = (text: message.text, problem: switch (failure.kind) {
          ApiFailure.forbidden => message.announcement
              ? 'Only the ride Leader can post announcements, and only while joined to the ride.'
              : 'Only riders who joined this ride can send messages.',
          ApiFailure.conflict => 'Chat is closed because the ride is no longer active.',
          ApiFailure.invalid => 'The server did not accept this text.',
          _ => failure.message,
        });
      }
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
