import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'member_avatar.dart';
import 'motion.dart';

/// Riders staggered on a road with the Leader at the front (design pages 23 and 46). It shows who is going or joined,
/// never where anyone is: the order is the list order, and screen readers hear the names and the count only.
class FormationStrip extends StatelessWidget {
  const FormationStrip({super.key, required this.communityId, required this.riders, this.leader, this.total});
  final String communityId;

  /// The riders to show, leaders first as the server lists them.
  final List<Member> riders;

  /// The ride's Leader (who planned it), shown at the front with the crown when they are among [riders].
  final Member? leader;

  /// Everyone going or joined, when the server counted riders it does not name.
  final int? total;

  static const _slots = 5;

  @override
  Widget build(BuildContext context) {
    final leaderId = leader?.accountId;
    final ordered = [
      ...riders.where((m) => m.accountId == leaderId),
      ...riders.where((m) => m.accountId != leaderId),
    ];
    final shown = ordered.take(_slots).toList();
    final count = total ?? riders.length;
    final more = count - shown.length;
    final names = shown.map((m) => m.name).join(', ');
    final label = 'Formation: $names${more > 0 ? ' and $more more' : ''}. Shows who is riding, not where they are.';

    // Front of the line on the right, staggered between the two lanes.
    const positions = [(0.86, 0), (0.70, 1), (0.55, 0), (0.39, 1), (0.24, 0)];
    return Semantics(label: label, container: true, excludeSemantics: true, child: ClipRRect(
      borderRadius: BorderRadius.circular(Radii.field),
      child: SizedBox(height: 96, child: LayoutBuilder(builder: (context, box) {
        const disc = 36.0;
        final width = box.maxWidth;
        // The crew rolls in once (page 76): each rider takes 420 ms, 60 ms after the one in front, the Leader first.
        final arrivals = shown.length + (more > 0 ? 1 : 0);
        final step = Motion.formationStep.inMilliseconds, gap = Motion.formationGap.inMilliseconds;
        final total = step + gap * (arrivals - 1);
        return PlayOnce(duration: Duration(milliseconds: total), builder: (context, t) {
          Widget place(int order, double fraction, int lane, Widget child) {
            final left = (width * fraction - disc / 2).clamp(4.0, width - disc - 4);
            final start = gap * order / total, end = (gap * order + step) / total;
            final arrived = Curves.easeOutCubic.transform(Interval(start, end).transform(t));
            // From just off the road's left edge to the rider's place.
            return Positioned(left: left - (left + disc) * (1 - arrived), top: lane == 0 ? 10 : 50, child: child);
          }
          return Stack(clipBehavior: Clip.none, children: [
            const Positioned.fill(child: CustomPaint(painter: _RoadPainter())),
            for (var i = 0; i < shown.length; i++)
              place(i, positions[i].$1, positions[i].$2, Stack(clipBehavior: Clip.none, children: [
                Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.night, width: 2)),
                  child: MemberAvatar(communityId: communityId, member: shown[i], radius: disc / 2 - 2)),
                if (shown[i].accountId == leaderId) const Positioned(right: -6, top: -9, child: Crown(size: 16)),
              ])),
            if (more > 0) place(shown.length, 0.08, 1, Container(width: disc, height: disc, alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.nightRaised, shape: BoxShape.circle, border: Border.all(color: AppColors.nightBorder)),
              child: FittedBox(child: Padding(padding: const EdgeInsets.all(4), child: Text('+$more',
                style: const TextStyle(fontFamily: AppText.barlow, fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)))))),
          ]);
        });
      })),
    ));
  }
}

/// The dark road with edge lines and a dashed amber centre line.
class _RoadPainter extends CustomPainter {
  const _RoadPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.nightCard);
    final edge = Paint()..color = AppColors.nightBorder..strokeWidth = 2;
    canvas.drawLine(const Offset(0, 4), Offset(size.width, 4), edge);
    canvas.drawLine(Offset(0, size.height - 4), Offset(size.width, size.height - 4), edge);
    final dash = Paint()..color = AppColors.crown..strokeWidth = 3;
    final y = size.height / 2;
    for (var x = 4.0; x < size.width; x += 30) {
      canvas.drawLine(Offset(x, y), Offset(x + 16, y), dash);
    }
  }

  @override
  bool shouldRepaint(_RoadPainter oldDelegate) => false;
}
