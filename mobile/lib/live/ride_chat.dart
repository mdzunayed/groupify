import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import 'chat_queue.dart';
import 'ride_signals.dart';

export 'chat_queue.dart' show chatText, chatTextLimit;

/// A message written on this phone that the server has not confirmed. The key and the exact text stay together, so a
/// retry after an unclear failure cannot create a second copy.
class PendingMessage {
  PendingMessage({required this.key, required this.text, required this.announcement, required this.createdAt});

  /// A message saved before the app closed. A try may have reached the server before then.
  PendingMessage.saved(ChatDraft draft)
      : key = draft.requestKey, text = draft.text, announcement = draft.announcement, createdAt = draft.createdAt, unclear = true,
        stored = true;

  final String key;
  final String text;
  final bool announcement;
  final DateTime createdAt;

  /// The phone confirmed it is saved. A message is only sent once it is, so one the rider was told could not be saved
  /// is never sent.
  bool stored = false;

  /// On its way to the server now.
  bool sending = false;

  /// Why the last try did not get a confirmation, when it did not.
  String? problem;

  /// An earlier try had no clear answer, so the message may already be on the server.
  bool unclear = false;

  /// The server refused it, so it is not tried again automatically until chat is opened again.
  bool held = false;

  ChatDraft get draft => ChatDraft(requestKey: key, text: text, announcement: announcement, createdAt: createdAt);
}

/// The ride's recent messages while the rider has chat open and the app is in the foreground. Messages are cleared
/// when chat closes or a refresh fails. Targeted messages that reach the open chat are acknowledged as delivered;
/// "read" is only sent when the rider asks for it.
///
/// Messages the rider writes are saved on the phone before they are sent and wait there, in order, until the server
/// confirms them ([ADR-065](../../../docs/01-architecture/architecture-decisions/ADR-065-flutter-chat-drafts.md)).
class RideChat extends ChangeNotifier {
  /// [identity] is the signed-in account. With it, unsent messages are kept in encrypted storage under that account and
  /// ride, so they survive the app being closed; without it they are kept in memory only.
  RideChat({required this.api, required this.communityId, required this.rideId, this.interval = const Duration(seconds: 10),
    String? identity, ChatQueue? queue, this.signals, DateTime Function()? clock})
      : queue = queue ?? (identity == null ? MemoryChatQueue() : ChatQueue.platform()),
        _scope = '${identity ?? 'local'}.$communityId.$rideId',
        _clock = clock ?? DateTime.now {
    _hints = signals?.topics(communityId, rideId).listen((topics) {
      if (topics.contains(RideTopic.chat) || topics.contains(RideTopic.ride)) unawaited(refresh());
    });
  }

  final ApiClient api;
  final String communityId;
  final String rideId;
  final Duration interval;

  /// Ride change hints. While they arrive, chat refreshes on each hint and polls only every [hintedInterval].
  final RideSignalFeed? signals;
  static const hintedInterval = Duration(seconds: 60);
  StreamSubscription<Set<RideTopic>>? _hints;
  final ChatQueue queue;
  final String _scope;
  final DateTime Function() _clock;

  bool open = false;
  bool loading = false;

  /// Set once the ride is no longer open to this rider; chat stays closed after that.
  String? ended;

  /// How many unsent messages were deleted when chat closed for good, since they could no longer be sent.
  int deletedOnEnd = 0;
  List<ChatMessage> messages = const [];
  ApiException? error;

  /// Messages written on this phone and not yet confirmed, oldest first. Only the oldest is ever sent, so they reach the
  /// server in the order they were written.
  final List<PendingMessage> drafts = [];

  /// Whether the unsent messages saved on this phone were read. Sending waits until they were.
  bool draftsReady = false;

  /// Set when this phone cannot read or save unsent messages.
  String? storageProblem;

  /// Whether unsent messages survive the app being closed (not in a browser).
  bool get persistent => queue.persistent;

  /// Text handed back to the composer when it could not be saved, with the reason.
  ({String text, String problem})? returned;

  final Set<String> _delivered = {};
  final Set<String> _read = {};
  bool markingRead = false;
  String? readProblem;

  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  Future<void>? _loadingDrafts;
  Future<void> _saved = Future<void>.value();
  bool _delivering = false;
  int _failures = 0;
  DateTime? _retryAt;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void openChat() {
    if (open || ended != null) return;
    open = true;
    // Opening chat again tries the waiting messages at once, a refused one included.
    _failures = 0;
    _retryAt = null;
    for (final draft in drafts) {
      draft.held = false;
    }
    _notify();
    unawaited(loadDrafts());
    unawaited(refresh());
  }

  /// Reads the unsent messages saved on this phone for this ride. Safe to call more than once.
  Future<void> loadDrafts() {
    if (draftsReady || ended != null) return Future.value();
    return _loadingDrafts ??= () async {
      try {
        final saved = await queue.read(_scope);
        if (_disposed || ended != null) return;
        drafts
          ..clear()
          ..addAll(saved.map(PendingMessage.saved));
        draftsReady = true;
        storageProblem = null;
      } catch (_) {
        storageProblem = 'This phone cannot keep unsent messages safely, so sending is paused.';
      } finally {
        _loadingDrafts = null;
      }
      _notify();
      _replay();
    }();
  }

  /// Closes chat for good because the ride ended or the rider is no longer on it. Unsent messages can no longer be
  /// sent, so they are deleted from the phone.
  void shutDown(String reason) {
    if (ended != null) return;
    ended = reason;
    deletedOnEnd = drafts.length;
    drafts.clear();
    unawaited(_save());
    close();
  }

  /// Stops polling and forgets the displayed messages. Unsent messages are kept.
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
      _timer = Timer(signals?.isLive(rideId) == true ? hintedInterval : interval, refresh);
    }
    _notify();
    if (failure == null) {
      // A fresh read shows the rider still has access, so waiting messages may be tried again.
      _replay();
      await _acknowledgeDelivered(generation);
    }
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

  /// Saves [text] (already checked with [chatText]) on the phone, then sends it once the messages before it are sent.
  Future<void> send(String text, {bool announcement = false}) async {
    if (!open || !draftsReady || ended != null) return;
    returned = null;
    if (drafts.length >= ChatQueue.maxDrafts) {
      returned = (text: text, problem: '${ChatQueue.maxDrafts} messages are waiting to be sent. Wait for them to go, or '
        'discard some, before writing more.');
      _notify();
      return;
    }
    final message = PendingMessage(key: newRequestKey(), text: text, announcement: announcement,
      createdAt: DateTime.parse(canonicalInstant(_clock())));
    drafts.add(message);
    _notify();
    if (!await _save()) {
      drafts.remove(message);
      returned = (text: text, problem: 'This phone could not save the message, so it was not sent. Try again.');
      _notify();
      // A write queued behind the failed one may still hold the message, so the list is written again without it.
      unawaited(_save());
      return;
    }
    message.stored = true;
    if (identical(drafts.firstOrNull, message)) await _deliver();
  }

  /// Sends the oldest waiting message again now, with the same key and text.
  Future<void> retry() async {
    if (drafts.isEmpty || _delivering) return;
    _retryAt = null;
    await _deliver();
  }

  /// Removes [message] from the phone without sending it. The oldest one may already have reached the server.
  Future<void> discard(PendingMessage message) async {
    final index = drafts.indexOf(message);
    if (index < 0 || message.sending) return;
    drafts.removeAt(index);
    _notify();
    if (!await _save()) {
      drafts.insert(index, message);
      message.problem = 'This phone could not delete the message. Try again.';
      _notify();
      return;
    }
    if (index == 0) {
      _failures = 0;
      _retryAt = null;
      _replay();
    }
  }

  /// Reads the saved messages again after this phone could not.
  Future<void> retryStorage() {
    storageProblem = null;
    _notify();
    return loadDrafts();
  }

  /// Tries the oldest waiting message while chat is open, after a fresh read, and not before its next retry time.
  void _replay() {
    if (_disposed || !open || ended != null || !draftsReady || _delivering || error != null || loading) return;
    final oldest = drafts.firstOrNull;
    if (oldest == null || oldest.held) return;
    final at = _retryAt;
    if (at != null && _clock().isBefore(at)) return;
    unawaited(_deliver());
  }

  Future<void> _deliver() async {
    final message = drafts.firstOrNull;
    if (message == null || _delivering || !message.stored) return;
    _delivering = true;
    message
      ..sending = true
      ..held = false
      ..problem = null;
    _notify();
    ChatMessage stored;
    try {
      try {
        stored = await api.sendChatMessage(communityId, rideId, requestKey: message.key, text: message.text,
          announcement: message.announcement);
      } on ApiException {
        rethrow;
      } catch (_) {
        throw ApiException(ApiFailure.protocol);
      }
    } on ApiException catch (failure) {
      _delivering = false;
      if (_disposed) return;
      message.sending = false;
      final unclear = failure.kind == ApiFailure.network || failure.kind == ApiFailure.unavailable ||
          failure.kind == ApiFailure.protocol || failure.kind == ApiFailure.rateLimited;
      if (unclear) {
        message
          ..unclear = true
          ..problem = 'Not confirmed. ${failure.message}';
        // Tried again after 15, 30, 60, then every 120 seconds while chat is open.
        _failures = math.min(_failures + 1, 4);
        _retryAt = _clock().add(Duration(seconds: math.min(15 * (1 << (_failures - 1)), 120)));
      } else {
        message
          ..held = true
          ..problem = switch (failure.kind) {
            ApiFailure.forbidden => message.announcement
                ? 'Not sent. Only the ride Leader can post announcements, and only while joined to the ride.'
                : 'Not sent. Only riders who joined this ride can send messages.',
            ApiFailure.conflict => 'Not sent. Chat is closed because the ride is no longer active.',
            ApiFailure.invalid => 'Not sent. The server did not accept this text.',
            _ => 'Not sent. ${failure.message}',
          };
      }
      _notify();
      return;
    }
    _delivering = false;
    if (_disposed) return;
    drafts.remove(message);
    _failures = 0;
    _retryAt = null;
    if (open && !messages.any((m) => m.id == stored.id)) {
      messages = List.unmodifiable([...messages, stored]..sort((a, b) => a.sequence.compareTo(b.sequence)));
    }
    _notify();
    // If the row cannot be removed, a later start sends the same key again and the server answers with this message.
    await _save();
    // The next message goes out straight away, so the messages arrive in the order they were written.
    if (open && drafts.isNotEmpty && !drafts.first.held) await _deliver();
  }

  /// Writes the unsent messages, after any earlier write. Returns whether the phone confirmed it.
  Future<bool> _save() async {
    final snapshot = [for (final draft in drafts) draft.draft];
    final write = _saved.then((_) => queue.write(_scope, snapshot));
    _saved = write.catchError((Object _) {});
    try {
      await write;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_hints?.cancel());
    super.dispose();
  }
}
