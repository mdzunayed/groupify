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
import '../widgets/member_avatar.dart';
import '../widgets/ride_art.dart';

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
      role: widget.role, interval: widget.interval, signals: AuthScope.read(context).signals)..addListener(_changed);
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
      PttPhase.idle => ('The channel is open', 'Take the floor to go first. It holds your turn, but does not carry sound yet.'),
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

    final other = holder != null && !holder.mine && (phase == PttPhase.listening || phase == PttPhase.preempted) ? holder : null;
    final muted = const TextStyle(fontFamily: AppText.sans, fontSize: 14, height: 1.45, fontWeight: FontWeight.w500,
      color: AppColors.nightMuted);

    return AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Scaffold(
      backgroundColor: _Ptt.night,
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, 0), child: Row(children: [
          IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(),
            style: IconButton.styleFrom(backgroundColor: AppColors.nightRaised, fixedSize: const Size(44, 44)),
            icon: const Icon(Icons.close, color: Colors.white, size: 22)),
          Expanded(child: Column(children: [
            Semantics(header: true, child: Text('Group channel', textAlign: TextAlign.center,
              style: AppText.section.copyWith(color: Colors.white))),
            // Design 11's "Lakeside Loop Ride · 18 connected". The app knows who is on the ride, not who has this screen
            // open, so it counts riders.
            Text('${widget.rideTitle}${_riderCount == null ? '' : ' · ${_riderCount == 1 ? '1 rider' : '$_riderCount riders'}'}',
              textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: AppText.sans, fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.nightMuted,
                height: 1.35)),
          ])),
          const SizedBox(width: 44 + Space.sm),
        ])),
        const SizedBox(height: Space.md),
        // Always visible: there is no voice yet.
        const _VoicePill(),
        Expanded(child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.lg),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Column(children: [
            SizedBox(height: media.size.height < 760 ? Space.lg : Space.xxl),
            _Disc(phase: phase, size: discSize,
              holder: other == null ? null : (
                initials: memberInitials(_names.member(other.accountId)?.displayName),
                color: AppColors.avatars[stableHash(other.accountId) % AppColors.avatars.length],
                leader: other.role == CommunityRole.leader),
              onTap: enabled && phase != PttPhase.closed && phase != PttPhase.disconnected ? _primary : null),
            SizedBox(height: media.size.height < 760 ? Space.lg : Space.xxl),
            Semantics(liveRegion: true, child: Text(title, textAlign: TextAlign.center,
              style: AppText.name.copyWith(color: Colors.white))),
            if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Text(detail,
              textAlign: TextAlign.center, style: muted)),
            if (phase == PttPhase.speaking && ptt.statusError != null)
              _Note(text: 'Floor status not checked: ${_short(ptt.statusError!)} You may have lost the floor.', warning: true),
            if (ptt.problem != null) _Note(text: ptt.problem!, warning: true),
            if (ptt.notice != null) _Note(text: ptt.notice!),
            if (showHolder) Padding(padding: const EdgeInsets.only(top: Space.xl), child: _HolderCard(
              name: _who(holder), detail: '${holder.role.label} · since ${clockTime(holder.claimedAt)}')),
          ]))),
        )),
        Padding(padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.sm, Space.lgPlus, Space.lg), child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460), child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: double.infinity, child: FilledButton(
              onPressed: enabled ? _primary : null,
              style: (emphasis ? FilledButton.styleFrom(backgroundColor: AppColors.brand, foregroundColor: Colors.white)
                  : GButtons.onNight()).copyWith(
                backgroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled)
                    ? AppColors.nightRaised : emphasis ? AppColors.brand : AppColors.nightRaised),
                foregroundColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.disabled)
                    ? AppColors.nightMuted : Colors.white)),
              child: Text(action))),
            const SizedBox(height: Space.md),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.info_outline, color: AppColors.nightMuted, size: 18)),
              const SizedBox(width: Space.sm),
              Expanded(child: Text('This shows who has the floor; it does not carry voice yet.'
                  '${phase == PttPhase.elsewhere ? '' : ' Closing this screen or leaving Groupify gives your floor back.'}',
                style: muted.copyWith(fontSize: 13))),
            ]),
          ]))),
        ),
      ])),
    ));
  }
}

class _Ptt {
  static const night = AppColors.night;
  static const blue = AppColors.brand;
  static const ring = AppColors.nightRoute;
  static const slate = AppColors.nightBorder;
  static const amber = AppColors.notice;
}

/// Always visible: there is no voice yet (design pages 35 to 37).
class _VoicePill extends StatelessWidget {
  const _VoicePill();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 6),
    decoration: BoxDecoration(color: AppColors.nightNotice, borderRadius: BorderRadius.circular(999),
      border: Border.all(color: AppColors.notice)),
    child: const Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.mic_off_outlined, size: 16, color: AppColors.nightNoticeText),
      SizedBox(width: 6),
      Flexible(child: Text('Voice not connected',
        style: TextStyle(fontFamily: AppText.sans, fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.nightNoticeText))),
    ]),
  );
}

/// The disc with its rings. Open: a blue mic inside thin rings. Yours: the rings fill. Someone else's: their initials,
/// with the crown when they lead. It does not animate: nothing is being recorded or sent.
class _Disc extends StatelessWidget {
  const _Disc({required this.phase, required this.size, this.holder, this.onTap});
  final PttPhase phase;
  final double size;
  final ({String? initials, Color color, bool leader})? holder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final mine = phase == PttPhase.speaking || phase == PttPhase.stopping;
    final busy = phase == PttPhase.listening || phase == PttPhase.preempted || phase == PttPhase.elsewhere;
    final quiet = phase == PttPhase.closed || phase == PttPhase.disconnected || phase == PttPhase.loading;
    final other = holder;
    final fill = other?.color ?? (busy || quiet ? _Ptt.slate : _Ptt.blue);
    final rim = other != null ? _Ptt.ring : phase == PttPhase.disconnected ? _Ptt.amber : null;
    final icon = switch (phase) {
      PttPhase.listening || PttPhase.preempted => Icons.record_voice_over_outlined,
      PttPhase.elsewhere => Icons.devices_outlined,
      PttPhase.disconnected => Icons.cloud_off_outlined,
      PttPhase.closed => Icons.mic_off_outlined,
      _ => Icons.mic_none_rounded,
    };
    final working = phase == PttPhase.requesting || phase == PttPhase.stopping || phase == PttPhase.loading;
    final inner = size * 0.55;
    final face = other?.initials != null
        ? Text(other!.initials!, style: TextStyle(fontFamily: AppText.barlow, fontSize: inner * 0.36, fontWeight: FontWeight.w700,
            color: Colors.white))
        : Icon(icon, color: Colors.white.withValues(alpha: quiet ? 0.7 : 1), size: size * 0.2);
    return ExcludeSemantics(child: SizedBox(width: size, height: size, child: Stack(alignment: Alignment.center, children: [
      Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle,
        color: mine ? AppColors.brand.withValues(alpha: 0.14) : null,
        border: mine ? null : Border.all(color: AppColors.nightBorder, width: 1.5))),
      Container(width: size * 0.79, height: size * 0.79, decoration: BoxDecoration(shape: BoxShape.circle,
        color: mine ? AppColors.brand.withValues(alpha: 0.28) : null,
        border: mine ? null : Border.all(color: AppColors.nightBorder, width: 1.5))),
      Material(
        color: fill,
        shape: CircleBorder(side: rim == null ? BorderSide.none : BorderSide(color: rim, width: 5)),
        elevation: mine ? 10 : 4,
        shadowColor: mine ? AppColors.brand : AppColors.shadowStrong,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: SizedBox(width: inner, height: inner, child: Stack(alignment: Alignment.center,
          children: [
            face,
            if (working) SizedBox(width: inner * 0.84, height: inner * 0.84,
              child: const CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.nightMuted)),
          ]))),
      ),
      if (other != null && other.leader) Positioned(top: (size - inner) / 2 - 6, right: (size - inner) / 2 - 6,
        child: Crown(size: size * 0.12)),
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
      decoration: BoxDecoration(color: AppColors.nightCard, borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: AppColors.nightBorder)),
      child: Row(children: [
        Container(width: 44, height: 44, decoration: const BoxDecoration(color: AppColors.nightRaised, shape: BoxShape.circle),
          child: const Icon(Icons.person, color: AppColors.nightMuted, size: 26)),
        const SizedBox(width: Space.lg),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: AppText.sans, fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
          const SizedBox(height: 2),
          Text(detail, style: const TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.35, fontWeight: FontWeight.w500,
            color: AppColors.nightMuted)),
        ])),
        const SizedBox(width: Space.sm),
        const Tooltip(message: 'No audio: voice is not connected',
          child: Icon(Icons.volume_off_outlined, color: AppColors.nightMuted, size: 26)),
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
      color: warning ? AppColors.nightNotice : AppColors.nightCard,
      borderRadius: BorderRadius.circular(Radii.field),
      border: Border.all(color: warning ? AppColors.notice : AppColors.nightBorder)),
    child: Text(text, textAlign: TextAlign.center,
      style: TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.4, fontWeight: FontWeight.w600,
        color: warning ? AppColors.nightNoticeText : Colors.white)),
  ));
}
