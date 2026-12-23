import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'motion.dart';

const _days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
const _longDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _longMonths = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];

/// Blue is planned, green is live, grey is finished (design page 49).
Color signColor(RideState state) => switch (state) {
  RideState.draft => AppColors.brand,
  RideState.active => AppColors.liveSign,
  RideState.completed => AppColors.finished,
};

String signWord(RideState state) => switch (state) {
  RideState.draft => 'Planned',
  RideState.active => 'Live',
  RideState.completed => 'Completed',
};

/// The day a plate shows: when a finished ride started, else when the ride is planned. Null for a planned ride that
/// starts when the group is ready.
DateTime? plateDate(Ride ride) => switch (ride.state) {
  RideState.active => null,
  RideState.completed => ride.startedAt ?? ride.instant,
  RideState.draft => ride.scheduledFor,
};

/// What a plate says to screen readers: "Planned, Sunday 24 January", "Live now", "Completed, Sunday 17 January".
String plateLabel(Ride ride) {
  final date = plateDate(ride);
  if (ride.state == RideState.active) return 'Live now';
  if (date == null) return '${signWord(ride.state)}, starts when the group is ready';
  return '${signWord(ride.state)}, ${_longDays[date.weekday - 1]} ${date.day} ${_longMonths[date.month - 1]}';
}

/// A rounded road-sign panel with a white inset line.
class _SignPanel extends StatelessWidget {
  const _SignPanel({required this.color, required this.child, this.inset = 3, this.radius = Radii.sign, this.padding = EdgeInsets.zero});
  final Color color;
  final Widget child;
  final double inset, radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
    child: Padding(padding: EdgeInsets.all(inset), child: DecoratedBox(
      decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 1.4), borderRadius: BorderRadius.circular(radius - inset * 0.6)),
      child: Padding(padding: padding, child: child))),
  );
}

/// A ride's date plate, which reads like a road sign so a ride can be found by its shape (design pages 46 and 49): the
/// day, date and month for a planned or finished ride, "NOW LIVE" for a live one, and "WHEN READY" for a planned ride
/// without a start time. It always carries the date or the word.
class RidePlate extends StatelessWidget {
  const RidePlate({super.key, required this.ride, this.size = 56, this.listIndex});
  final Ride ride;

  /// The card's place in a list, from 0: the plate flips up the first time it appears there, in the first five cards
  /// only (page 76). Null outside a list.
  final int? listIndex;

  /// The plate's width; its height is 8/7 of it.
  final double size;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3).scale(1);
    final width = size * scale, height = size * 8 / 7 * scale;
    final date = plateDate(ride);
    final (top, middle, bottom) = switch (ride.state) {
      RideState.active => ('NOW', 'LIVE', null),
      _ when date == null => ('WHEN', 'READY', null),
      _ => (_days[date.weekday - 1], '${date.day}', _months[date.month - 1]),
    };
    const small = TextStyle(fontFamily: AppText.barlow, fontSize: 12, height: 1, fontWeight: FontWeight.w700, color: Colors.white);
    final big = TextStyle(fontFamily: AppText.barlow, fontSize: middle.length > 2 ? 20 : 28, height: 1, fontWeight: FontWeight.w700,
      color: Colors.white);
    final index = listIndex;
    final plate = Semantics(label: plateLabel(ride), image: true, excludeSemantics: true, child: SizedBox(width: width, height: height,
      child: _SignPanel(color: signColor(ride.state), inset: 3 * scale, child: Center(child: FittedBox(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(top, style: small),
          const SizedBox(height: 2),
          Text(middle, style: big),
          if (bottom != null) ...[const SizedBox(height: 2), Text(bottom, style: small)],
        ])))))));
    return index == null ? plate : PlateFlip(id: ride.id, index: index, child: plate);
  }
}

/// The small sign beside a ride ("Planned", "LIVE", "Completed"). The word is always there, so colour is never the only cue.
class RideSign extends StatelessWidget {
  const RideSign({super.key, required this.state, this.label});
  final RideState state;

  /// Replaces the word, such as "Live · Joined".
  final String? label;

  @override
  Widget build(BuildContext context) {
    final text = label ?? (state == RideState.active ? 'LIVE' : signWord(state));
    return Semantics(label: label ?? signWord(state), excludeSemantics: true, child: _SignPanel(
      color: signColor(state), inset: 2, radius: 6,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(text, maxLines: 1, style: const TextStyle(fontFamily: AppText.sans, fontSize: 12, height: 1.25,
        fontWeight: FontWeight.w700, color: Colors.white))));
  }
}

enum ChipTone { live, brand, neutral, notice, danger }

/// A status label such as "In Progress", "Joined", "Leader" or "Last seen 6 min" (design page 49). It is text, not a button.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, this.tone = ChipTone.brand, this.icon, this.dot = false, this.semanticLabel,
    this.breathe = false});
  final String label;
  final ChipTone tone;
  final IconData? icon;

  /// A small dot before the label: green for live, grey for last seen.
  final bool dot;
  final String? semanticLabel;

  /// Whether the dot breathes every 2.4 s (page 76): only for a ride that is live right now. The label says it anyway.
  final bool breathe;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, dotColor) = switch (tone) {
      ChipTone.live => (context.colors.successBackground, context.colors.successText, AppColors.live),
      ChipTone.brand => (context.colors.accentSoft, context.colors.brandText, AppColors.brand),
      ChipTone.neutral => (context.colors.surfaceMuted, context.colors.textMuted, context.colors.iconMuted),
      ChipTone.notice => (context.colors.noticeBackground, context.colors.noticeText, AppColors.notice),
      ChipTone.danger => (context.colors.dangerBackground, context.colors.dangerText, AppColors.sos),
    };
    return Semantics(container: true, label: semanticLabel ?? label, excludeSemantics: true, child: Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm + 2, vertical: Space.xs),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot) ...[
          Pulse(period: Motion.livePeriod, color: dotColor, active: breathe, spread: 1.2,
            child: Container(width: 7, height: 7, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle))),
          const SizedBox(width: 6),
        ],
        if (icon != null) ...[Icon(icon, size: 14, color: foreground), const SizedBox(width: 4)],
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: AppText.sans, fontSize: 12, height: 1.25, fontWeight: FontWeight.w700, color: foreground))),
      ]),
    ));
  }
}
