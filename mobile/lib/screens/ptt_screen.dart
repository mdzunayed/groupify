import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/ride_names.dart';
import '../live/ptt.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// 11 · PTT — Communication, as floor control only. No voice service is chosen yet (OD-06), so this screen takes and gives
/// back the ride's single speaker slot and says plainly that riders do not hear anything. Tap to talk, tap to stop (D3).
/// There is no microphone use, waveform or "connected" count, because nothing is recorded or connected.
class PttScreen extends StatefulWidget {
  const PttScreen({super.key, required this.communityId, required this.rideId, required this.rideTitle, required this.role,
    this.interval = const Duration(seconds: 2)});
  final String communityId;
  final String rideId;
  final String rideTitle;

  /// This rider's role in the ride's community: a Leader or Co-leader may interrupt a Member.
  final CommunityRole role;

  /// How often the screen checks who has the floor while it is open.
  final Duration interval;

  @override
  State<PttScreen> createState() => _PttScreenState();
}

class _PttScreenState extends State<PttScreen> {
  late final PttController _ptt;
  AppLifecycleListener? _lifecycle;
  bool _initialized = false;
  late RideNames _names;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _ptt = PttController(api: AuthScope.read(context).api, communityId: widget.communityId, rideId: widget.rideId,
      role: widget.role, interval: widget.interval)..addListener(_changed);
    _names = RideNames.of(widget.rideId)..addListener(_changed);
    unawaited(_names.refresh(AuthScope.read(context).api, widget.communityId, widget.rideId));
    // Nothing can be said from the background (OD-08), so leaving the app gives the floor back.
    _lifecycle = AppLifecycleListener(onHide: _ptt.pause, onShow: _ptt.start);
    _ptt.start();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _ptt.removeListener(_changed);
    // Closing the screen gives back a floor it holds.
    _ptt.dispose();
    _names.removeListener(_changed);
    super.dispose();
  }

  void _primary() {
    switch (_ptt.phase) {
      case PttPhase.speaking || PttPhase.elsewhere:
        unawaited(_ptt.stop());
      case PttPhase.disconnected:
        unawaited(_ptt.refresh());
      case PttPhase.closed:
        Navigator.of(context).pop();
      default:
        if (_ptt.canTalk) unawaited(_ptt.talk());
    }
  }

  /// Riders currently on the ride, from the shared participant list; null until it loads.
  int? get _riderCount {
    final riders = _names.latest;
    return riders == null ? null : riders.participants.length + riders.others;
  }

  String _who(FloorHolder holder) => holder.mine ? 'You' : _names.name(holder.accountId);

  String _short(ApiException error) => switch (error.kind) {
    ApiFailure.network => 'No connection to Groupify.',
    ApiFailure.unavailable || ApiFailure.rateLimited => 'Groupify did not answer.',
    ApiFailure.protocol => 'The answer from Groupify was unclear.',
    ApiFailure.authentication => 'Your session ended. Sign in again.',
    _ => error.message,
  };

  @override
  Widget build(BuildContext context) {
    final ptt = _ptt;
    final phase = ptt.phase;
    final holder = ptt.holder;
    final every = '${ptt.interval.inSeconds} s';

    final (String title, String detail) = switch (phase) {
      PttPhase.loading => ('Checking the floor…', 'One rider at a time has the floor.'),
      PttPhase.idle => ('No one has the floor', 'Tap to talk to take it, and tap again to stop.'),
      PttPhase.requesting => ('Asking for the floor…', ptt.canInterrupt ? 'This interrupts the Member who has it.' : ''),
      PttPhase.speaking => ('You have the floor', 'Voice is not connected yet, so riders do not hear you. Tap to stop when you are done.'),
      PttPhase.stopping => ('Giving back the floor…', ''),
      PttPhase.listening => ('${_who(holder!)} has the floor', ptt.canInterrupt
          ? 'As a ${widget.role.label} you can interrupt a Member.'
          : holder.role.canManage && widget.role.canManage
              ? 'Leaders and Co-leaders do not interrupt each other. Wait until it is free.'
              : 'Wait until it is free.'),
      PttPhase.preempted => ('Interrupted by ${ptt.interruptedBy!.label}', '${_who(holder!)} took the floor. You can talk again when it is free.'),
      PttPhase.elsewhere => ('You have the floor on another session', 'Your account took it on another device or before Groupify '
          'restarted. It stays yours until you stop it or leave the ride.'),
      PttPhase.disconnected => ('Floor status not checked', '${_short(ptt.statusError!)} Trying again every $every.'),
      PttPhase.closed => ('Push-to-talk closed', ptt.closed!),
    };

    final (String action, bool enabled, bool emphasis) = switch (phase) {
      PttPhase.loading => ('Checking…', false, true),
      PttPhase.idle => ('Tap to talk', true, true),
      PttPhase.requesting => ('Asking for the floor…', false, true),
      PttPhase.speaking || PttPhase.elsewhere => ('Tap to stop', true, false),
      PttPhase.stopping => ('Giving back the floor…', false, false),
      PttPhase.listening || PttPhase.preempted => ptt.canInterrupt ? ('Interrupt and talk', true, true) : ('Wait for the floor', false, true),
      PttPhase.disconnected => ('Check again', true, false),
      PttPhase.closed => ('Close', true, false),
    };

    final media = MediaQuery.of(context);
    final discSize = math.min(260.0, math.max(168.0, media.size.height * 0.27));
    final showHolder = holder != null && (phase == PttPhase.speaking || phase == PttPhase.listening ||
        phase == PttPhase.preempted || phase == PttPhase.elsewhere || phase == PttPhase.stopping);

    return AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Scaffold(
      backgroundColor: _Ptt.night,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: RadialGradient(center: Alignment(0, -0.2), radius: 0.95,
          colors: [Color(0xFF10275C), Color(0xFF0B1426), _Ptt.night])),
        child: SafeArea(child: Column(children: [
          Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.fromLTRB(Space.sm, Space.sm, 0, 0),
            child: IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, color: Colors.white, size: 30)))),
          Expanded(child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.lg),
            child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Column(children: [
              Semantics(header: true, child: const Text('PTT — Group Channel', textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Montserrat', fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2))),
              const SizedBox(height: Space.sm),
              // Design 11's "Lakeside Loop Ride · 18 connected". The app knows who is on the ride, not who has this screen
              // open, so it counts riders.
              Text('${widget.rideTitle}${_riderCount == null ? '' : ' · ${_riderCount == 1 ? '1 rider' : '$_riderCount riders'}'}',
                textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'Montserrat', fontSize: 17, color: Color(0xCCFFFFFF), height: 1.35)),
              const SizedBox(height: Space.md),
              const _VoicePill(),
              SizedBox(height: media.size.height < 760 ? Space.lg : Space.xxl),
              _Disc(phase: phase, size: discSize, onTap: enabled && phase != PttPhase.closed && phase != PttPhase.disconnected
                  ? _primary : null),
              SizedBox(height: media.size.height < 760 ? Space.lg : Space.xxl),
              Semantics(liveRegion: true, child: Text(title, textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Montserrat', fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white, height: 1.25))),
              if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Text(detail, textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Montserrat', fontSize: 15, height: 1.45, color: Color(0xCCFFFFFF)))),
              if (phase == PttPhase.speaking && ptt.statusError != null)
                _Note(text: 'Floor status not checked: ${_short(ptt.statusError!)} You may have lost the floor.', warning: true),
              if (ptt.problem != null) _Note(text: ptt.problem!, warning: true),
              if (ptt.notice != null) _Note(text: ptt.notice!),
              if (showHolder) Padding(padding: const EdgeInsets.only(top: Space.xl), child: _HolderCard(
                name: _who(holder), detail: '${holder.role.label} · since ${clockTime(holder.claimedAt)}')),
            ]))),
          )),
          Padding(padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg), child: Center(child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460), child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: enabled ? _primary : null,
                style: FilledButton.styleFrom(
                  backgroundColor: emphasis ? AppColors.brand : const Color(0xFF262B33),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: const Color(0xFF1B2029),
                  disabledForegroundColor: const Color(0x99FFFFFF),
                  minimumSize: const Size.fromHeight(60),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: emphasis && enabled ? AppColors.brand : const Color(0xFF3A414C))),
                  textStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 19, fontWeight: FontWeight.w700)),
                child: Text(action))),
              const SizedBox(height: Space.md),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.info_outline, color: Color(0xB3FFFFFF), size: 18)),
                const SizedBox(width: Space.sm),
                Expanded(child: Text('This shows who has the floor; it does not carry voice yet.'
                    '${phase == PttPhase.elsewhere ? '' : ' Closing this screen or leaving Groupify gives your floor back.'}',
                  style: const TextStyle(fontFamily: 'Montserrat', fontSize: 13, height: 1.4, color: Color(0xB3FFFFFF)))),
              ]),
            ]))),
          ),
        ])),
      ),
    ));
  }
}

class _Ptt {
  static const night = Color(0xFF0A0D12);
  static const blue = Color(0xFF1D4ED8);
  static const ring = Color(0xFF60A5FA);
  static const slate = Color(0xFF334155);
  static const amber = Color(0xFFF59E0B);
}

/// Always visible: there is no voice yet.
class _VoicePill extends StatelessWidget {
  const _VoicePill();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 6),
    decoration: BoxDecoration(color: const Color(0x26F59E0B), borderRadius: BorderRadius.circular(999),
      border: Border.all(color: const Color(0x80F59E0B))),
    child: const Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.volume_off_outlined, size: 16, color: Color(0xFFFCD34D)),
      SizedBox(width: 6),
      Flexible(child: Text('Voice not connected — floor control only',
        style: TextStyle(fontFamily: 'Montserrat', fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFFFDE68A)))),
    ]),
  );
}

/// The mic disc with its rings. It does not animate: nothing is being recorded or sent.
class _Disc extends StatelessWidget {
  const _Disc({required this.phase, required this.size, this.onTap});
  final PttPhase phase;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final mine = phase == PttPhase.speaking || phase == PttPhase.stopping;
    final busy = phase == PttPhase.listening || phase == PttPhase.preempted || phase == PttPhase.elsewhere;
    final quiet = phase == PttPhase.closed || phase == PttPhase.disconnected || phase == PttPhase.loading;
    final fill = busy || quiet ? _Ptt.slate : _Ptt.blue;
    final rim = mine ? _Ptt.ring : phase == PttPhase.disconnected ? _Ptt.amber : busy || quiet ? const Color(0xFF64748B) : const Color(0xFF3B82F6);
    final ring = busy || quiet ? const Color(0xFF475569) : const Color(0xFF3B82F6);
    final icon = switch (phase) {
      PttPhase.listening || PttPhase.preempted => Icons.record_voice_over_outlined,
      PttPhase.elsewhere => Icons.devices_outlined,
      PttPhase.disconnected => Icons.cloud_off_outlined,
      PttPhase.closed => Icons.mic_off_outlined,
      PttPhase.speaking => Icons.mic,
      _ => Icons.mic_none_rounded,
    };
    final working = phase == PttPhase.requesting || phase == PttPhase.stopping || phase == PttPhase.loading;
    return ExcludeSemantics(child: SizedBox(width: size, height: size, child: Stack(alignment: Alignment.center, children: [
      Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle,
        border: Border.all(color: ring.withValues(alpha: mine ? 0.45 : 0.25), width: 1.5))),
      Container(width: size * 0.76, height: size * 0.76, decoration: BoxDecoration(shape: BoxShape.circle,
        color: ring.withValues(alpha: mine ? 0.12 : 0.06), border: Border.all(color: ring.withValues(alpha: mine ? 0.55 : 0.3), width: 1.5))),
      Material(
        color: fill,
        shape: CircleBorder(side: BorderSide(color: rim, width: mine ? 5 : 3)),
        elevation: mine ? 12 : 4,
        shadowColor: mine ? const Color(0xFF2563EB) : Colors.black54,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: SizedBox(width: size * 0.5, height: size * 0.5, child: Stack(alignment: Alignment.center,
          children: [
            Icon(icon, color: Colors.white.withValues(alpha: quiet ? 0.7 : 1), size: size * 0.2),
            if (working) SizedBox(width: size * 0.42, height: size * 0.42,
              child: const CircularProgressIndicator(strokeWidth: 2.5, color: Color(0xCCFFFFFF))),
          ]))),
      ),
    ])));
  }
}

class _HolderCard extends StatelessWidget {
  const _HolderCard({required this.name, required this.detail});
  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) => Semantics(container: true, label: '$name. $detail. No audio.', excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md + 2),
      decoration: BoxDecoration(color: const Color(0xFF161B23), borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF2A313C))),
      child: Row(children: [
        Container(width: 52, height: 52, decoration: const BoxDecoration(color: Color(0xFF2A313C), shape: BoxShape.circle),
          child: const Icon(Icons.person, color: Color(0xFFCBD5E1), size: 30)),
        const SizedBox(width: Space.lg),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Montserrat', fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
          const SizedBox(height: 2),
          Text(detail, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14, height: 1.35, color: Color(0xB3FFFFFF))),
        ])),
        const SizedBox(width: Space.sm),
        const Tooltip(message: 'No audio: voice is not connected',
          child: Icon(Icons.volume_off_outlined, color: Color(0x99FFFFFF), size: 26)),
      ]),
    ));
}

class _Note extends StatelessWidget {
  const _Note({required this.text, this.warning = false});
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: Space.md), child: Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm + 2),
    decoration: BoxDecoration(
      color: warning ? const Color(0x1FF59E0B) : const Color(0x14FFFFFF),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: warning ? const Color(0x66F59E0B) : const Color(0x33FFFFFF))),
    child: Text(text, textAlign: TextAlign.center,
      style: TextStyle(fontFamily: 'Montserrat', fontSize: 13.5, height: 1.4, color: warning ? const Color(0xFFFDE68A) : const Color(0xE6FFFFFF))),
  ));
}
