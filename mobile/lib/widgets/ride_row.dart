import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'common.dart';
import 'road_sign.dart';

/// A ride in a list ("Next out", design pages 18 and 19): its date plate, title, time and status.
class RideRow extends StatelessWidget {
  const RideRow({super.key, required this.ride, required this.onTap});
  final Ride ride;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlineCard(onTap: onTap, semanticLabel: '${ride.title}, ${plateLabel(ride)}, ${rideWhen(ride.instant)}',
    child: Row(children: [
      RidePlate(ride: ride),
      const SizedBox(width: Space.md),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ride.title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        Text(rideWhen(ride.instant), style: AppText.muted),
        const SizedBox(height: Space.xs),
        RideStatusPill(ride: ride),
      ])),
      const Icon(Icons.chevron_right, color: AppColors.iconMuted),
    ]));
}

/// The ride's state as a chip: green while live, blue when planned, grey when finished.
class RideStatusPill extends StatelessWidget {
  const RideStatusPill({super.key, required this.ride});
  final Ride ride;

  @override
  Widget build(BuildContext context) => switch (ride.state) {
    RideState.active => StatusChip(label: ride.joined ? 'Live · Joined' : 'Live', tone: ChipTone.live, dot: true),
    RideState.draft => const StatusChip(label: 'Planned', tone: ChipTone.brand),
    RideState.completed => const StatusChip(label: 'Completed', tone: ChipTone.neutral),
  };
}
