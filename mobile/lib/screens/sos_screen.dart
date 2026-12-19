import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../live/location_sharing.dart';
import '../live/navigation.dart';
import '../live/sos.dart';
import '../theme.dart';
import '../widgets/common.dart';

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
/// "ride leader alerted" line, because nothing reports a Leader's acknowledgement. The rider who sent it can mark it
/// resolved with "I'm safe" (ADR-079); a ride Leader or Co-leader can resolve it too. Closing the screen leaves it active.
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
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Stop sending this SOS?'),
      content: const Text('This phone stops trying to send it. If an earlier try reached the server, the SOS may still be '
          'active until a ride Leader or Co-leader resolves it.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep trying')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Stop sending')),
      ]));
    if (confirmed == true) await _sos.stopSending();
  }

  /// The sender's "I'm safe": resolves their own SOS for everyone on the ride, after a confirmation.
  Future<void> _markSafe(String id) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text("Mark yourself safe?"),
      content: const Text('Your SOS is resolved for everyone on this ride, and riders no longer see it as active. '
          'You can send a new SOS from the ride screen at any time.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep SOS active')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text("I'm safe")),
      ]));
    if (confirmed == true) await _sos.resolve(id);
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

    if (unsent) {
      final retry = <Widget>[
        if ((sos.phase == SosPhase.waiting || sos.phase == SosPhase.refused) && sos.closed == null)
          _ActionButton(label: sos.phase == SosPhase.waiting ? 'Try now' : 'Try again', onPressed: sos.tryNow),
        if (sos.phase == SosPhase.waiting || sos.phase == SosPhase.refused)
          _ActionButton(label: 'Stop sending', quiet: true, onPressed: _stopSending),
        if (sos.phase == SosPhase.notSaved && sos.closed == null)
          _ActionButton(label: 'Try again', onPressed: () => unawaited(sos.activate())),
      ];
      (title, subtitle) = switch (sos.phase) {
        SosPhase.waiting => ('SOS not sent yet', sos.persistent
            ? 'It is saved on this phone and sent as soon as the server can be reached.'
            : 'It is sent as soon as the server can be reached. Keep this page open until then.'),
        SosPhase.refused => ('SOS not accepted', 'Automatic tries have stopped. ${sos.persistent ? 'The SOS is still saved on this phone.' : 'The SOS is still kept on this page.'}'),
        SosPhase.notSaved => ('SOS not sent', 'Nothing was sent.'),
        _ => ('Sending SOS…', 'Riders on this ride can see it once the server records it.'),
      };
      lines = [
        switch (sos.phase) {
          SosPhase.saving => const _Line(_Mark.working, 'Saving on this phone…'),
          SosPhase.waiting => _Line(_Mark.problem, 'Not sent yet', '${sos.problem ?? ''} '
              '${sos.closed == null ? 'Trying again every ${sos.interval.inSeconds} s' : 'Not trying while the ride is closed'}'
              '${sos.lastTry == null ? '' : ' · last try ${agoShort(sos.lastTry!)}'}', retry),
          SosPhase.refused => _Line(_Mark.problem, 'Not accepted', sos.problem, retry),
          SosPhase.notSaved => _Line(_Mark.problem, 'Not saved, so not sent', sos.problem, retry),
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
      final self = record != null && (sos.markedSafe.contains(record.id) ||
          (record.resolvedBy != null && record.resolvedBy == record.triggeredBy));
      subtitle = self ? 'You marked yourself safe. Riders on this ride no longer see your SOS as active.'
          : 'Your SOS was marked as resolved.';
      lines = [
        if (record != null) _Line(_Mark.done, 'Recorded by the server', 'at ${clockTime(record.triggeredAt)}'),
        _Line(_Mark.done, 'Resolved', record?.resolvedAt == null ? null : 'at ${clockTime(record!.resolvedAt!)}'),
      ];
    } else {
      title = 'SOS Activated';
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

    // Only the sender's own, recorded, still-active SOS can be cancelled from here.
    final safeId = !unsent && !resolved && record != null && record.relation != EmergencyRelation.recipient &&
        record.relation != EmergencyRelation.other ? record.id : null;

    final pulsing = !resolved && !MediaQuery.disableAnimationsOf(context) && (unsent || record != null);
    if (pulsing && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!pulsing && _pulse.isAnimating) {
      _pulse.stop();
    }
    final media = MediaQuery.of(context);
    final pulseSize = math.min(236.0, math.max(150.0, media.size.height * 0.21));

    return AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Scaffold(
      backgroundColor: const Color(0xFF0E0B0C),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -0.55), radius: 1.1, colors: resolved
            ? const [Color(0xFF16352A), Color(0xFF0E0B0C)]
            : const [Color(0xFF7A1414), Color(0xFF3A0B0D), Color(0xFF0E0B0C)])),
        child: SafeArea(child: Column(children: [
          Align(alignment: Alignment.topLeft, child: Padding(padding: const EdgeInsets.fromLTRB(Space.sm, Space.sm, 0, 0),
            child: IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, color: Colors.white, size: 30)))),
          Expanded(child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.xl + 4, 0, Space.xl + 4, Space.lg),
            child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Column(children: [
              SizedBox(height: media.size.height < 760 ? 0 : Space.sm),
              _Pulse(animation: _pulse, resolved: resolved, size: pulseSize),
              const SizedBox(height: Space.xl),
              Semantics(header: true, liveRegion: true, child: Text(title, textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Montserrat', fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white,
                  height: 1.15))),
              const SizedBox(height: Space.md + 2),
              Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 16,
                height: 1.5, color: Color(0xD9FFFFFF))),
              const SizedBox(height: Space.xl + 4),
              for (final line in lines) _CheckRow(line: line),
              if (sos.stopProblem != null) _Note(text: sos.stopProblem!, warning: true),
              if (sos.resolveProblem != null && !resolved) _Note(text: sos.resolveProblem!, warning: true),
              if (footnote != null) _Note(text: footnote, warning: true),
              if (sos.cleanupFailed && !unsent) const _Note(text: 'This phone could not clear the sent SOS from its storage. '
                  'It is cleared the next time the ride screen opens, without sending a second SOS.'),
            ]))),
          )),
          Padding(padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg), child: Center(child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460), child: Column(mainAxisSize: MainAxisSize.min, children: [
              // Design 12's "Cancel SOS": the sender marks themselves safe, which resolves the SOS for everyone.
              if (safeId != null) ...[
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  onPressed: sos.canResolve(safeId) ? () => _markSafe(safeId) : null,
                  icon: sos.resolving == safeId
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                      : const Icon(Icons.verified_user_outlined),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white, foregroundColor: const Color(0xFF7A1414), minimumSize: const Size.fromHeight(60),
                    disabledBackgroundColor: const Color(0x66FFFFFF), disabledForegroundColor: const Color(0xFF3A0B0D),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    textStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 19, fontWeight: FontWeight.w700)),
                  label: Text(sos.resolving == safeId ? 'Cancelling SOS…' : "I'm safe · Cancel SOS"))),
                const SizedBox(height: Space.md),
              ],
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF262B33), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(60),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFF3A414C))),
                  textStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 19, fontWeight: FontWeight.w700)),
                child: const Text('Close'))),
              const SizedBox(height: Space.md),
              // Riders are always told that this is not an emergency call.
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 1), child: Icon(Icons.call_outlined, color: Colors.white, size: 18)),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(
                  '${unsent ? 'Closing this screen does not stop the SOS.'
                      : resolved || record == null ? 'You can send a new SOS from the ride screen.'
                      : 'Your SOS stays active until you mark yourself safe or a ride Leader or Co-leader resolves it.'} '
                  'It is not an emergency call: for urgent help, call your local emergency number.',
                  style: const TextStyle(fontFamily: 'Montserrat', fontSize: 13, height: 1.4, color: Color(0xD9FFFFFF)))),
              ]),
            ]))),
          ),
        ])),
      ),
    ));
  }
}

/// The red disc with its rings. The rings breathe while the SOS is active, unless the system asks for less motion.
class _Pulse extends StatelessWidget {
  const _Pulse({required this.animation, required this.resolved, required this.size});
  final Animation<double> animation;
  final bool resolved;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = resolved ? const Color(0xFF22C55E) : const Color(0xFFEF3B3B);
    return ExcludeSemantics(child: SizedBox(width: size, height: size, child: AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(animation.value < 0.5 ? animation.value * 2 : (1 - animation.value) * 2);
        return Stack(alignment: Alignment.center, children: [
          Container(width: size * (0.94 + 0.06 * t), height: size * (0.94 + 0.06 * t), decoration: BoxDecoration(shape: BoxShape.circle,
            color: color.withValues(alpha: 0.10), border: Border.all(color: color.withValues(alpha: 0.45), width: 1.5))),
          Container(width: size * (0.70 + 0.04 * t), height: size * (0.70 + 0.04 * t), decoration: BoxDecoration(shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color.withValues(alpha: 0.42), color.withValues(alpha: 0.16)]))),
          Container(width: size * 0.5, height: size * 0.5, decoration: BoxDecoration(shape: BoxShape.circle, color: color,
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 30)]),
            child: Icon(resolved ? Icons.check_rounded : Icons.warning_amber_rounded, color: Colors.white, size: size * 0.24)),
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
      _Mark.done => Container(width: 34, height: 34, decoration: const BoxDecoration(color: Color(0xFF22C55E), shape: BoxShape.circle),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 22)),
      _Mark.working => Container(width: 34, height: 34, padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x66FFFFFF), width: 1.5)),
        child: const CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)),
      _Mark.problem => Container(width: 34, height: 34, decoration: const BoxDecoration(color: Color(0xFFF59E0B), shape: BoxShape.circle),
        child: const Icon(Icons.priority_high_rounded, color: Color(0xFF1F1300), size: 22)),
      _Mark.waiting => Container(width: 34, height: 34, decoration: BoxDecoration(shape: BoxShape.circle,
        border: Border.all(color: const Color(0x80FFFFFF), width: 2))),
    };
    final state = switch (line.mark) {
      _Mark.done => 'Done',
      _Mark.working => 'In progress',
      _Mark.problem => 'Needs attention',
      _Mark.waiting => 'Waiting',
    };
    final row = Semantics(container: true, label: '$state: ${line.title}${line.detail == null ? '' : '. ${line.detail}'}',
      excludeSemantics: true, child: Padding(padding: EdgeInsets.only(bottom: line.actions.isEmpty ? Space.lg + 2 : Space.md),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        mark,
        const SizedBox(width: Space.lg),
        Expanded(child: Padding(padding: const EdgeInsets.only(top: 5), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(line.title, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 19, fontWeight: FontWeight.w500, color: Colors.white,
            height: 1.25)),
          if (line.detail != null && line.detail!.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(
            line.detail!.trim(), style: const TextStyle(fontFamily: 'Montserrat', fontSize: 13.5, height: 1.4, color: Color(0xB3FFFFFF)))),
        ]))),
      ])));
    if (line.actions.isEmpty) return row;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      row,
      Padding(padding: const EdgeInsets.fromLTRB(50, 0, 0, Space.lg), child: Wrap(spacing: Space.sm, runSpacing: Space.sm,
        children: line.actions)),
    ]);
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.label, required this.onPressed, this.quiet = false, this.icon});
  final String label;
  final VoidCallback onPressed;
  final bool quiet;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      minimumSize: const Size(120, 48),
      side: BorderSide(color: quiet ? Colors.transparent : const Color(0x99FFFFFF)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontFamily: 'Montserrat', fontSize: 15, fontWeight: FontWeight.w700));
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
    style: TextStyle(fontFamily: 'Montserrat', fontSize: 13, height: 1.4, color: warning ? const Color(0xFFFCD34D) : const Color(0xB3FFFFFF))));
}
