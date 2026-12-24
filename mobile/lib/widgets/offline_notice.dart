import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Says that a ride and its route come from the copy kept on this phone, because Groupify could not be reached, and how
/// old the copy is (ADR-081).
class OfflineCopyNotice extends StatelessWidget {
  const OfflineCopyNotice({super.key, required this.savedAt, this.onRetry, this.now});
  final DateTime savedAt;
  final VoidCallback? onRetry;

  /// The current time, for tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final today = now ?? DateTime.now();
    final sameDay = savedAt.year == today.year && savedAt.month == today.month && savedAt.day == today.day;
    final when = sameDay ? clockTime(savedAt) : '${clockTime(savedAt)} on ${shortDate(savedAt)}';
    return InlineState(icon: Icons.cloud_off_outlined, title: 'Offline: saved on this phone',
      message: 'Groupify could not be reached, so this is the ride and route as they were at $when. '
        'Joining, leaving and other changes wait until you are back online.',
      actionLabel: onRetry == null ? null : 'Try again', onAction: onRetry);
  }
}
