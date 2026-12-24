import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import 'ride_signals.dart';

/// An SOS saved on this phone before it is sent. Every try reuses its key, so the server records it only once.
class PendingSos {
  const PendingSos({required this.requestKey, required this.createdAt});
  final String requestKey;
  final DateTime createdAt;

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

  String encode() => jsonEncode({'requestKey': requestKey, 'createdAt': canonicalInstant(createdAt)});

  /// Null when [raw] is not a pending SOS written by this app.
  static PendingSos? decode(String raw) {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final key = data['requestKey'] as String;
      final created = DateTime.parse(data['createdAt'] as String);
      if (data.length != 2 || !_uuid.hasMatch(key)) return null;
      return PendingSos(requestKey: key, createdAt: created.toLocal());
    } catch (_) {
      return null;
    }
  }
}

/// Keeps at most one pending SOS for each signed-in rider, community and ride until the server records it. It holds
/// only the request key and when the SOS was made: no location and no text.
abstract class SosStore {
  /// Whether a pending SOS survives the app being closed.
  bool get persistent;
  Future<PendingSos?> read(String scope);
  Future<void> write(String scope, PendingSos sos);
  Future<void> remove(String scope);

  static SosStore? _web;

  /// Encrypted storage on phones: Android Keystore keys, and the iOS Keychain on this device only. A browser cannot
  /// keep it encrypted, so on the web a pending SOS stays in memory only, for as long as the page is open.
  static SosStore platform() => kIsWeb ? (_web ??= MemorySosStore()) : SecureSosStore();
}

class SecureSosStore implements SosStore {
  SecureSosStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));
  final FlutterSecureStorage _storage;

  @override
  bool get persistent => true;

  String _key(String scope) => 'groupify.sos.v1.$scope';

  @override
  Future<PendingSos?> read(String scope) async {
    final raw = await _storage.read(key: _key(scope));
    if (raw == null) return null;
    final sos = PendingSos.decode(raw);
    // A row this version cannot read cannot be retried safely, so it is removed rather than guessed at.
    if (sos == null) await _storage.delete(key: _key(scope));
    return sos;
  }

  @override
  Future<void> write(String scope, PendingSos sos) => _storage.write(key: _key(scope), value: sos.encode());

  @override
  Future<void> remove(String scope) => _storage.delete(key: _key(scope));
}

/// Keeps a pending SOS only while the app runs. Nothing is written to disk.
class MemorySosStore implements SosStore {
  final _rows = <String, PendingSos>{};

  @override
  bool get persistent => false;

  @override
  Future<PendingSos?> read(String scope) async => _rows[scope];

  @override
  Future<void> write(String scope, PendingSos sos) async => _rows[scope] = sos;

  @override
  Future<void> remove(String scope) async => _rows.remove(scope);
}

enum SosPhase {
  /// Reading this phone's pending SOS.
  loading,

  /// This phone cannot keep a pending SOS safely, so it cannot send one.
  unavailable,

  /// No SOS from this phone is waiting to be sent.
  idle,

  /// Saving a new SOS on this phone before sending it.
  saving,

  /// The phone could not save the SOS, so it did not send it.
  notSaved,

  /// Sending the pending SOS.
  sending,

  /// The last try got no clear answer; the same SOS is tried again every [SosController.interval].
  waiting,

  /// The server refused it. Automatic tries stop, and the SOS stays saved until the rider tries again or stops it.
  refused,

  /// The server recorded it.
  recorded,
}

/// SOS on the live ride screen: sending this rider's SOS and the ride's active SOS status.
///
/// A new SOS is saved on the phone before it is sent and removed once the server records it. Tries that get no clear
/// answer repeat with the same key while the ride screen is open and in the foreground, and again when it reopens.
/// The ride's unresolved SOS records are checked on the same interval; those meant for this rider are acknowledged as
/// shown. Status is cleared when the app leaves the foreground or a check fails, so stale status is never shown as
/// current. A server record never means a rider was alerted, and the UI says so.
class SosController extends ChangeNotifier {
  SosController({required this.api, required this.communityId, required this.rideId, required this.store,
    this.interval = const Duration(seconds: 10), this.signals, DateTime Function()? clock}) : clock = clock ?? DateTime.now {
    // An SOS hint checks at once. The loop keeps its interval even while hints arrive: it also retries an unsent SOS.
    _hints = signals?.topics(communityId, rideId).listen((topics) {
      if (_scope != null && (topics.contains(RideTopic.sos) || topics.contains(RideTopic.ride))) unawaited(_cycle());
    });
  }

  final ApiClient api;
  final String communityId;
  final String rideId;
  final SosStore store;
  final Duration interval;
  final RideSignalFeed? signals;
  StreamSubscription<Set<RideTopic>>? _hints;
  final DateTime Function() clock;

  SosPhase phase = SosPhase.loading;

  /// The SOS saved on this phone and not yet recorded by the server.
  PendingSos? pending;

  /// Why the last try failed or was refused.
  String? problem;
  DateTime? lastTry;

  /// The server's record of the SOS this phone sent in this session.
  EmergencyRecord? receipt;

  /// The recorded SOS could not be removed from this phone. The next open sends the same key again, which returns the
  /// same record and removes it.
  bool cleanupFailed = false;

  /// A problem removing a pending SOS at the rider's request.
  String? stopProblem;

  /// The ride's unresolved SOS records, newest first. Empty until a check succeeds.
  List<EmergencyRecord> emergencies = const [];
  DateTime? checkedAt;
  ApiException? statusError;

  /// Acknowledging a shown SOS failed; it is tried again with the next check.
  bool acknowledgeProblem = false;

  /// The SOS the SOS screen is about.
  String? focusId;
  EmergencyReceipts? focusReceipts;
  DateTime? focusReceiptsAt;
  ApiException? focusReceiptsError;

  /// The SOS being resolved, and why the last resolution was not confirmed.
  String? resolving;
  String? resolveProblem;
  final Set<String> _needsCheckBeforeResolve = {};

  /// Set when the ride is no longer open here.
  String? closed;

  final Set<String> _acknowledged = {};
  String? _scope;
  Timer? _loop;
  bool _foreground = true;
  bool _watching = false;
  bool _sending = false;
  bool _disposed = false;
  int _statusGeneration = 0;

  /// Whether a pending SOS is kept if the app closes (false on the web).
  bool get persistent => store.persistent;

  bool get loaded => checkedAt != null;

  /// This rider's unresolved SOS records.
  List<EmergencyRecord> get mine => [for (final e in emergencies) if (e.relation == EmergencyRelation.trigger) e];

  /// Other riders' unresolved SOS records.
  List<EmergencyRecord> get others => [for (final e in emergencies) if (e.relation != EmergencyRelation.trigger) e];

  /// Whether this rider has an active SOS: from the latest check, or this session's record until a check includes it.
  bool get myActive => mine.isNotEmpty || (phase == SosPhase.recorded && receipt != null && !receipt!.resolved && !loaded);

  /// Whether this phone has an SOS that the server has not recorded yet.
  bool get unsent => const {SosPhase.saving, SosPhase.sending, SosPhase.waiting, SosPhase.refused, SosPhase.notSaved}
      .contains(phase);

  /// The SOS the SOS screen shows: from the latest check, else the server's record from this session.
  EmergencyRecord? get focused {
    final id = focusId;
    if (id == null) return null;
    for (final e in emergencies) {
      if (e.id == id) return e;
    }
    return receipt?.id == id ? receipt : null;
  }

  /// Whether the focused SOS is resolved: its record says so, or a check made after it was recorded no longer lists
  /// it (only resolution removes an SOS from the active list).
  bool get focusResolved {
    final id = focusId;
    if (id == null) return false;
    if (focused?.resolved ?? false) return true;
    return loaded && statusError == null && !emergencies.any((e) => e.id == id);
  }

  bool canResolve(String id) => resolving == null && !_needsCheckBeforeResolve.contains(id) && closed == null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Reads this rider's pending SOS for the ride and starts checking status. [identity] is the signed-in account.
  Future<void> start(String identity) async {
    if (_scope != null || _disposed) return;
    _scope = '$identity.$communityId.$rideId';
    PendingSos? stored;
    var readable = true;
    try {
      stored = await store.read(_scope!);
    } catch (_) {
      readable = false;
    }
    if (_disposed || closed != null) return;
    pending = stored;
    phase = !readable ? SosPhase.unavailable : stored == null ? SosPhase.idle : SosPhase.waiting;
    _notify();
    _startLoop();
    unawaited(_cycle());
  }

  void _startLoop() {
    _loop?.cancel();
    _loop = Timer.periodic(interval, (_) => _cycle());
  }

  Future<void> _cycle() async {
    if (!_foreground || _disposed || closed != null) return;
    // A saved SOS is sent first: after a restart, or when the last try got no clear answer.
    if (phase == SosPhase.waiting) await _send(check: false);
    await refreshStatus();
  }

  /// Saves a new SOS on this phone, then sends it. Returns false when it could not be saved, so was not sent.
  Future<bool> activate() async {
    if (_scope == null || closed != null || _disposed || !const {SosPhase.idle, SosPhase.recorded, SosPhase.notSaved}.contains(phase)) {
      return false;
    }
    final sos = PendingSos(requestKey: newRequestKey(), createdAt: clock());
    phase = SosPhase.saving;
    problem = null;
    receipt = null;
    focusId = null;
    _clearFocusReceipts();
    _notify();
    try {
      await store.write(_scope!, sos);
    } catch (_) {
      if (_disposed) return false;
      phase = SosPhase.notSaved;
      problem = 'This phone could not save the SOS safely, so it did not send it.';
      _notify();
      return false;
    }
    if (_disposed) return false;
    pending = sos;
    await _send();
    return true;
  }

  /// Sends the saved SOS again now, with the same key.
  Future<void> tryNow() async {
    if (pending == null || _sending || closed != null || !(phase == SosPhase.waiting || phase == SosPhase.refused)) return;
    await _send();
  }

  /// Removes the saved SOS from this phone so it is not sent. An earlier try may still have reached the server.
  Future<void> stopSending() async {
    if (pending == null || _sending || !(phase == SosPhase.waiting || phase == SosPhase.refused)) return;
    stopProblem = null;
    try {
      await store.remove(_scope!);
    } catch (_) {
      stopProblem = 'This phone could not remove the saved SOS. It is still saved and will be tried again.';
      _notify();
      return;
    }
    pending = null;
    phase = SosPhase.idle;
    problem = null;
    _notify();
  }

  /// Sends the saved SOS. After a record, the status is checked unless the caller checks it next anyway.
  Future<void> _send({bool check = true}) async {
    final sos = pending;
    if (sos == null || _sending || _disposed) return;
    _sending = true;
    phase = SosPhase.sending;
    problem = null;
    stopProblem = null;
    _notify();
    try {
      final record = await api.activateEmergency(communityId, rideId, sos.requestKey);
      if (_disposed) return;
      lastTry = clock();
      receipt = record;
      focusId = record.id;
      pending = null;
      phase = SosPhase.recorded;
      try {
        await store.remove(_scope!);
        cleanupFailed = false;
      } catch (_) {
        cleanupFailed = true;
      }
      // A check that started before the record existed must not be read as "no longer active".
      _statusGeneration++;
      checkedAt = null;
      _notify();
      if (check) unawaited(refreshStatus());
    } on ApiException catch (failure) {
      if (_disposed) return;
      lastTry = clock();
      final unclear = const {ApiFailure.network, ApiFailure.unavailable, ApiFailure.rateLimited, ApiFailure.protocol}
          .contains(failure.kind);
      phase = unclear ? SosPhase.waiting : SosPhase.refused;
      problem = unclear ? _unclear(failure) : _refusal(failure);
      _notify();
    } finally {
      _sending = false;
    }
  }

  static String _unclear(ApiException failure) => switch (failure.kind) {
    ApiFailure.network => 'No connection to the Groupify service.',
    ApiFailure.rateLimited => 'The service asked the app to wait.',
    ApiFailure.protocol => 'The answer from the service was unclear.',
    _ => 'The Groupify service did not answer.',
  };

  static String _refusal(ApiException failure) => switch (failure.kind) {
    ApiFailure.conflict => 'The server did not record it because the ride is no longer active.',
    ApiFailure.forbidden => 'The server did not record it because you are no longer on this ride.',
    ApiFailure.notFound => 'The server did not record it because this ride is no longer available to you.',
    ApiFailure.authentication => 'Your session ended. Sign in again, then try again.',
    ApiFailure.configuration => 'This build is not connected to a Groupify service.',
    _ => 'The server did not accept this SOS request.',
  };

  /// Checks the ride's unresolved SOS records, then acknowledges the ones meant for this rider.
  Future<void> refreshStatus() async {
    if (!_foreground || _disposed || closed != null) return;
    final generation = ++_statusGeneration;
    ApiException? failure;
    var found = const <EmergencyRecord>[];
    try {
      found = await api.activeEmergencies(communityId, rideId);
    } on ApiException catch (caught) {
      failure = caught;
    }
    if (_disposed || generation != _statusGeneration) return;
    statusError = failure;
    if (failure == null) {
      emergencies = List.unmodifiable(found);
      checkedAt = clock();
      _needsCheckBeforeResolve.clear();
    } else {
      // A failed check shows nothing rather than old status as if it were current.
      emergencies = const [];
      checkedAt = null;
      _clearFocusReceipts();
    }
    _notify();
    if (failure != null) return;
    await _acknowledge(generation);
    if (_watching) await _refreshFocusReceipts(generation);
  }

  Future<void> _acknowledge(int generation) async {
    final ids = [for (final e in emergencies) if (e.relation == EmergencyRelation.recipient && !_acknowledged.contains(e.id)) e.id];
    for (var start = 0; start < ids.length; start += 50) {
      if (_disposed || generation != _statusGeneration) return;
      final batch = ids.sublist(start, start + 50 > ids.length ? ids.length : start + 50);
      try {
        await api.acknowledgeEmergencies(communityId, rideId, batch);
        _acknowledged.addAll(batch);
        acknowledgeProblem = false;
      } on ApiException {
        acknowledgeProblem = true;
        _notify();
        return;
      }
    }
  }

  /// Shows [id] on the SOS screen.
  void focus(String id) {
    if (focusId == id) return;
    focusId = id;
    _clearFocusReceipts();
    _notify();
  }

  /// The SOS screen is open: also check how many riders' apps showed the focused SOS.
  void watch() {
    _watching = true;
    if (_foreground && loaded) unawaited(_refreshFocusReceipts(_statusGeneration));
  }

  void unwatch() {
    _watching = false;
    _clearFocusReceipts();
    _notify();
  }

  void _clearFocusReceipts() {
    focusReceipts = null;
    focusReceiptsAt = null;
    focusReceiptsError = null;
  }

  Future<void> _refreshFocusReceipts(int generation) async {
    final id = focusId;
    if (id == null || !mine.any((e) => e.id == id)) return;
    try {
      final counts = await api.emergencyReceipts(communityId, rideId, id);
      if (_disposed || generation != _statusGeneration || focusId != id || !_watching) return;
      focusReceipts = counts;
      focusReceiptsAt = clock();
      focusReceiptsError = null;
    } on ApiException catch (failure) {
      if (_disposed || generation != _statusGeneration || focusId != id || !_watching) return;
      focusReceipts = null;
      focusReceiptsAt = null;
      focusReceiptsError = failure;
    }
    _notify();
  }

  /// Marks an SOS resolved (Leaders and Co-leaders only). An unconfirmed result needs a fresh check before another try.
  Future<void> resolve(String id) async {
    if (!canResolve(id)) return;
    resolving = id;
    resolveProblem = null;
    _notify();
    try {
      await api.resolveEmergency(communityId, rideId, id);
    } on ApiException catch (failure) {
      if (_disposed) return;
      resolving = null;
      _needsCheckBeforeResolve.add(id);
      resolveProblem = failure.kind == ApiFailure.forbidden
          ? 'Only a Leader or Co-leader can resolve an SOS.'
          : 'The server did not confirm it. The SOS is checked again before you can retry. ${failure.message}';
      _notify();
      return;
    }
    if (_disposed) return;
    resolving = null;
    _notify();
    await refreshStatus();
  }

  /// The app left the foreground: stop checking and clear the shown status.
  void pause() {
    _foreground = false;
    _loop?.cancel();
    _loop = null;
    _statusGeneration++;
    emergencies = const [];
    checkedAt = null;
    statusError = null;
    _clearFocusReceipts();
    _notify();
  }

  void resume() {
    if (_foreground || _disposed || closed != null) return;
    _foreground = true;
    if (_scope == null) return;
    _startLoop();
    unawaited(_cycle());
  }

  /// The ride is no longer open here. A saved SOS stays on the phone.
  void stop(String reason) {
    closed = reason;
    _loop?.cancel();
    _loop = null;
    _statusGeneration++;
    emergencies = const [];
    checkedAt = null;
    statusError = null;
    _clearFocusReceipts();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _loop?.cancel();
    unawaited(_hints?.cancel());
    super.dispose();
  }
}
