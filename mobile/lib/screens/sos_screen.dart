import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../live/location_sharing.dart';
import '../live/navigation.dart';
import '../live/sos.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/sheets.dart';

enum _Mark { done, working, problem, waiting }

class _Line {
  const _Line(this.mark, this.title, [this.detail, this.actions = const []]);
  final _Mark mark;
  final String title;
  final String? detail;

  /// Buttons that act on this line, such as trying again.
  final List<Widget> actions;
}

/// 12 · SOS Activated: what has really happened to this rider's SOS. Each line shows confirmed status only: whether
/// the server recorded it, how many riders' apps showed it, and whether a shared location was attached. There is no
/// "ride leader alerted" line, because nothing reports a Leader's acknowledgement. "Close" leaves the SOS active: only
/// a ride Leader or Co-leader can resolve it (decision D7).
class SosScreen extends StatefulWidget {
  const SosScreen({super.key, required this.sos, this.sharing});
  final SosController sos;

  /// The live ride screen's location sharing, so the rider can start sharing from here.
  final LocationSharing? sharing;

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  Timer? _tick;

  SosController get _sos => widget.sos;

  @override
  void initState() {
    super.initState();
    _sos.addListener(_changed);
    widget.sharing?.addListener(_changed);
    // Refreshes "12 s ago" style times.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => _changed());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sos.watch();
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    _sos.removeListener(_changed);
    widget.sharing?.removeListener(_changed);
    // Unwatching notifies the live screen, which must not rebuild while this route is being torn down.
    scheduleMicrotask(_sos.unwatch);
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _stopSending() async {
    final confirmed = await showConfirmSheet(context, title: 'Stop sending this SOS?',
      message: 'This phone stops trying to send it. If an earlier try reached the server, the SOS may still be active until a '
          'ride Leader or Co-leader resolves it.',
      extra: const EmergencyNote('This is not a call to emergency services. Call your local emergency number if you need them.'),
      confirmLabel: 'Stop sending', cancelLabel: 'Keep trying');
    if (confirmed) await _sos.stopSending();
  }

  @override
  Widget build(BuildContext context) {
    final sos = _sos;
    final sharing = widget.sharing;
    final unsent = sos.unsent;
    final record = sos.focused;
    final resolved = !unsent && sos.focusResolved;
    final noLocation = !unsent && !resolved && sos.loaded && record != null && record.location == null;

    final String title, subtitle;
    final List<_Line> lines;
    String? footnote;
    // Design page 50: an SOS that has not gone out says so plainly, with the way to try again at the foot of the screen.
    final notSent = unsent && const [SosPhase.waiting, SosPhase.refused, SosPhase.notSaved].contains(sos.phase);
    final retry = <Widget>[
      if ((sos.phase == SosPhase.waiting || sos.phase == SosPhase.refused) && sos.closed == null)
        FilledButton(onPressed: sos.tryNow, style: _white, child: Text(sos.phase == SosPhase.waiting ? 'Try now' : 'Try again')),
      if (sos.phase == SosPhase.notSaved && sos.closed == null)
        FilledButton(onPressed: () => unawaited(sos.activate()), style: _white, child: const Text('Try again')),
      if (sos.phase == SosPhase.waiting || sos.phase == SosPhase.refused)
        OutlinedButton(onPressed: _stopSending, style: _outline, child: const Text('Stop sending')),
    ];

    if (unsent) {
      (title, subtitle) = switch (sos.phase) {
        // "On its own" only while it really is trying again by itself.
        SosPhase.waiting => ('Not sent yet', '${sos.problem == null ? '' : '${sos.problem} '}'
            '${sos.closed == null ? 'Trying again on its own.' : 'Not trying while the ride is closed.'}'),
        SosPhase.refused => ('Not accepted', 'Automatic tries have stopped. ${sos.persistent ? 'The SOS is still saved on this phone.' : 'The SOS is still kept on this page.'}'),
        SosPhase.notSaved => ('Not sent', 'Nothing was sent.'),
        _ => ('Sending SOS…', 'Riders on this ride can see it once the server records it.'),
      };
      lines = [
        switch (sos.phase) {
          SosPhase.saving => const _Line(_Mark.working, 'Saving on this phone…'),
          SosPhase.waiting => _Line(_Mark.problem, sos.closed == null ? 'Trying again every ${sos.interval.inSeconds} s'
              : 'Not trying while the ride is closed', '${sos.persistent ? 'Saved on this phone' : 'Kept on this page until it is sent'}'
              '${sos.lastTry == null ? '' : ' · last try ${agoShort(sos.lastTry!)}'}'),
          SosPhase.refused => _Line(_Mark.problem, 'Not accepted by the server', sos.problem),
          SosPhase.notSaved => _Line(_Mark.problem, 'Not saved, so not sent', sos.problem),
          _ => const _Line(_Mark.working, 'Sending to the server…'),
        },
        const _Line(_Mark.waiting, 'Riders on this ride', 'They can see it once the server records it.'),
        _Line(_Mark.waiting, 'Your location', sharing?.active ?? false
            ? 'You are sharing your location, so the server attaches your last shared point.'
            : 'You are not sharing your location, so none will be attached.'),
      ];
      if (sos.closed != null && sos.phase != SosPhase.notSaved) {
        footnote = '${sos.closed} The saved SOS is not sent while the ride is closed here.';
      }
    } else if (record == null && !resolved) {
      title = 'No active SOS';
      subtitle = 'You have no SOS on this ride.';
      lines = const [];
    } else if (resolved) {
      title = 'SOS resolved';
      subtitle = 'A ride Leader or Co-leader marked your SOS as resolved.';
      lines = [
        if (record != null) _Line(_Mark.done, 'Recorded by the server', 'at ${clockTime(record.triggeredAt)}'),
        _Line(_Mark.done, 'Resolved', record?.resolvedAt == null ? null : 'at ${clockTime(record!.resolvedAt!)}'),
      ];
    } else {
      title = 'SOS is active';
      subtitle = 'The server recorded your SOS. Riders on this ride see it when Groupify is open on their phone.';
      final counts = sos.focusReceipts;
      final share = <Widget>[
        if (noLocation && sharing != null && !sharing.active && sos.closed == null &&
            (sharing.phase == SharingPhase.off || sharing.phase == SharingPhase.denied || sharing.phase == SharingPhase.failed))
          _ActionButton(label: 'Share my location', icon: Icons.my_location, onPressed: sharing.start),
      ];
      lines = [
        _Line(_Mark.done, 'Recorded by the server', 'at ${clockTime(record!.triggeredAt)}'),
        if (sos.closed != null) _Line(_Mark.waiting, "Riders' apps", 'Not checked. ${sos.closed}')
        else if (sos.focusReceiptsError != null) _Line(_Mark.problem, "Couldn't check riders' apps", sos.focusReceiptsError!.message)
        else if (counts == null) const _Line(_Mark.working, "Checking riders' apps…")
        else if (counts.intended == 0) const _Line(_Mark.problem, 'No other rider was on the ride',
            'Nobody else had joined this ride when you sent it, so no one was alerted in the app.')
        else if (counts.acknowledged == 0) _Line(_Mark.problem, "Not shown on any rider's app yet",
            '0 of ${counts.intended} riders\' apps · checked ${agoShort(sos.focusReceiptsAt!)}')
        else _Line(_Mark.done, 'Shown on ${counts.acknowledged} of ${counts.intended} riders\' apps',
            'Checked ${agoShort(sos.focusReceiptsAt!)} · this counts apps that showed it, not people who read it'),
        if (record.location != null) _Line(_Mark.done, 'Last shared location attached',
            '${accuracy(record.location!.accuracyM)} · from ${agoShort(record.location!.capturedAt)} · not live')
        else if (sos.closed != null) const _Line(_Mark.waiting, 'Location', 'Not checked.')
        else if (sos.statusError != null) _Line(_Mark.problem, "Couldn't check the location", sos.statusError!.message)
        else if (!sos.loaded) const _Line(_Mark.working, 'Checking the attached location…')
        else _Line(_Mark.problem, 'Location unavailable', switch (sharing?.phase) {
          SharingPhase.paused => 'None was attached when you sent it. Location sharing is paused until Groupify can reach its '
            'service again.',
          SharingPhase.starting || SharingPhase.waitingForFix || SharingPhase.sharing => 'None was attached when you sent it. You '
            'are sharing your location now, so riders who show rider positions can see where you are.',
          _ => 'No shared location was available when you sent it.',
        }, share),
      ];
      if (sharing != null && (sharing.phase == SharingPhase.denied || sharing.phase == SharingPhase.failed) && sharing.problem != null) {
        footnote = sharing.problem;
      }
    }

    final pulsing = !resolved && !notSent && !MediaQuery.disableAnimationsOf(context) && (unsent || record != null);
    if (pulsing && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!pulsing && _pulse.isAnimating) {
      _pulse.stop();
    }
    final media = MediaQuery.of(context);
    final pulseSize = math.min(236.0, math.max(150.0, media.size.height * 0.21));

    final closing = '${unsent ? 'Closing this screen does not stop the SOS.'
        : resolved || record == null ? 'You can send a new SOS from the ride screen.'
        : 'Your SOS stays active until a ride Leader or Co-leader resolves it.'} '
        'It is not an emergency call: for urgent help, call your local emergency number.';

    return AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Scaffold(
      backgroundColor: resolved ? AppColors.nightCard : notSent ? AppColors.sosDeep : AppColors.sosActive,
      body: SafeArea(child: Column(children: [
        Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, 0, 0),
          child: IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(),
            style: IconButton.styleFrom(backgroundColor: AppColors.shadow, fixedSize: const Size(44, 44)),
            icon: const Icon(Icons.close, color: Colors.white, size: 24)))),
        Expanded(child: CustomScrollView(slivers: [SliverPadding(
          padding: const EdgeInsets.fromLTRB(Space.lgPlus, 0, Space.lgPlus, Space.lg),
          sliver: SliverToBoxAdapter(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Column(children: [
            if (notSent) _NotSentDisc(size: pulseSize) else _Pulse(animation: _pulse, resolved: resolved, size: pulseSize),
            const SizedBox(height: Space.lg),
            Semantics(header: true, liveRegion: true, child: Text(title, textAlign: TextAlign.center,
              style: AppText.display.copyWith(color: Colors.white))),
            const SizedBox(height: Space.sm),
            Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(fontFamily: AppText.sans, fontSize: 14,
              height: 1.45, fontWeight: FontWeight.w600, color: Colors.white)),
            const SizedBox(height: Space.lg),
            if (notSent) ...[
              const _DoNotWait(),
              const SizedBox(height: Space.md),
              // Try now and Stop sending come straight after, so they are in view without scrolling.
              for (final button in retry) Padding(padding: const EdgeInsets.only(bottom: Space.sm),
                child: SizedBox(width: double.infinity, child: button)),
              if (retry.isNotEmpty) const SizedBox(height: Space.sm),
            ],
            if (lines.isNotEmpty) Container(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xs),
              decoration: BoxDecoration(color: resolved ? AppColors.nightRaised : notSent ? AppColors.night.withValues(alpha: 0.35)
                : AppColors.sosDeep, borderRadius: BorderRadius.circular(Radii.card)),
              child: Column(children: [for (final line in lines) _CheckRow(line: line)])),
            if (sos.stopProblem != null) _Note(text: sos.stopProblem!, warning: true),
            if (footnote != null) _Note(text: footnote, warning: true),
            if (sos.cleanupFailed && !unsent) const _Note(text: 'This phone could not clear the sent SOS from its storage. '
                'It is cleared the next time the ride screen opens, without sending a second SOS.'),
          ])))),
        ),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.sm, Space.lgPlus, Space.lg), child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460), child: Column(mainAxisSize: MainAxisSize.min, children: [
            // Riders are always told that this is not an emergency call.
            Text(closing, textAlign: TextAlign.center, style: const TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.4,
              fontWeight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: Space.md),
            SizedBox(width: double.infinity, child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(backgroundColor: AppColors.night, foregroundColor: Colors.white),
              child: const Text('Close'))),
          ]))),
        ),
      ])),
    ));
  }
}

/// "Try now": white with SOS-red text on the deep red screen (design page 50).
final _white = FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.lightDangerText,
  minimumSize: const Size.fromHeight(56), textStyle: AppText.button,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button)));

/// "Stop sending": outlined white.
final _outline = OutlinedButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size.fromHeight(56),
  textStyle: AppText.button, side: const BorderSide(color: Colors.white, width: 1.5),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button)));

/// An SOS that has not gone out: a dashed ring, still (design page 50).
class _NotSentDisc extends StatelessWidget {
  const _NotSentDisc({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: Container(width: size, height: size, alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.10)),
    child: CustomPaint(foregroundPainter: DashedBorder(color: Colors.white, radius: size * 0.27, width: 3, dash: 7, gap: 5),
      child: SizedBox(width: size * 0.54, height: size * 0.54,
        child: Icon(Icons.warning_amber_rounded, color: Colors.white, size: size * 0.24)))));
}

/// The white card: an SOS that has not gone out is no reason to wait for help.
class _DoNotWait extends StatelessWidget {
  const _DoNotWait();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(Space.lg),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.card)),
    child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExcludeSemantics(child: Icon(Icons.info_outline, color: AppColors.lightDangerText, size: 22)),
      SizedBox(width: Space.md),
      Expanded(child: Text('Do not wait for this. If you are in danger, call your local emergency number now.',
        style: TextStyle(fontFamily: AppText.sans, fontSize: 15, height: 1.4, fontWeight: FontWeight.w700,
          color: AppColors.lightDangerText))),
    ]));
}

/// The red disc with its rings. The rings breathe while the SOS is active, unless the system asks for less motion.
class _Pulse extends StatelessWidget {
  const _Pulse({required this.animation, required this.resolved, required this.size});
  final Animation<double> animation;
  final bool resolved;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(child: SizedBox(width: size, height: size, child: AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(animation.value < 0.5 ? animation.value * 2 : (1 - animation.value) * 2);
        final ring = resolved ? AppColors.liveSign : Colors.white;
        return Stack(alignment: Alignment.center, children: [
          Container(width: size * (0.94 + 0.06 * t), height: size * (0.94 + 0.06 * t),
            decoration: BoxDecoration(shape: BoxShape.circle, color: ring.withValues(alpha: 0.10))),
          Container(width: size * (0.72 + 0.04 * t), height: size * (0.72 + 0.04 * t),
            decoration: BoxDecoration(shape: BoxShape.circle, color: ring.withValues(alpha: 0.16))),
          Container(width: size * 0.48, height: size * 0.48, decoration: BoxDecoration(shape: BoxShape.circle,
            color: resolved ? AppColors.liveSign : Colors.white, boxShadow: const [BoxShadow(color: AppColors.shadow, blurRadius: 24)]),
            child: Icon(resolved ? Icons.check_rounded : Icons.warning_amber_rounded,
              color: resolved ? Colors.white : AppColors.sos, size: size * 0.24)),
        ]);
      },
    )));
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.line});
  final _Line line;

  @override
  Widget build(BuildContext context) {
    final mark = switch (line.mark) {
      _Mark.done => Container(width: 28, height: 28, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: const Icon(Icons.check_rounded, color: AppColors.sosActive, size: 18)),
      _Mark.working => Container(width: 28, height: 28, padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.onSosLine, width: 1.5)),
        child: const CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
      _Mark.problem => Container(width: 28, height: 28, decoration: const BoxDecoration(color: AppColors.notice, shape: BoxShape.circle),
        child: const Icon(Icons.priority_high_rounded, color: AppColors.night, size: 18)),
      _Mark.waiting => Container(width: 28, height: 28, decoration: BoxDecoration(shape: BoxShape.circle,
        border: Border.all(color: AppColors.onSosEdge, width: 2))),
    };
    final state = switch (line.mark) {
      _Mark.done => 'Done',
      _Mark.working => 'In progress',
      _Mark.problem => 'Needs attention',
      _Mark.waiting => 'Waiting',
    };
    final row = Semantics(container: true, label: '$state: ${line.title}${line.detail == null ? '' : '. ${line.detail}'}',
      excludeSemantics: true, child: Padding(padding: EdgeInsets.only(bottom: line.actions.isEmpty ? Space.lg : Space.md),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        mark,
        const SizedBox(width: Space.md),
        Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(line.title, style: const TextStyle(fontFamily: AppText.sans, fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white,
            height: 1.3)),
          if (line.detail != null && line.detail!.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(
            line.detail!.trim(), style: const TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.4, fontWeight: FontWeight.w500,
              color: Colors.white))),
        ]))),
      ])));
    if (line.actions.isEmpty) return row;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row,
      Padding(padding: const EdgeInsets.fromLTRB(40, 0, 0, Space.lg), child: Wrap(spacing: Space.sm, runSpacing: Space.sm,
        children: line.actions)),
    ]);
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.label, required this.onPressed, this.icon});
  final String label;
  final VoidCallback onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      minimumSize: const Size(120, 48),
      side: const BorderSide(color: Colors.white, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field)),
      textStyle: AppText.title);
    return icon == null
        ? OutlinedButton(onPressed: onPressed, style: style, child: Text(label))
        : OutlinedButton.icon(onPressed: onPressed, style: style, icon: Icon(icon, size: 20), label: Text(label));
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, this.warning = false});
  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: Space.md), child: Text(text,
    textAlign: TextAlign.center,
    style: TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.4, fontWeight: FontWeight.w600,
      color: warning ? AppColors.nightNoticeText : Colors.white)));
}
