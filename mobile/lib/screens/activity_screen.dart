import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/activity_seen.dart';
import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'community_screen.dart';
import 'ride_screen.dart';

/// Opens what an activity item is about: the ride, or the community's announcements. [communities] holds the rider's
/// communities as their list gives them, with the member count and description the item itself does not carry.
Future<void> openActivityItem(BuildContext context, ActivityItem item, [Map<String, Community> communities = const {}]) {
  final community = communities[item.community.id] ?? item.community;
  final navigator = Navigator.of(context, rootNavigator: true);
  final rideId = item.rideId;
  return navigator.push(MaterialPageRoute<void>(builder: (_) => rideId != null
      ? RideScreen(community: community, rideId: rideId)
      : CommunityScreen(community: community, showAnnouncements: true)));
}

/// One line of Community Activity as in design 04: the community's art and name, what happened, and how long ago.
class ActivityCard extends StatelessWidget {
  const ActivityCard({super.key, required this.item, required this.onTap});
  final ActivityItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ago = timeAgo(item.occurredAt);
    return OutlineCard(semanticLabel: '${item.community.name}, ${item.text}, $ago', onTap: onTap, child: Row(children: [
      Artwork(seed: item.community.id, width: 64, height: 64),
      const SizedBox(width: Space.lg),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(item.community.name, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          Text(ago, style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
        ]),
        const SizedBox(height: 2),
        Text(item.text, style: AppText.muted, maxLines: 2, overflow: TextOverflow.ellipsis),
      ])),
    ]));
  }
}

/// Everything that happened across the rider's communities, newest first (ADR-082), opened from Home's bell. Opening it
/// records on this phone that the rider has seen the newest item, which clears the bell's dot.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, this.communities = const {}});
  final Map<String, Community> communities;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  List<ActivityItem>? _items;
  String? _cursor;
  ApiException? _error;
  bool _loadingMore = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) { _started = true; _load(); }
  }

  Future<void> _load() async {
    final api = AuthScope.read(context).api;
    setState(() => _error = null);
    try {
      final page = await api.myActivity();
      if (!mounted) return;
      setState(() { _items = page.items; _cursor = page.nextCursor; });
      if (page.items.isNotEmpty) unawaited(_markSeen(api, page.items.first.occurredAt));
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  /// Clears the bell's dot for everything up to [newest]. The list never waits for it.
  Future<void> _markSeen(ApiClient api, DateTime newest) async {
    try {
      if (api.appAccountId == null) await api.bootstrap();
      await ActivitySeen(api.appAccountId!).markSeen(newest);
    } on ApiException {
      // The dot may show again; the list is unaffected.
    }
  }

  Future<void> _more() async {
    final cursor = _cursor;
    if (_loadingMore || cursor == null) return;
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _loadingMore = true);
    try {
      final page = await api.myActivity(after: cursor);
      if (!mounted) return;
      final shown = {for (final item in _items ?? const <ActivityItem>[]) item.id};
      setState(() { _items = [...?_items, ...page.items.where((item) => shown.add(item.id))]; _cursor = page.nextCursor; });
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(body: PageBody(onRefresh: _load, children: [
      ScreenTitle('Activity', onBack: () => Navigator.of(context).maybePop()),
      if (_error != null && items == null)
        InlineState(kind: StateKind.error, title: 'Activity could not be loaded', message: _error!.message, actionLabel: 'Retry', onAction: _load)
      else if (items == null)
        const InlineState(kind: StateKind.loading, title: 'Loading activity…')
      else if (items.isEmpty)
        const InlineState(icon: Icons.notifications_none_rounded, title: 'No activity yet',
          message: 'New rides and announcements in your communities will show up here.')
      else ...[
        Text('Rides and announcements from your communities.', style: AppText.muted),
        for (final item in items) ActivityCard(item: item, onTap: () => openActivityItem(context, item, widget.communities)),
        if (_cursor != null) OutlinedButton(onPressed: _loadingMore ? null : _more,
          child: Text(_loadingMore ? 'Loading…' : 'Show more activity')),
      ],
    ]));
  }
}
