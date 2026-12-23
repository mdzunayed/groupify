import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'common.dart';
import 'road_sign.dart';

/// The line under a ride's name in lists: "7:00 AM · 18 going", "You and 2 others joined" or "31 joined". Counts come from
/// the server; with none, it says when the ride is.
String rideLine(Ride ride) {
  final joined = joinedText(ride);
  return switch (ride.state) {
    RideState.active => joined ?? 'Live now',
    RideState.draft => ride.scheduledFor == null
        ? joined ?? 'Starts when the group is ready'
        : [clockTime(ride.scheduledFor!), ?joined].join(' · '),
    RideState.completed => joined ?? shortDate(ride.endedAt ?? ride.instant),
  };
}

/// A ride in a list ("Next out", design page 18): the date plate, the name, its line and the sign.
class RideRow extends StatelessWidget {
  const RideRow({super.key, required this.ride, required this.onTap, this.divider = true, this.index});
  final Ride ride;

  /// The row's place in its list, from 0, so its plate can flip up the first time (page 76).
  final int? index;
  final VoidCallback onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) => Semantics(container: true, button: true, excludeSemantics: true,
    label: '${ride.title}, ${plateLabel(ride)}, ${rideLine(ride)}',
    child: InkWell(onTap: onTap, child: Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      decoration: BoxDecoration(border: divider ? Border(bottom: BorderSide(color: context.colors.border)) : null),
      child: Row(children: [
        RidePlate(ride: ride, size: 48, listIndex: index),
        const SizedBox(width: Space.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(ride.title, style: AppText.section.copyWith(fontSize: 20, height: 1.1), maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          Text(rideLine(ride), style: context.type.muted.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
        ])),
        const SizedBox(width: Space.sm),
        RideStatusPill(ride: ride),
      ]),
    )));
}

/// The ride's state as a road sign: green "LIVE", blue "Planned", grey "Completed".
class RideStatusPill extends StatelessWidget {
  const RideStatusPill({super.key, required this.ride});
  final Ride ride;

  @override
  Widget build(BuildContext context) => RideSign(state: ride.state);
}
