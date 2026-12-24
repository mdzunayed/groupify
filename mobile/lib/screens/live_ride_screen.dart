import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/ride_names.dart';
import '../live/chat_queue.dart';
import '../live/location_queue.dart';
import '../live/location_sharing.dart';
import '../live/navigation.dart';
import '../live/ptt.dart';
import '../live/ride_chat.dart';
import '../live/rider_positions.dart';
import '../live/route_cache.dart';
import '../live/sos.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/live_map.dart';
import '../widgets/member_avatar.dart';
import '../widgets/motion.dart';
import '../widgets/ride_art.dart';
import '../widgets/road_sign.dart';
import '../widgets/route_line.dart';
import '../widgets/sheets.dart';
import 'ptt_screen.dart';
import 'ride_chat_screen.dart';
import 'sos_screen.dart';

enum _LiveTab { navigation, participants, info }

/// How the rider left the live screen.
enum LiveRideExit { left, ended }

/// 10 · Active Ride: the live map with the route, this phone's shared position and, when the rider chooses, other
/// riders' positions; location sharing; ride chat; SOS; and leaving or ending the ride. Sharing, rider positions, chat
/// and SOS status stop when the screen closes or the app leaves the foreground.
class LiveRideScreen extends StatefulWidget {
  const LiveRideScreen({super.key, required this.community, required this.rideId, this.positionSource, this.sosStore,
    this.locationQueue, this.chatQueue, this.routeCache, this.openSos = false, this.openPtt = false});
  final Community community;
  final String rideId;

  /// Where the ride and its route are kept for offline use (ADR-081): this platform's store, unless a test supplies one.
  final RouteCache? routeCache;

  /// Where this phone's readings come from: the device, unless a test supplies a source.
  final PositionSource? positionSource;

  /// Where a pending SOS is kept until the server records it: this platform's store, unless a test supplies one.
  final SosStore? sosStore;

  /// Where shared locations wait until the server stores them: this platform's store, unless a test supplies one.
  final LocationQueue? locationQueue;

  /// Where unsent chat messages wait until the server confirms them: this platform's store, unless a test supplies one.
  final ChatQueue? chatQueue;

  /// Ask to send an SOS as soon as the ride has loaded (the Home screen's SOS button).
  final bool openSos;

  /// Open push-to-talk as soon as the ride has loaded (the Home screen's PTT button).
  final bool openPtt;

  @override
  State<LiveRideScreen> createState() => _LiveRideScreenState();
}

class _LiveRideScreenState extends State<LiveRideScreen> {
  late ApiClient _api;
  late LocationSharing _sharing;
  late RiderPositions _riders;
  late RideNames _names;
  late RideChat _chat;
  late SosController _sos;
  String? _signedIn;
  bool _sosAsked = false;
  bool _pttAsked = false;
  AppLifecycleListener? _lifecycle;
  final _map = MapController();
  Timer? _poll;
  Timer? _tick;
  bool _initialized = false;
  bool _mapReady = false;

  Ride? _ride;
  CommunityRole? _role;
  RoutePlan? _route;
  bool _routeUnavailable = false;
  ApiException? _error;

  /// Why the ride is no longer open to this rider (it ended, or they are no longer on it).
  String? _closed;
  String? _notice;

  /// Whether the ride and route on screen are the copy kept on this phone (ADR-081).
  bool _offlineCopy = false;
  _LiveTab _tab = _LiveTab.navigation;
  bool _expanded = true;
  bool _follow = true;
  Fix? _followed;
  bool _busy = false;

  String get _c => widget.community.id;
  String get _r => widget.rideId;
  CommunityRole get _myRole => _role ?? widget.community.role;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _api = AuthScope.read(context).api;
    _signedIn = AuthScope.read(context).account?.accountId;
    // Ride change hints make chat, positions and SOS refresh at once (ADR-082); without them they poll as before.
    final signals = AuthScope.read(context).signals;
    // Locations waiting to be sent are kept per signed-in rider and ride.
    _sharing = LocationSharing(api: _api, communityId: _c, rideId: _r, source: widget.positionSource ?? const DevicePositionSource(),
      identity: _signedIn, queue: widget.locationQueue)
      ..addListener(_onSharing);
    _riders = RiderPositions(api: _api, communityId: _c, rideId: _r, signals: signals)..addListener(_changed);
    _names = RideNames.of(_r)..addListener(_changed);
    // Unsent chat messages are kept per signed-in rider and ride; reading them early lets the chat entries count them.
    _chat = RideChat(api: _api, communityId: _c, rideId: _r, identity: _signedIn, queue: widget.chatQueue, signals: signals)
      ..addListener(_changed);
    unawaited(_chat.loadDrafts());
    _sos = SosController(api: _api, communityId: _c, rideId: _r, store: widget.sosStore ?? SosStore.platform(), signals: signals)
      ..addListener(_changed);
    // The pending SOS is kept per signed-in rider, so it can be read before the network answers.
    if (_signedIn != null) unawaited(_sos.start(_signedIn!));
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    _keepAwake(true);
    // Refreshes "12 s ago" style times.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) { if (mounted) setState(() {}); });
    _startPolling();
    _load();
  }

  void _changed() { if (mounted) setState(() {}); }

  void _onSharing() {
    if (!mounted) return;
    setState(() {});
    if (!_sharing.active) {
      _followed = null;
      return;
    }
    final fix = _sharing.lastFix;
    if (!_mapReady || fix == null || identical(fix, _followed)) return;
    final first = _followed == null;
    _followed = fix;
    if (first) {
      // The first reading of a session: show the rider together with the route and anyone else shown.
      _fitContent();
    } else if (_follow && !_inClearArea(LatLng(fix.latitude, fix.longitude))) {
      _map.move(LatLng(fix.latitude, fix.longitude), _map.camera.zoom);
    }
  }

  /// Whether [point] is on screen and not under the top bar, the sharing card, the controls or the sheet.
  bool _inClearArea(LatLng point) {
    final camera = _map.camera;
    final offset = camera.latLngToScreenOffset(point);
    final clear = _fitPadding(context);
    return offset.dx >= clear.left && offset.dx <= camera.size.width - clear.right &&
        offset.dy >= clear.top && offset.dy <= camera.size.height - clear.bottom;
  }

  void _keepAwake(bool on) {
    // Keeping the screen on is a convenience; a platform without it still works.
    try {
      unawaited((on ? WakelockPlus.enable() : WakelockPlus.disable()).catchError((Object _) {}));
    } catch (_) {}
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => _refreshRide());
  }

  Future<void> _load() async {
    setState(() => _error = null);
    final cache = widget.routeCache ?? RouteCache.platform();
    Map<String, dynamic> rideJson;
    try {
      if (_api.appAccountId == null) await _api.bootstrap();
      // Without a signed-in account record, the ride account scopes the pending SOS instead.
      if (_signedIn == null) await _sos.start(_api.appAccountId!);
      rideJson = await _api.rideJson(_c, _r);
      final result = ApiClient.parseRide(rideJson);
      if (!mounted) return;
      setState(() { _ride = result.ride; _role = result.role; if (_offlineCopy) { _offlineCopy = false; _notice = null; } });
    } on ApiException catch (error) {
      // No answer at all: the map shows the ride and route this phone kept (ADR-081), and polling tries the server again.
      final copy = error.kind == ApiFailure.network && _signedIn != null ? await cache.read(_signedIn!, _c, _r) : null;
      if (!mounted) return;
      if (copy == null) {
        setState(() => _error = error);
        return;
      }
      setState(() {
        _offlineCopy = true;
        _ride = copy.ride;
        _role = copy.role;
        _route = copy.route;
        _routeUnavailable = false;
        _notice = 'Offline: this is the ride and route saved on this phone at ${clockTime(copy.savedAt)}. '
          'Groupify keeps trying to reach the server.';
      });
      _fitContent();
      return;
    }
    unawaited(_names.refresh(_api, _c, _r));
    _checkOpen();
    if (widget.openSos && !_sosAsked && _closed == null) {
      _sosAsked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _onSos(); });
    } else if (widget.openPtt && !_pttAsked && _closed == null) {
      _pttAsked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _onPtt(); });
    }
    try {
      final routeJson = await _api.routeJson(_c, _r);
      if (!mounted) return;
      setState(() { _route = RoutePlan.fromJson(routeJson); _routeUnavailable = false; });
      _fitContent();
      if (_signedIn != null) unawaited(cache.keep(_signedIn!, _c, _r, ride: rideJson, route: routeJson));
    } on ApiException {
      if (mounted) setState(() => _routeUnavailable = true);
    }
  }

  Future<void> _refreshRide() async {
    if (_closed != null) return;
    // Back online after showing the copy on this phone: load everything again.
    if (_offlineCopy) return _load();
    try {
      final result = await _api.ride(_c, _r);
      if (!mounted) return;
      setState(() { _ride = result.ride; _role = result.role; });
      _checkOpen();
      if (_closed == null) unawaited(_names.refresh(_api, _c, _r));
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.kind == ApiFailure.notFound || error.kind == ApiFailure.forbidden) _close('This ride is no longer available to you.');
      // Other failures keep the last known state; the next poll tries again.
    }
  }

  void _checkOpen() {
    final ride = _ride;
    if (ride == null) return;
    if (ride.state == RideState.completed) {
      _close('This ride has ended.');
    } else if (!ride.joined) {
      _close('You are no longer on this ride.');
    }
  }

  void _close(String reason) {
    if (_closed != null) return;
    _poll?.cancel();
    unawaited(_sharing.stop());
    _riders.hide();
    _chat.shutDown(reason);
    _sos.stop(reason);
    setState(() => _closed = reason);
  }

  void _onHide() {
    final wasSharing = _sharing.active;
    final wasShowing = _riders.visible;
    // On Android the location carries on in a foreground service with a notification (ADR-080); elsewhere it stops.
    final keepSharing = wasSharing && _sharing.source.background;
    if (keepSharing) {
      _sharing.enterBackground();
    } else {
      unawaited(_sharing.stop());
    }
    _riders.hide();
    _chat.close();
    _sos.pause();
    _poll?.cancel();
    _keepAwake(false);
    if (!mounted || (!wasSharing && !wasShowing)) return;
    if (keepSharing) {
      setState(() => _notice = 'Your location kept being shared while Groupify was in the background.'
        '${wasShowing ? ' Rider positions were cleared.' : ''}');
      return;
    }
    final what = [
      if (wasSharing) 'Location sharing stopped',
      if (wasShowing) '${wasSharing ? 'rider' : 'Rider'} positions were cleared',
    ].join(' and ');
    setState(() => _notice = '$what when Groupify left the screen.');
  }

  void _onShow() {
    if (_closed != null) return;
    _sharing.enterForeground();
    _keepAwake(true);
    _startPolling();
    _sos.resume();
    unawaited(_refreshRide());
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _poll?.cancel();
    _tick?.cancel();
    _sharing.removeListener(_onSharing);
    // Disposing stops collection and attempts to revoke consent after the screen is gone.
    _sharing.dispose();
    _riders.dispose();
    _names.removeListener(_changed);
    _chat.dispose();
    _sos.dispose();
    _keepAwake(false);
    _map.dispose();
    super.dispose();
  }

  // ---------- Map ----------

  /// Keeps fitted content, and the labels under markers, clear of the top bar and sharing card, the map controls and the
  /// PTT row.
  EdgeInsets _fitPadding(BuildContext context) =>
      EdgeInsets.fromLTRB(40, MediaQuery.paddingOf(context).top + 230, 84, 180);

  List<RiderLocation> get _others => _riders.visible ? _riders.others(_api.appAccountId) : const [];

  Fix? get _me => _sharing.active ? _sharing.lastFix : null;

  ({RoutePlan route, Fix fix, RidePoint? last, RoadPosition? at})? _along;

  /// Where this rider is on the planned road, worked out again only when the route, their position or their trail
  /// (which gives their direction) changes.
  RoadPosition? get _onRoad {
    final route = _route, me = _me;
    if (route == null || route.road == null || me == null) return null;
    final trail = _sharing.trails.isEmpty ? const <RidePoint>[] : _sharing.trails.last;
    final last = trail.isEmpty ? null : trail.last;
    final cached = _along;
    if (cached != null && identical(cached.route, route) && identical(cached.fix, me) && identical(cached.last, last)) {
      return cached.at;
    }
    final here = RidePoint(me.latitude, me.longitude);
    final at = alongRoad(here, route, heading: headingOf(here, trail));
    _along = (route: route, fix: me, last: last, at: at);
    return at;
  }

  /// Other riders' active SOS records that have a last-known point.
  List<EmergencyRecord> get _sosOnMap => _closed != null ? const []
      : [for (final e in _sos.others) if (e.location != null) e];

  void _fitContent() {
    if (!_mapReady) return;
    final fit = LiveMap.fitFor(LiveMap.content(_route, _me, _others, _sosOnMap), _fitPadding(context));
    if (fit != null) _map.fitCamera(fit);
  }

  void _recenter() {
    if (!_mapReady) return;
    final me = _me;
    if (me != null) {
      setState(() => _follow = true);
      _followed = me;
      _map.move(LatLng(me.latitude, me.longitude), math.max(_map.camera.zoom, 14));
    } else {
      _fitContent();
    }
  }

  void _zoom(double delta) {
    if (!_mapReady) return;
    _map.move(_map.camera.center, (_map.camera.zoom + delta).clamp(3.0, 18.0));
  }

  void _showRider(RiderLocation rider) {
    if (_mapReady) {
      setState(() => _follow = false);
      _map.move(latLng(rider.point), math.max(_map.camera.zoom, 15));
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${_names.name(rider.accountId)} · ${_riders.isLive(rider) ? 'live, ' : 'last seen '}'
          '${agoShort(rider.capturedAt)} · ${accuracy(rider.accuracyM)}')));
  }

  // ---------- Actions ----------

  Future<void> _toggleRiders() async {
    if (_closed != null) return;
    if (_riders.visible) {
      _riders.hide();
    } else {
      await _riders.show();
      if (mounted && _riders.error == null) _fitContent();
    }
  }

  void _soon(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Push-to-talk is floor control only until a voice service is chosen (OD-06); builds without the preview say so.
  Future<void> _onPtt() async {
    if (!pttFloorControl || _closed != null) {
      await _explainPttOff();
      return;
    }
    final ride = _ride;
    if (ride == null) {
      _soon('Push-to-talk is getting ready. Try again in a moment.');
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => LightOnly(child: PttScreen(
      communityId: _c, rideId: _r, rideTitle: ride.title, role: _myRole))));
  }

  /// Design page 48: why push-to-talk is off, and ride chat as the way to reach the ride where it is open to this rider.
  /// Never suggests that sound is sent.
  Future<void> _explainPttOff() async {
    final chatOpen = _closed == null;
    final reason = _closed != null ? 'This ride is no longer open here, so push-to-talk is closed.'
        : 'Push-to-talk needs a voice service, which has not been chosen yet. It is not available in this build.';
    final open = await showInfoSheet(context, title: 'PTT is off for now', icon: Icons.mic_off_outlined, iconStyle: InfoIconStyle.off,
      message: reason, children: [if (chatOpen) Text('Ride chat reaches everyone who joined.', style: context.type.muted)],
      actionLabel: chatOpen ? 'Open ride chat' : 'Got it', actionIcon: chatOpen ? Icons.chat_bubble_outline : null,
      closeLabel: chatOpen ? 'Close' : null);
    if (open && chatOpen && mounted) await _openChat();
  }

  Future<void> _openChat() async {
    if (_closed != null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RideChatScreen(chat: _chat,
      rideTitle: _ride?.title ?? 'Live ride', canAnnounce: _myRole == CommunityRole.leader)));
  }

  /// Says, before leaving or ending, that unsent chat messages will be deleted.
  String _chatNote() {
    final n = _chat.drafts.length;
    return n == 0 ? '' : ' Your $n unsent chat ${n == 1 ? 'message is' : 'messages are'} deleted.';
  }

  /// "Ride chat", or "Ride chat · 2 unsent" while messages wait on this phone.
  String _chatLabel(String label) => _chat.drafts.isEmpty ? label : '$label · ${_chat.drafts.length} unsent';

  // ---------- SOS ----------

  String _sosLeaveNote() => _sos.unsent ? ' Your SOS has not reached the server and is not sent after you leave.'
      : _sos.myActive ? ' Your SOS stays active until a Leader or Co-leader resolves it.' : '';

  String _sosEndNote() {
    final count = _sos.emergencies.length;
    return count == 0 ? '' : ' $count active SOS ${count == 1 ? 'stays' : 'stay'} unresolved in the ride history.';
  }

  Future<void> _onSos() async {
    if (_closed != null) {
      _soon('This ride is no longer open here, so an SOS cannot be sent from it. In an emergency, call your local emergency number.');
      return;
    }
    final sos = _sos;
    if (sos.phase == SosPhase.loading) {
      _soon('SOS is getting ready. Try again in a moment. In an emergency, call your local emergency number.');
      return;
    }
    if (sos.phase == SosPhase.unavailable) {
      await showInfoSheet(context, title: 'SOS unavailable on this phone', icon: Icons.lock_outline,
        message: 'This phone could not open its secure storage, so it cannot keep an SOS safe until it is sent. '
            'If you need help now, call your local emergency number.',
        notice: const _NotEmergencyBox(), actionLabel: 'OK', closeLabel: null);
      return;
    }
    if (sos.unsent || sos.myActive) {
      final mine = sos.mine;
      if (!sos.unsent && mine.isNotEmpty && !mine.any((e) => e.id == sos.focusId)) sos.focus(mine.first.id);
      await _openSosScreen();
      return;
    }
    final confirmed = await _confirmSos();
    if (confirmed != true || !mounted || _closed != null) return;
    unawaited(sos.activate());
    await _openSosScreen();
  }

  Future<void> _openSosScreen() => Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true,
    builder: (_) => LightOnly(child: SosScreen(sos: _sos, sharing: _sharing))));

  /// The deliberate step before an SOS: what it does and does not do.
  Future<bool?> _confirmSos() {
    final received = _sharing.lastReceivedAt;
    final location = switch (_sharing.phase) {
      SharingPhase.sharing || SharingPhase.paused when received != null =>
        (Icons.my_location, 'Your last shared point (sent ${agoShort(received)}) is attached.'),
      SharingPhase.waitingForFix || SharingPhase.paused => (Icons.location_searching,
        'Your location has not reached the server yet, so the SOS may say "Location unavailable".'),
      _ => (Icons.location_off_outlined, 'You are not sharing your location, so the SOS will say "Location unavailable". '
        'You can start sharing from the SOS screen.'),
    };
    final ride = _ride?.title;
    return showModalBottomSheet<bool>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true, showDragHandle: true,
      builder: (context) => SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.lg),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(width: 52, height: 52, decoration: const BoxDecoration(color: AppColors.sos, shape: BoxShape.circle),
              child: const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 28, semanticLabel: 'Warning')),
            const SizedBox(width: Space.md),
            Expanded(child: Semantics(header: true, child: Text('Send SOS to your ride?', style: AppText.name.copyWith(fontSize: 30)))),
          ]),
          const SizedBox(height: Space.lg),
          _Bullet(icon: Icons.groups_outlined, text: 'Riders on ${ride ?? 'this ride'} see it when Groupify is open on their phone. '
            'It stays active until a Leader or Co-leader resolves it.'),
          _Bullet(icon: location.$1, text: location.$2),
          if (!_sos.persistent) const _Bullet(icon: Icons.public, text: 'In the web app, keep this page open until the SOS is sent.'),
          const _NotEmergencyBox(),
          const SizedBox(height: Space.lg),
          FilledButton(onPressed: () => Navigator.pop(context, true), style: GButtons.sos(), child: const Text('Send SOS')),
          const SizedBox(height: Space.sm),
          TextButton(onPressed: () => Navigator.pop(context, false), style: TextButton.styleFrom(foregroundColor: context.colors.text),
            child: const Text('Cancel')),
        ]))));
  }

  void _showSosOnMap(EmergencyRecord sos) {
    final location = sos.location;
    if (location == null || !_mapReady) return;
    setState(() => _follow = false);
    _map.move(latLng(location.point), math.max(_map.camera.zoom, 15));
  }

  Future<void> _resolveSos(EmergencyRecord sos) async {
    final mine = sos.relation == EmergencyRelation.trigger;
    final confirmed = await showConfirmSheet(context, title: mine ? 'Resolve your SOS?' : 'Resolve this SOS?',
      message: '${mine ? 'Resolve it once you are safe.' : 'Resolve it once the rider is safe or getting help.'} '
          'It closes the SOS for every rider on this ride. The record stays in the ride history.',
      extra: const _NotEmergencyBox(), confirmLabel: 'Resolve', cancelLabel: 'Keep active');
    if (confirmed) await _sos.resolve(sos.id);
  }

  /// Design page 53: every active SOS on the ride, with what is known about each. The app keeps no resolved history, so
  /// only active ones are listed.
  void _showSosList() {
    showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true,
      sheetAnimationStyle: Motion.sheetFor(context), builder: (sheet) => ListenableBuilder(
      listenable: _sos,
      builder: (sheet, _) {
        final sos = _sos;
        final manager = _myRole.canManage;
        final mine = [
          if (sos.unsent) null,
          ...sos.mine,
          if (!sos.unsent && sos.mine.isEmpty && sos.myActive) sos.receipt,
        ];
        return ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.85), child: SheetBody(children: [
          const SizedBox(height: Space.sm),
          const SheetTitle('SOS on this ride'),
          const SizedBox(height: Space.xs),
          Text(sos.statusError != null ? 'Status could not be checked. ${sos.statusError!.message}'
              : sos.checkedAt == null ? 'Checking…' : 'Checked ${agoShort(sos.checkedAt!)} · every ${sos.interval.inSeconds} s while this screen is open',
            style: context.type.muted),
          const SizedBox(height: Space.md),
          for (final record in mine) _SosItem(
            title: 'Your SOS',
            active: record != null,
            lines: [
              if (record == null) switch (sos.phase) {
                SosPhase.saving || SosPhase.sending => 'Sending…',
                SosPhase.waiting => 'Not sent yet · trying again every ${sos.interval.inSeconds} s',
                SosPhase.refused => 'Not accepted by the server',
                _ => 'Not sent',
              } else 'Active since ${clockTime(record.triggeredAt)} (${agoShort(record.triggeredAt)})',
            ],
            actions: [
              TextButton(onPressed: () { Navigator.pop(sheet); _openSosScreen(); }, style: GButtons.outlinedText(context),
                child: const Text('Open')),
              if (record != null && manager && sos.mine.any((e) => e.id == record.id)) _resolveButton(record),
            ]),
          for (final record in sos.others) _SosItem(
            title: _names.name(record.triggeredBy),
            active: true,
            lines: [
              '${agoShort(record.triggeredAt)}, ${record.location == null ? 'location unavailable' : 'with a location'} · '
                  'sent at ${clockTime(record.triggeredAt)}',
              if (record.location != null) 'Last known point ${accuracy(record.location!.accuracyM)}, from '
                  '${agoShort(record.location!.capturedAt)}. Not live.',
              if (record.relation == EmergencyRelation.other) 'Sent before you joined the ride.',
            ],
            actions: [
              if (record.location != null) TextButton(onPressed: () { Navigator.pop(sheet); _showSosOnMap(record); },
                style: GButtons.outlinedText(context), child: const Text('Show on map')),
              if (manager) _resolveButton(record),
            ]),
          if (mine.isEmpty && sos.others.isEmpty && sos.statusError == null && sos.checkedAt != null)
            Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Text('No SOS is active on this ride.', style: AppText.body)),
          if (sos.resolveProblem != null) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Text(sos.resolveProblem!,
            style: context.type.muted.copyWith(color: context.colors.dangerText))),
          if (sos.acknowledgeProblem) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Text(
            'This phone could not confirm to the server that it showed an SOS. It tries again with the next check.',
            style: context.type.muted)),
          if (sos.statusError != null) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: OutlinedButton.icon(
            onPressed: sos.refreshStatus, style: GButtons.outlinedText(context, minimumSize: const Size.fromHeight(48)),
            icon: const Icon(Icons.refresh), label: const Text('Check again'))),
          Text(_notEmergency, style: AppText.label.copyWith(fontSize: 13, color: context.colors.text)),
          const SizedBox(height: Space.xs),
          Text('Seeing an SOS here does not mean anyone is helping yet. Check on the rider directly.',
            style: context.type.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4)),
        ]));
      }));
  }

  Widget _resolveButton(EmergencyRecord record) => _sos.resolving == record.id
      ? const Padding(padding: EdgeInsets.all(Space.md), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
      : TextButton(onPressed: _sos.canResolve(record.id) ? () => _resolveSos(record) : null,
          style: GButtons.danger(context, minimumSize: const Size(64, 48)), child: const Text('Resolve'));

  static const _notEmergency = 'Not a call to emergency services. Call your local emergency number if someone needs urgent help.';

  /// The red banner at the top of the sheet while any SOS is active or this rider's SOS is on its way.
  Widget? _sosBanner() {
    if (_closed != null) return null;
    final sos = _sos;
    final others = sos.others;
    final more = others.isEmpty ? null : '${others.length} SOS from other ${others.length == 1 ? 'rider' : 'riders'} · tap to see all';
    if (sos.unsent) {
      return _SosBanner(note: _notEmergency,
        title: switch (sos.phase) {
          SosPhase.saving || SosPhase.sending => 'Sending your SOS…',
          SosPhase.waiting => 'Your SOS is not sent yet',
          SosPhase.refused => 'Your SOS was not accepted',
          _ => 'Your SOS was not sent',
        },
        subtitle: more ?? (sos.phase == SosPhase.waiting ? 'Trying again every ${sos.interval.inSeconds} s · tap for details' : 'Tap for details'),
        onTap: others.isEmpty ? _openSosScreen : _showSosList);
    }
    if (sos.myActive) {
      return _SosBanner(note: _notEmergency, title: 'Your SOS is active', subtitle: more ?? 'Until a Leader or Co-leader resolves it · tap for status',
        onTap: others.isEmpty ? _openSosScreen : _showSosList);
    }
    if (others.isNotEmpty) {
      final latest = others.first;
      final single = others.length == 1;
      return _SosBanner(
        title: single ? '${_names.name(latest.triggeredBy)} needs help' : '${others.length} riders sent an SOS',
        subtitle: '${single ? 'Sent' : 'Latest'} ${agoShort(latest.triggeredAt)} · '
            '${latest.location == null ? 'location unavailable' : 'last known point ${accuracy(latest.location!.accuracyM)}'}',
        onTap: _showSosList,
        note: _notEmergency,
        // One SOS can be handled from the banner; several open the list.
        actions: single ? [
          if (latest.location != null) FilledButton(onPressed: () => _showSosOnMap(latest), style: _SosBanner.light,
            child: const Text('Show on map')),
          if (_myRole.canManage) OutlinedButton(
            onPressed: _sos.canResolve(latest.id) && _sos.resolving != latest.id ? () => _resolveSos(latest) : null,
            style: _SosBanner.outline, child: Text(_sos.resolving == latest.id ? 'Resolving…' : 'Resolve')),
        ] : const []);
    }
    if (sos.statusError != null) {
      return _SosBanner(note: _notEmergency, warning: true, title: 'SOS status not checked', subtitle: '${sos.statusError!.message} Tap to try again.',
        onTap: sos.refreshStatus);
    }
    return null;
  }

  Future<void> _command(String action) async {
    final leaving = action == 'leave';
    // Design pages 43 and 44.
    final confirmed = await showConfirmSheet(context, title: leaving ? 'Leave this ride?' : 'End this ride for everyone?',
      message: leaving
          ? 'Your location sharing stops and you leave the ride. You can join again while it is live.${_sosLeaveNote()}${_chatNote()}'
          : 'Ending the ride stops it for every rider, closes ride chat and adds it to ride history.${_sosEndNote()}${_chatNote()}',
      confirmLabel: leaving ? 'Leave ride' : 'End ride', cancelLabel: leaving ? 'Stay' : 'Keep riding');
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    // A ride command stops sharing first, so no point is sent after it.
    await _sharing.stop();
    _riders.hide();
    try {
      await _api.rideCommand(_c, _r, action);
      // Unsent chat messages can no longer be sent to this ride, so they are deleted from the phone.
      _chat.shutDown(leaving ? 'You left this ride.' : 'This ride has ended.');
      if (mounted) navigator.pop(leaving ? LiveRideExit.left : LiveRideExit.ended);
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('${error.message} The ride was refreshed to show its current state.')));
      if (mounted) setState(() => _busy = false);
      await _refreshRide();
    }
  }

  // ---------- Build ----------

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final others = _others;
    final me = _me;
    final route = _route;
    final sharingCount = _riders.visible && _riders.refreshedAt != null ? _riders.locations.length : null;
    final riders = _ride?.participantCount;
    final summary = [
      'Live ride map.',
      if (route == null || route.isEmpty) 'No route shown.' else
        '${route.breakpoints.length} breakpoints${route.destination == null ? '' : ' and a destination'}'
            '${route.road == null ? '' : ', joined by the road'}.',
      if (me != null) 'Your position is shown.',
      if (_riders.visible) '${others.length} other riders shown; the Participants tab lists them.',
      if (_sosOnMap.isNotEmpty) '${_sosOnMap.length} SOS ${_sosOnMap.length == 1 ? 'location' : 'locations'} shown; the SOS banner lists them.',
    ].join(' ');

    // After Groupify left the screen, the sharing card itself says what was cleared (design page 29).
    final noticeInCard = _notice != null && _closed == null && _ride != null && _sharing.phase == SharingPhase.off;
    final sosActive = _sos.unsent || _sos.myActive;
    return AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Scaffold(
      backgroundColor: LiveMapColors.background,
      body: Column(children: [
        Expanded(child: LayoutBuilder(builder: (context, area) {
          final tight = !_roomForControls(media, area.maxHeight);
          final ridersSize = tight ? 52.0 : 60.0;
          final follow = _MapButton(icon: _follow && me != null ? Icons.navigation : Icons.navigation_outlined,
            label: me != null ? 'Follow my position' : 'Show the whole route', onPressed: _recenter);
          final ridersLift = tight ? 0.0 : Space.md;
          return Stack(clipBehavior: Clip.none, children: [
            Positioned(left: 0, right: 0, top: 0, bottom: -28, child: LiveMap(
              controller: _map, route: route, me: me, trails: _sharing.trails, riders: others, isLive: _riders.isLive,
              vehicle: _ride?.vehicleType, onRiderTap: _showRider, padding: _fitPadding(context), summary: summary,
              sos: _sosOnMap, onSosTap: (_) => _showSosList(), describe: _describe,
              sosName: (record) => _names.name(record.triggeredBy),
              // The (i) is centred just above the riders button (the map runs 28 px under the sheet), and the credits open
              // above it, clear of the talk button.
              creditsPadding: EdgeInsets.only(left: Space.lg + ridersSize / 2 - 22,
                bottom: 28 + Space.lg + 4 + ridersLift + ridersSize + Space.xs),
              onGesture: () { if (_follow) setState(() => _follow = false); },
              onReady: () {
                _mapReady = true;
                _fitContent();
              },
            )),
            Positioned(top: 0, left: 0, right: 0, child: DecoratedBox(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [AppColors.night, AppColors.nightGlass, Colors.transparent], stops: [0, 0.5, 1])),
              child: SafeArea(bottom: false, child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.md),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _TopBar(
                    title: _ride?.title ?? 'Live ride',
                    // "Live · 18 riders" as in the design: the riders on the ride, whether or not they share their location.
                    subtitle: '${_closed == null ? 'Live' : 'Ended'}${riders == null ? '' : ' · $riders ${riders == 1 ? 'rider' : 'riders'}'}'
                        '${sharingCount == null ? '' : ' · $sharingCount sharing location'}',
                    live: _closed == null,
                    onBack: () => Navigator.of(context).pop(),
                    // With no room for the SOS button over the map, SOS moves up here: same guards, same confirmation (4.8).
                    sos: tight ? _SosPill(active: sosActive, onPressed: _onSos) : null,
                    menu: _menu(),
                  ),
                  const SizedBox(height: Space.md),
                  Align(alignment: Alignment.topLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (_notice != null && !noticeInCard) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: _Notice(
                        text: _notice!, onClose: () => setState(() => _notice = null))),
                      if (_closed != null) _ClosedCard(reason: _closed!, deletedMessages: _chat.deletedOnEnd,
                        onBack: () => Navigator.of(context).pop())
                      else if (_ride != null) _SharingCard(sharing: _sharing, nextLine: _nextLine(short: true),
                        notice: noticeInCard ? _notice : null, compact: tight,
                        basis: _me == null || (_route?.isEmpty ?? true) ? null
                            : _onRoad != null ? 'Along the road' : 'Straight line'),
                    ]))),
                ]),
              )))),
            // Above the SOS button; the zoom buttons give way on short screens (pinch zoom still works), and with no room
            // at all the follow button joins the bottom row.
            if (!tight) Positioned(right: Space.lg, bottom: 116, child: Column(children: [
              follow,
              if (_roomForZoom(media, area.maxHeight)) ...[
                const SizedBox(height: Space.md),
                _ZoomButtons(onZoom: _zoom),
              ],
            ])),
            Positioned(left: Space.lg, right: Space.lg, bottom: Space.lg + 4, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Padding(padding: EdgeInsets.only(bottom: ridersLift), child: _MapButton(
                icon: Icons.group_outlined, size: ridersSize, selected: _riders.visible,
                label: _riders.visible ? 'Hide rider positions' : 'Show rider positions',
                badge: _riders.visible && _riders.refreshedAt != null ? '${others.length}' : null,
                onPressed: _closed == null ? _toggleRiders : null)),
              const Spacer(),
              _PttButton(available: pttFloorControl && _closed == null, compact: tight, onPressed: _onPtt),
              const Spacer(),
              if (tight) follow
              else Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: _SosButton(active: sosActive, onPressed: _onSos)),
            ])),
          ]);
        })),
        _sheet(context, media),
      ]),
    ));
  }

  /// What a rider's marker says: their initials when they have a name, and whether their point is live.
  ({String? initials, String label}) _describe(RiderLocation rider) => (
    initials: memberInitials(_names.member(rider.accountId)?.displayName),
    label: _riders.isLive(rider) ? 'Live' : 'Last seen ${agoShort(rider.capturedAt)}',
  );

  /// The top bar and the sharing card, estimated before layout; the card grows with the text size.
  double _topUsed(MediaQueryData media) =>
      media.padding.top + Space.sm + 52 + Space.md + 76 * (media.textScaler.scale(16) / 16).clamp(1.0, 2.0) + Space.sm;

  /// Whether the map area has room for the talk and SOS buttons below the top bar and sharing card. Without it (a short
  /// screen, large text or the expanded panel), SOS moves to the top bar and the talk button gets smaller.
  bool _roomForControls(MediaQueryData media, double mapHeight) => mapHeight - (Space.lg + 4 + 112) >= _topUsed(media);

  /// Whether the map area is tall enough for the zoom buttons below the sharing card.
  bool _roomForZoom(MediaQueryData media, double mapHeight) => mapHeight - 116 - 169 >= _topUsed(media);

  /// The sheet's largest share of the screen; a little less on short phones, so the map keeps some room.
  double _sheetShare(MediaQueryData media) => _expanded ? (media.size.height < 700 ? 0.4 : 0.45) : 0.3;

  Widget _menu() => PopupMenuButton<String>(
    tooltip: 'More',
    style: IconButton.styleFrom(backgroundColor: AppColors.nightRaised, fixedSize: const Size(44, 44),
      side: const BorderSide(color: AppColors.nightBorder)),
    icon: const Icon(Icons.more_vert, color: Colors.white),
    onSelected: (value) => switch (value) {
      'chat' => _openChat(),
      'leave' => _command('leave'),
      'end' => _command('end'),
      _ => _load(),
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
      if (_closed == null) ...[
        PopupMenuItem(value: 'chat', child: Text(_chatLabel('Ride chat'))),
        const PopupMenuItem(value: 'leave', child: Text('Leave ride')),
        if (_myRole.canManage) const PopupMenuItem(value: 'end', child: Text('End ride')),
      ],
    ],
  );

  String _nextLine({bool short = false}) {
    final route = _route;
    final me = _me;
    if (route == null) return _routeUnavailable ? 'The route could not be loaded.' : 'Loading the route…';
    if (route.isEmpty) return short ? 'Sharing your location' : 'No route was set for this ride.';
    if (me == null) return short ? 'Sharing your location' : 'Share your location to see how far the next stop is.';
    if (_onRoad case final road?) {
      return short ? '${km(road.nextKm)} to ${stopName(route, road.next)}'
          : 'Next stop: ${stopName(route, road.next)}, ${km(road.nextKm)} away along the road';
    }
    final next = nextStop(RidePoint(me.latitude, me.longitude), route.stops)!;
    return short ? '${km(next.km)} to ${stopName(route, next.index)}'
        : 'Next stop: ${stopName(route, next.index)}, ${km(next.km)} away in a straight line';
  }

  Widget _sheet(BuildContext context, MediaQueryData media) {
    final ride = _ride;
    final banner = _sosBanner();
    return Container(
      constraints: BoxConstraints(maxHeight: media.size.height * _sheetShare(media)),
      decoration: BoxDecoration(color: context.colors.surface, borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: AppColors.shadow, blurRadius: 24, offset: Offset(0, -4))]),
      child: SafeArea(top: false, child: Column(mainAxisSize: MainAxisSize.min, children: [
        // The banner stays in view, and scrolls inside itself when large text makes it taller than its share of the sheet.
        if (banner != null) Padding(padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, 0),
          child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 592,
            maxHeight: media.size.height * _sheetShare(media) * 0.6), child: SingleChildScrollView(child: banner)))),
        Flexible(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Space.xl, banner == null ? Space.lg + 4 : Space.md, Space.xl, Space.lg),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (ride == null && _error == null) const InlineState(kind: StateKind.loading, title: 'Loading the ride…'),
            if (ride == null && _error != null) InlineState(kind: StateKind.error, title: 'Ride could not be loaded',
              message: _error!.message, actionLabel: 'Retry', onAction: _load),
            if (ride != null) ...[
              _header(ride),
              if (_expanded) ...[
                const SizedBox(height: Space.md + 2),
                SegmentTabs<_LiveTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab), options: [
                  (_LiveTab.navigation, 'Navigation'),
                  (_LiveTab.participants, _ride?.participantCount == null ? 'Participants' : 'Participants (${_ride!.participantCount})'),
                  (_LiveTab.info, 'Ride Info'),
                ]),
                const SizedBox(height: Space.md + 2),
                ...switch (_tab) {
                  _LiveTab.navigation => _navigation(),
                  _LiveTab.participants => _participants(),
                  _LiveTab.info => _info(ride),
                },
              ],
            ],
          ]))),
      )),
      ])),
    );
  }

  /// The sheet's first row (design page 28): the ride's state, where it goes, and the button that folds the sheet.
  Widget _header(Ride ride) {
    final open = _closed == null;
    return Row(children: [
      // The live dot breathes while the ride is open and stops when it ends (page 76).
      Flexible(child: StatusChip(label: open ? 'In Progress' : 'Ended', tone: open ? ChipTone.live : ChipTone.neutral, dot: true,
        breathe: open)),
      const SizedBox(width: Space.sm),
      // As in the design ("To Lakeview Point") when the destination has a name.
      Expanded(child: Text(switch (_route?.destination?.name) { final name? => 'To $name', null => widget.community.name },
        style: context.type.muted.copyWith(color: context.colors.text), maxLines: 1, overflow: TextOverflow.ellipsis)),
      const SizedBox(width: Space.sm),
      IconButton(
        tooltip: _expanded ? 'Show less' : 'Show more',
        onPressed: () => setState(() => _expanded = !_expanded),
        style: IconButton.styleFrom(backgroundColor: context.colors.surfaceMuted, fixedSize: const Size(44, 44)),
        icon: Icon(_expanded ? Icons.expand_more : Icons.expand_less, color: context.colors.text),
      ),
    ]);
  }

  List<Widget> _navigation() {
    final me = _me;
    final destination = _route?.destination;
    final toDestination = me != null && destination != null
        ? directKm(me.latitude, me.longitude, destination.latitude, destination.longitude) : null;
    final onRoad = _onRoad;
    final shared = _sharing.trails.any((t) => t.isNotEmpty);
    return [
      _Stats(onBlank: _explainNumbers, items: [
        (shared ? km(_sharing.coveredKm) : '—', 'Covered'),
        // As in the design, the road still ahead to the end of the route; otherwise the straight line to the destination.
        if (onRoad != null) (km(onRoad.endKm), 'Remaining')
        else (toDestination == null ? '—' : km(toDestination), 'To destination'),
        ('—', 'ETA'),
      ]),
      const SizedBox(height: Space.sm),
      Row(children: [
        Expanded(child: Text(
          me != null ? (onRoad != null ? 'Distances along the planned road · no ETA' : 'Straight-line distances · no ETA')
              : _route == null ? (_routeUnavailable ? 'The route could not be loaded.' : 'Loading the route…')
              : _route!.isEmpty ? 'No route was set for this ride.' : 'Share your location to see distances.',
          style: context.type.caption.copyWith(fontWeight: FontWeight.w400))),
        Semantics(button: true, label: 'About these numbers', excludeSemantics: true, child: InkWell(
          onTap: _explainNumbers,
          customBorder: const CircleBorder(),
          child: Padding(padding: EdgeInsets.all(Space.sm), child: Icon(Icons.info_outline, size: 20, color: context.colors.iconMuted)))),
      ]),
    ];
  }

  /// Design page 38: why a figure is what it is, or blank. Truthful to what this screen measures: Covered is the shared
  /// points on this screen, the distances are road or straight-line, and there is no ETA.
  void _explainNumbers() {
    final road = _route?.road != null;
    final shared = _sharing.trails.any((t) => t.isNotEmpty);
    showInfoSheet(context, title: 'We do not guess', actionLabel: 'Got it', closeLabel: null, children: [
      Text(_nextLine(), style: AppText.body),
      const SizedBox(height: Space.md),
      InfoRow(icon: Icons.route_outlined, text: shared
          ? 'Covered adds up the straight lines between the points you shared on this screen.'
          : 'Covered is blank until you share your location on this screen. It adds up the straight lines between the '
            'points you share.'),
      InfoRow(icon: Icons.straighten, text: road
          ? 'Remaining and the next stop are measured along the road the leader planned, from the point on it closest to '
            'your last point. More than ${(offRoadKm * 1000).round()} m from that road, or where it passes you twice and '
            'your direction is not clear yet, they are straight-line ("direct") distances instead.'
          : 'To destination and the next stop are straight-line ("direct") distances from your last point, not road '
            'distances.'),
      InfoRow(icon: Icons.schedule, text: 'ETA and turn-by-turn directions are not part of rides yet.'
        '${road ? ' The road on the map is the route the leader planned.' : ''}'),
    ]);
  }

  List<Widget> _participants() {
    final me = _me;
    final others = _others;
    final error = _riders.error;
    return [
      // Off until the rider turns it on (design page 30).
      Container(
        padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.sm, Space.sm),
        decoration: BoxDecoration(color: context.colors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.card)),
        child: Row(children: [
          Icon(Icons.visibility_outlined, color: context.colors.text, size: 22),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Show rider positions', style: AppText.label),
            Text(!_riders.visible ? 'Off' : _riders.refreshedAt == null ? (error == null ? 'Loading…' : 'Not loaded')
                : 'Updated ${agoShort(_riders.refreshedAt!)} · every 15 s', style: context.type.muted),
          ])),
          Switch(value: _riders.visible, onChanged: _closed == null ? (_) => _toggleRiders() : null),
        ])),
      const SizedBox(height: Space.sm),
      _RiderRow(you: true, title: 'You', subtitle: _sharingLine()),
      if (!_riders.visible) Padding(padding: const EdgeInsets.only(top: Space.md), child: Text(
        'Positions are loaded only while this is on and this screen is open. Riders appear only if they share their location on this ride.',
        style: context.type.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4)))
      else if (error != null) Padding(padding: const EdgeInsets.only(top: Space.md), child: InlineState(kind: StateKind.error,
        title: 'Positions unavailable', message: '${error.message} Nothing is shown until they load again.',
        actionLabel: 'Retry', onAction: _riders.refresh))
      else if (_riders.refreshedAt == null) const Padding(padding: EdgeInsets.only(top: Space.md),
        child: InlineState(kind: StateKind.loading, title: 'Loading rider positions…'))
      else if (others.isEmpty) Padding(padding: const EdgeInsets.only(top: Space.md), child: Text(
        'No other rider is sharing their location right now.', style: context.type.muted))
      else ...[
        for (final rider in others) _riderRow(rider, me),
        const SizedBox(height: Space.sm),
        Text('Points older than 15 minutes are not shown.', style: context.type.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4)),
      ],
      ..._alsoRiding(others),
    ];
  }

  /// Riders on the ride who are not on the position list: everyone else while positions are off, and those not sharing
  /// their location while they are on.
  List<Widget> _alsoRiding(List<RiderLocation> sharing) {
    final shown = {_api.appAccountId, for (final rider in sharing) rider.accountId};
    final rest = [for (final member in _names.latest?.participants ?? const <Member>[]) if (!shown.contains(member.accountId)) member];
    if (rest.isEmpty) return const [];
    final positions = _riders.visible && _riders.refreshedAt != null && _riders.error == null;
    return [
      const SizedBox(height: Space.lg),
      Text(positions ? 'Not sharing their location' : 'On this ride', style: AppText.label),
      const SizedBox(height: Space.xs),
      for (final member in rest) MemberRow(communityId: _c, member: member),
      Text('Riders without saved rider details show as a short code.', style: context.type.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4)),
    ];
  }

  /// Another rider who shares their location: initials, role, and "Live" or "Last seen …" in words beside the colour.
  Widget _riderRow(RiderLocation rider, Fix? me) {
    final member = _names.member(rider.accountId);
    final live = _riders.isLive(rider);
    final seen = agoShort(rider.capturedAt);
    return _RiderRow(
      icon: _ride?.vehicleType == RiderType.bicycle ? Icons.pedal_bike : Icons.two_wheeler,
      initials: memberInitials(member?.displayName),
      color: AppColors.avatars[stableHash(rider.accountId) % AppColors.avatars.length],
      leader: member?.role == CommunityRole.leader,
      title: _names.name(rider.accountId),
      subtitle: [
        ?member?.role.label,
        if (live) seen,
        accuracy(rider.accuracyM),
        if (me != null) '${km(directKm(me.latitude, me.longitude, rider.point.latitude, rider.point.longitude))} away',
      ].join(' · '),
      status: StatusChip(label: live ? 'Live' : 'Last seen $seen', tone: live ? ChipTone.live : ChipTone.neutral, dot: true),
      onTap: () => _showRider(rider));
  }

  String _sharingLine() => switch (_sharing.phase) {
    SharingPhase.sharing => 'Sharing · server received ${agoShort(_sharing.lastReceivedAt!)}',
    SharingPhase.paused => 'Sharing paused · ${locationCount(_sharing.waiting)} to send',
    SharingPhase.waitingForFix => _sharing.lastFix == null ? 'Sharing on · waiting for a location' : 'Sharing on · sending the first point',
    SharingPhase.starting => 'Starting to share…',
    SharingPhase.stopping => 'Stopping…',
    _ => 'Not sharing your location',
  };

  /// Ride Info (design page 31): the route as a line, the ride's facts in one line, then chat, leave and end.
  List<Widget> _info(Ride ride) {
    final route = _route;
    final stops = route?.stops ?? const <RidePoint>[];
    var total = 0.0;
    for (var i = 1; i < stops.length; i++) {
      total += directKm(stops[i - 1].latitude, stops[i - 1].longitude, stops[i].latitude, stops[i].longitude);
    }
    final routeText = route == null ? (_routeUnavailable ? 'The route could not be loaded.' : 'Loading the route…')
        : route.isEmpty ? 'No route was set for this ride.'
        : [
            '${route.breakpoints.length} ${route.breakpoints.length == 1 ? 'breakpoint' : 'breakpoints'}'
                '${route.destination == null ? '' : ' and a destination'}',
            if (stops.length > 1) route.road != null ? '${km(route.road!.km)} by road' : '${km(total)} between stops (direct)',
          ].join(' · ');
    final open = _closed == null;
    return [
      if (route != null && !route.isEmpty) ...[
        RouteLine(stops: [
          for (var i = 0; i < stops.length; i++)
            if (route.destination != null && i == stops.length - 1)
              RouteStopItem(name: stops[i].name ?? 'Destination', kind: StopKind.destination, detail: 'Destination')
            else
              RouteStopItem(name: stops[i].name ?? 'Stop ${i + 1}', kind: i == 0 ? StopKind.start : StopKind.breakpoint,
                detail: 'Breakpoint ${i + 1}'),
        ]),
        const SizedBox(height: Space.xs),
      ],
      Text(routeText, style: context.type.muted),
      const SizedBox(height: Space.xs),
      Text([
        widget.community.name,
        ?ride.vehicleType?.label,
        if (ride.startedAt != null) 'Started ${rideWhen(ride.startedAt!)}',
        'Your role: ${_myRole.label}',
      ].join(' · '), style: context.type.caption),
      const SizedBox(height: Space.lg),
      OutlinedButton.icon(onPressed: open ? _openChat : null, icon: const Icon(Icons.chat_bubble_outline),
        label: Text(_chatLabel('Open ride chat'))),
      const SizedBox(height: Space.md),
      Row(children: [
        Expanded(child: OutlinedButton(onPressed: open && !_busy ? () => _command('leave') : null, child: const Text('Leave ride'))),
        if (_myRole.canManage) ...[
          const SizedBox(width: Space.md),
          Expanded(child: FilledButton(onPressed: open && !_busy ? () => _command('end') : null,
            style: GButtons.danger(context),
            child: const Text('End ride'))),
        ],
      ]),
    ];
  }
}

// ---------- Pieces ----------

/// The ride's name over the map (design page 28), with "Live · 18 riders", and SOS when it moves up here.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.subtitle, required this.live, required this.onBack, required this.menu,
    this.sos});
  final String title;
  final String subtitle;
  final bool live;
  final VoidCallback onBack;
  final Widget menu;
  final Widget? sos;

  @override
  Widget build(BuildContext context) {
    // With large text, SOS moves down beside "Live · 18 riders", so the ride's name keeps its room.
    final low = sos != null && MediaQuery.textScalerOf(context).scale(16) / 16 > 1.2;
    return Row(children: [
      RoundIcon(icon: Icons.arrow_back, label: 'Back', onPressed: onBack, night: true),
      const SizedBox(width: Space.md),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Semantics(header: true, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: AppText.section.copyWith(color: Colors.white, height: 1.15))),
        Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: live ? AppColors.live : LiveMapColors.stale,
            shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Expanded(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: AppText.sans, fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.nightMuted))),
          if (low) ...[const SizedBox(width: Space.sm), sos!],
        ]),
      ])),
      if (sos != null && !low) ...[const SizedBox(width: Space.sm), sos!],
      const SizedBox(width: Space.sm),
      menu,
    ]);
  }
}

/// A round dark control over the map.
class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.label, required this.onPressed, this.size = 52, this.selected = false,
    this.badge});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;
  final bool selected;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: selected ? AppColors.brand : LiveMapColors.control,
      shape: CircleBorder(side: BorderSide(color: selected ? AppColors.brand : LiveMapColors.controlBorder)),
      elevation: 4,
      shadowColor: Colors.black54,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onPressed, child: SizedBox(width: size, height: size,
        child: Icon(icon, size: size * 0.48, color: onPressed == null ? Colors.white38 : Colors.white))),
    );
    return Semantics(button: true, label: label, selected: selected, excludeSemantics: true, child: Tooltip(message: label,
      child: badge == null ? button : Stack(clipBehavior: Clip.none, children: [
        button,
        Positioned(right: -2, top: -2, child: Container(
          constraints: const BoxConstraints(minWidth: 22),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.brand, width: 1.5)),
          child: Text(badge!, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 12,
            fontWeight: FontWeight.w700, color: AppColors.brand)),
        )),
      ])));
  }
}

class _ZoomButtons extends StatelessWidget {
  const _ZoomButtons({required this.onZoom});
  final ValueChanged<double> onZoom;

  @override
  Widget build(BuildContext context) {
    Widget half(IconData icon, String label, double delta) => Semantics(button: true, label: label, excludeSemantics: true,
      child: InkWell(onTap: () => onZoom(delta), child: SizedBox(width: 52, height: 52, child: Icon(icon, color: Colors.white, size: 26))));
    return Material(
      color: LiveMapColors.control,
      shape: const StadiumBorder(side: BorderSide(color: LiveMapColors.controlBorder)),
      elevation: 4,
      shadowColor: Colors.black54,
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        half(Icons.add, 'Zoom in', 1),
        Container(width: 28, height: 1, color: LiveMapColors.controlBorder),
        half(Icons.remove, 'Zoom out', -1),
      ]),
    );
  }
}

/// The talk button. When push-to-talk cannot open it looks off (design page 29): a dashed dark disc, a slashed mic and
/// "PTT off". A tap still explains why (4.5).
class _PttButton extends StatelessWidget {
  const _PttButton({required this.onPressed, required this.available, this.compact = false});
  final VoidCallback onPressed;

  /// Whether the PTT screen opens; otherwise a tap explains why not.
  final bool available;

  /// Smaller, when the map area is short.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final disc = compact ? 64.0 : 92.0;
    final face = Padding(padding: const EdgeInsets.all(Space.sm), child: FittedBox(fit: BoxFit.scaleDown, child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        Icon(available ? Icons.mic_none_rounded : Icons.mic_off_outlined, color: Colors.white, size: compact ? 22 : 30),
        Text(available ? 'PTT' : 'PTT off', maxLines: 1, style: TextStyle(fontFamily: AppText.barlow, fontSize: compact ? 15 : 20,
          height: 1.1, fontWeight: FontWeight.w700, color: Colors.white)),
      ])));
    return Semantics(button: true,
      label: available ? 'Push to talk, floor control only' : 'Push to talk, off. Tap to hear why', excludeSemantics: true,
      child: Container(
        width: disc + (compact ? 12 : 20), height: disc + (compact ? 12 : 20), alignment: Alignment.center,
        decoration: BoxDecoration(color: available ? AppColors.brand.withValues(alpha: 0.25) : Colors.transparent, shape: BoxShape.circle),
        child: available
            ? Material(color: AppColors.brand, shape: const CircleBorder(), elevation: 6, shadowColor: AppColors.shadowStrong,
                clipBehavior: Clip.antiAlias,
                child: InkWell(onTap: onPressed, child: SizedBox(width: disc, height: disc, child: face)))
            : CustomPaint(
                foregroundPainter: DashedBorder(color: AppColors.nightMuted, radius: disc / 2, width: 1.5, dash: 5, gap: 4),
                child: Material(color: AppColors.nightCard, shape: const CircleBorder(), elevation: 4, shadowColor: AppColors.shadowStrong,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(onTap: onPressed, child: SizedBox(width: disc, height: disc, child: face)))),
      ));
  }
}

/// The SOS button over the map: red, with a warning sign, under the thumb.
class _SosButton extends StatelessWidget {
  const _SosButton({required this.onPressed, required this.active});
  final VoidCallback onPressed;

  /// This rider's SOS is active or on its way: the button opens its status.
  final bool active;

  @override
  Widget build(BuildContext context) => Semantics(button: true, label: active ? 'SOS status' : 'Send SOS', excludeSemantics: true,
    child: Container(
      width: 80, height: 80, alignment: Alignment.center,
      decoration: BoxDecoration(color: AppColors.sos.withValues(alpha: active ? 0.5 : 0.28), shape: BoxShape.circle,
        border: active ? Border.all(color: Colors.white, width: 2) : null),
      child: Material(
        color: AppColors.sos,
        shape: const CircleBorder(),
        elevation: 6,
        shadowColor: AppColors.shadowStrong,
        clipBehavior: Clip.antiAlias,
        // The word scales down inside the disc with large text; the button's label says it in full.
        child: InkWell(onTap: onPressed, child: const SizedBox(width: 64, height: 64, child: Padding(padding: EdgeInsets.all(Space.sm),
          child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.warning_amber_rounded, color: Colors.white, size: 24),
            Text('SOS', style: TextStyle(fontFamily: AppText.barlow, fontSize: 17, height: 1.1, fontWeight: FontWeight.w700,
              color: Colors.white)),
          ]))))),
      ),
    ));
}

/// SOS in the top bar (design pages 30 and 31), for when the SOS button has no room over the map.
class _SosPill extends StatelessWidget {
  const _SosPill({required this.onPressed, required this.active});
  final VoidCallback onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) => Semantics(button: true, label: active ? 'SOS status' : 'Send SOS', excludeSemantics: true,
    child: Material(
      color: AppColors.sos,
      shape: StadiumBorder(side: active ? const BorderSide(color: Colors.white, width: 2) : BorderSide.none),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onPressed, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
        child: const Padding(padding: EdgeInsets.symmetric(horizontal: Space.md), child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.warning_amber_rounded, color: Colors.white, size: 18),
          SizedBox(width: 6),
          Text('SOS', style: TextStyle(fontFamily: AppText.barlow, fontSize: 18, height: 1.1, fontWeight: FontWeight.w700,
            color: Colors.white)),
        ])))),
    ));
}

/// The space the design gives to turn-by-turn instructions. Without them it shows location sharing and the distance to
/// the next stop, along the planned road or in a straight line, instead.
class _SharingCard extends StatelessWidget {
  const _SharingCard({required this.sharing, required this.nextLine, this.basis, this.notice, this.compact = false});
  final LocationSharing sharing;
  final String nextLine;

  /// What was cleared when Groupify left the screen. Shown in the card, in amber, until the rider shares again.
  final String? notice;

  /// For a short map area: routine details give way. Problems, waiting points and what was cleared are always shown.
  final bool compact;

  /// How [nextLine]'s distance is measured, such as "Along the road", when it is a distance.
  final String? basis;

  @override
  Widget build(BuildContext context) {
    final phase = sharing.phase;
    final problem = phase == SharingPhase.denied || phase == SharingPhase.failed || phase == SharingPhase.revokeUncertain;
    final paused = phase == SharingPhase.paused;
    final busy = phase == SharingPhase.starting || phase == SharingPhase.stopping;
    final waiting = sharing.waiting;
    final cleared = phase == SharingPhase.off && notice != null;
    final (title, detail) = switch (phase) {
      SharingPhase.off when cleared => (notice!.startsWith('Location sharing') ? 'Sharing stopped' : 'Share your location', notice!),
      SharingPhase.off => ('Share your location', 'Riders on this ride see you only while this screen is open.'),
      SharingPhase.starting => ('Starting to share…', 'Asking for location permission and your consent for this ride.'),
      SharingPhase.denied => ('Location not shared', sharing.problem ?? ''),
      SharingPhase.waitingForFix => (nextLine, sharing.lastFix == null
          ? 'Sharing on · waiting for your first location'
          : 'Sharing on · sending your first point (${accuracy(sharing.lastFix!.accuracyM)})'),
      SharingPhase.sharing => (nextLine, '${basis == null ? '' : '$basis · '}your point reached the server '
          '${agoShort(sharing.lastReceivedAt!)} (${accuracy(sharing.lastSent!.accuracyM)})'
          '${sharing.saving ? ' · saving battery while you are stopped' : ''}'),
      SharingPhase.paused => ('Location not sent yet', '${waiting == 0 ? '' : '${locationCount(waiting)} '
          '${waiting == 1 ? 'is' : 'are'} waiting on this ${sharing.persistent ? 'phone' : 'page'}. '}'
          'Location is paused while Groupify tries again every 15 s, for up to 5 minutes.'),
      SharingPhase.failed => ('Sharing stopped', sharing.problem ?? ''),
      SharingPhase.stopping => ('Stopping…', 'Stopping on this phone and withdrawing your consent.'),
      SharingPhase.revokeUncertain => ('Sharing stopped on this phone', sharing.problem ?? ''),
    };
    final actions = switch (phase) {
      SharingPhase.off => [('Share', sharing.start)],
      SharingPhase.denied || SharingPhase.failed => [('Try again', sharing.start)],
      SharingPhase.waitingForFix || SharingPhase.sharing => [('Stop', sharing.stop)],
      SharingPhase.paused => [('Try now', sharing.retryNow), ('Stop', sharing.stop)],
      SharingPhase.revokeUncertain => [('Retry', sharing.confirmStop)],
      SharingPhase.starting || SharingPhase.stopping => <(String, Future<void> Function())>[],
    };
    final amber = paused || cleared;
    final shownDetail = compact && !problem && !amber && phase != SharingPhase.revokeUncertain ? '' : detail;
    final children = [
        for (final (i, (label, action)) in actions.indexed) ...[
          if (i > 0) const SizedBox(width: Space.xs, height: Space.xs),
          TextButton(
            onPressed: action,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: phase == SharingPhase.off ? AppColors.brand : AppColors.nightRaised,
              minimumSize: const Size(64, 44),
              textStyle: const TextStyle(fontFamily: AppText.sans, fontSize: 14, fontWeight: FontWeight.w700),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field))),
            child: Text(label),
          ),
        ],
      ];
    // Two actions share one width.
    final buttons = actions.isEmpty ? null
        : IntrinsicWidth(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontFamily: AppText.sans, fontSize: 15, height: 1.3, fontWeight: FontWeight.w700, color: Colors.white)),
      if (shownDetail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(shownDetail,
        style: TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.35, fontWeight: FontWeight.w500,
          color: amber ? AppColors.nightNoticeText : AppColors.nightMuted))),
    ]);
    return Semantics(container: true, liveRegion: problem || amber, child: Container(
      padding: const EdgeInsets.fromLTRB(Space.md, Space.md, Space.md, Space.md),
      decoration: BoxDecoration(color: amber ? AppColors.nightNotice : AppColors.nightGlass, borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: problem ? context.colors.dangerBorder : amber ? AppColors.notice : LiveMapColors.controlBorder)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Container(width: 40, height: 40, alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(Radii.sign + 2),
              color: problem ? AppColors.sosFill : amber ? AppColors.notice : AppColors.brand),
            child: busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Icon(problem || cleared ? Icons.location_off_outlined : paused ? Icons.cloud_off_outlined
                      : phase == SharingPhase.sharing ? Icons.my_location : Icons.location_on_outlined,
                    color: problem ? context.colors.dangerBorder : amber ? context.colors.text : Colors.white, size: 22)),
          const SizedBox(width: Space.md),
          Expanded(child: text),
          if (buttons != null) ...[const SizedBox(width: Space.sm), buttons],
        ]),
      ]),
    ));
  }
}

/// "1 location", "3 locations".
String locationCount(int n) => '$n location${n == 1 ? '' : 's'}';

class _ClosedCard extends StatelessWidget {
  const _ClosedCard({required this.reason, required this.onBack, this.deletedMessages = 0});
  final String reason;
  final VoidCallback onBack;

  /// Unsent chat messages deleted from the phone because they can no longer be sent.
  final int deletedMessages;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Container(
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.md, Space.md),
    decoration: BoxDecoration(color: AppColors.nightGlass, borderRadius: BorderRadius.circular(Radii.xl),
      border: Border.all(color: LiveMapColors.controlBorder)),
    child: Row(children: [
      const Icon(Icons.flag_outlined, color: Colors.white),
      const SizedBox(width: Space.md),
      Expanded(child: Text('$reason Location sharing, rider positions and chat are off.${deletedMessages == 0 ? ''
          : ' $deletedMessages unsent chat ${deletedMessages == 1 ? 'message was' : 'messages were'} deleted.'}',
        style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14, height: 1.35, color: Colors.white))),
      TextButton(onPressed: onBack, style: TextButton.styleFrom(foregroundColor: AppColors.nightBrandText), child: const Text('Back')),
    ]),
  ));
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Container(
    padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.xs, Space.xs),
    decoration: BoxDecoration(color: AppColors.nightNotice, borderRadius: BorderRadius.circular(Radii.field),
      border: Border.all(color: AppColors.notice)),
    child: Row(children: [
      const Icon(Icons.info_outline, color: AppColors.nightNoticeText, size: 20),
      const SizedBox(width: Space.sm),
      Expanded(child: Text(text, style: const TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.35,
        fontWeight: FontWeight.w500, color: AppColors.nightNoticeText))),
      IconButton(onPressed: onClose, tooltip: 'Dismiss', icon: const Icon(Icons.close, color: AppColors.nightNoticeText, size: 20)),
    ]),
  ));
}

/// The live figures in Barlow (design page 28). An unknown figure is "—", and screen readers hear "not available".
class _Stats extends StatelessWidget {
  const _Stats({required this.items, this.onBlank});
  final List<(String, String)> items;

  /// A tap on a blank figure says why it is blank (design page 38).
  final VoidCallback? onBlank;

  static final _unit = RegExp(r'^([\d.,]+) (\S+)$');

  @override
  Widget build(BuildContext context) => IntrinsicHeight(child: Row(children: [
    for (var i = 0; i < items.length; i++) ...[
      if (i > 0) VerticalDivider(width: Space.lg, thickness: 1, color: context.colors.border),
      Expanded(child: Semantics(label: '${items[i].$2}: ${items[i].$1 == '—' ? 'not available' : items[i].$1}', excludeSemantics: true,
        button: items[i].$1 == '—' && onBlank != null, hint: items[i].$1 == '—' && onBlank != null ? 'Says why it is blank' : null,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: items[i].$1 == '—' ? onBlank : null, child: Column(children: [
          FittedBox(child: switch (_unit.firstMatch(items[i].$1)) {
            final m? => Text.rich(TextSpan(children: [
              TextSpan(text: m[1], style: AppText.figure.copyWith(fontSize: 30)),
              TextSpan(text: ' ${m[2]}', style: context.type.caption.copyWith(fontSize: 13, color: context.colors.text)),
            ])),
            null => Text(items[i].$1, style: AppText.figure.copyWith(fontSize: 30)),
          }),
          const SizedBox(height: 2),
          Text(items[i].$2, textAlign: TextAlign.center, style: context.type.caption),
        ])))),
    ],
  ]));
}

/// A rider on the Participants tab: you first, then riders who share, with Live or Last seen in words.
class _RiderRow extends StatelessWidget {
  const _RiderRow({required this.title, required this.subtitle, this.icon = Icons.navigation, this.initials, this.color,
    this.status, this.onTap, this.you = false, this.leader = false});
  final String title;
  final String subtitle;
  final IconData icon;
  final String? initials;
  final Color? color;
  final Widget? status;
  final VoidCallback? onTap;
  final bool you;
  final bool leader;

  @override
  Widget build(BuildContext context) {
    final disc = Container(width: 44, height: 44, alignment: Alignment.center,
      decoration: BoxDecoration(color: you ? AppColors.brand : color ?? context.colors.surfaceMuted, shape: BoxShape.circle),
      child: initials != null && !you
          ? Text(initials!, style: const TextStyle(fontFamily: AppText.barlow, fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white))
          : Icon(icon, size: 22, color: you || color != null ? Colors.white : context.colors.iconMuted));
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.field),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: Space.sm), child: Row(children: [
        if (leader) Stack(clipBehavior: Clip.none, children: [
          disc,
          const Positioned(top: -9, right: -5, child: Crown(size: 18, semanticLabel: 'Leader')),
        ]) else disc,
        const SizedBox(width: Space.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: AppText.label, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(subtitle, style: context.type.muted, maxLines: 2, overflow: TextOverflow.ellipsis),
        ])),
        if (status != null) ...[const SizedBox(width: Space.sm), Flexible(flex: 0, child: status!)],
      ])),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Row(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 22, color: context.colors.text),
      const SizedBox(width: Space.md),
      Expanded(child: Text(text, style: AppText.body)),
    ]));
}

/// The line every SOS surface keeps, in the soft-red box of design page 38.
class _NotEmergencyBox extends StatelessWidget {
  const _NotEmergencyBox();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(Space.md),
    decoration: BoxDecoration(color: context.colors.dangerBackground, borderRadius: BorderRadius.circular(Radii.field)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(Icons.info_outline, color: context.colors.dangerText, size: 20),
      const SizedBox(width: Space.sm),
      Expanded(child: Text('This is not a call to emergency services. Call your local emergency number if you need them.',
        style: context.type.muted.copyWith(color: context.colors.dangerText, fontWeight: FontWeight.w700))),
    ]),
  );
}

/// A red card for active SOS (design page 40), or an amber one when the SOS status could not be checked. Tapping its
/// title opens the full list; one SOS from another rider can also be shown on the map or resolved from here.
class _SosBanner extends StatelessWidget {
  const _SosBanner({required this.title, required this.subtitle, required this.onTap, required this.note, this.warning = false,
    this.actions = const []});
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String note;
  final bool warning;
  final List<Widget> actions;

  /// "Show on map": white on the red card.
  static final light = FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.lightDangerText,
    minimumSize: const Size.fromHeight(44), textStyle: AppText.title,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field)));

  /// "Resolve": outlined white on the red card.
  static final outline = OutlinedButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size.fromHeight(44),
    side: const BorderSide(color: Colors.white, width: 1.5), textStyle: AppText.title,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field)));

  @override
  Widget build(BuildContext context) {
    final foreground = warning ? context.colors.noticeText : Colors.white;
    return Semantics(container: true, liveRegion: true, child: Material(
      color: warning ? context.colors.noticeBackground : AppColors.sos,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card),
        side: warning ? const BorderSide(color: AppColors.notice) : BorderSide.none),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(onTap: onTap, child: Semantics(button: true, label: '$title. $subtitle', excludeSemantics: true, child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.xs),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: Icon(warning ? Icons.sync_problem : Icons.warning_amber_rounded,
              color: foreground, size: 22)),
            const SizedBox(width: Space.sm),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.section.copyWith(fontSize: 22, color: foreground)),
              Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: AppText.sans, fontSize: 13,
                height: 1.35, fontWeight: FontWeight.w600, color: foreground)),
            ])),
            Icon(Icons.chevron_right, color: foreground),
          ])))),
        if (actions.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0), child: Row(children: [
          for (final (i, action) in actions.indexed) ...[
            if (i > 0) const SizedBox(width: Space.sm),
            Expanded(child: action),
          ],
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.md), child: Text(note,
          style: TextStyle(fontFamily: AppText.sans, fontSize: 12, height: 1.4, fontWeight: FontWeight.w600, color: foreground))),
      ]),
    ));
  }
}

class _SosItem extends StatelessWidget {
  const _SosItem({required this.title, required this.lines, required this.actions, this.active = true});
  final String title;
  final List<String> lines;
  final List<Widget> actions;

  /// Active on the server; otherwise this rider's SOS has not gone out yet.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: Space.md),
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(Radii.card), border: Border.all(color: c.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 40, height: 40, decoration: const BoxDecoration(color: AppColors.sos, shape: BoxShape.circle),
            child: const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 22, semanticLabel: 'SOS')),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: AppText.label.copyWith(fontSize: 15, color: c.text)),
            for (final line in lines) Padding(padding: const EdgeInsets.only(top: 2), child: Text(line, style: context.type.muted)),
          ])),
          const SizedBox(width: Space.sm),
          StatusChip(label: active ? 'Active' : 'Not sent', tone: active ? ChipTone.danger : ChipTone.notice, dot: true),
        ]),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Row(children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: Space.sm),
              Expanded(child: actions[i]),
            ],
          ]),
        ],
      ]),
    );
  }
}
