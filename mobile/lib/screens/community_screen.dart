import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/member_avatar.dart';
import 'create_ride_screen.dart';
import 'invitations.dart';
import 'ride_screen.dart';

enum _CommunityTab { overview, members, announcements, rides, past }

/// 06 · Community Details. Opening it with a `rideId` goes straight on to that ride; with [showAnnouncements] it opens on
/// the Announcements tab, as from an announcement in the rider's activity.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, required this.community, this.rideId, this.startCreating = false, this.showAnnouncements = false});
  final Community community;
  final String? rideId;
  final bool startCreating;
  final bool showAnnouncements;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  late _CommunityTab _tab = widget.showAnnouncements ? _CommunityTab.announcements : _CommunityTab.overview;
  CommunityRole? _role;
  List<Ride>? _rides;
  String? _ridesCursor;
  ApiException? _ridesError;
  List<RideHistoryEntry>? _history;
  RideStatistics? _stats;
  ApiException? _historyError;
  bool _loadingMore = false;
  List<Member>? _members;
  String? _membersCursor;
  ApiException? _membersError;
  bool _loadingMembers = false;
  List<Announcement>? _announcements;
  String? _announcementsCursor;
  ApiException? _announcementsError;
  bool _loadingAnnouncements = false;
  late String? _description = widget.community.description;
  late CommunityVisibility? _visibility = widget.community.visibility;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
    if (widget.rideId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openRide(widget.rideId!));
    } else if (widget.startCreating && widget.community.role.canManage) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _createRide());
    }
  }

  Future<void> _load() async {
    final api = AuthScope.read(context).api;
    setState(() { _ridesError = null; _historyError = null; });
    await Future.wait([
      () async {
        try {
          final result = await api.rides(widget.community.id);
          if (mounted) setState(() { _role = result.role; _rides = result.rides.items; _ridesCursor = result.rides.nextCursor; });
        } on ApiException catch (error) {
          if (mounted) setState(() => _ridesError = error);
        }
      }(),
      () async {
        try {
          final history = await api.history(widget.community.id);
          final stats = await api.statistics(widget.community.id);
          if (mounted) setState(() { _history = history.items; _stats = stats; });
        } on ApiException catch (error) {
          if (mounted) setState(() => _historyError = error);
        }
      }(),
      _loadMembers(),
      _loadAnnouncements(),
    ]);
  }

  /// The newest announcements, or the next (older) page with [more].
  Future<void> _loadAnnouncements({bool more = false}) async {
    if (_loadingAnnouncements || (more && _announcementsCursor == null)) return;
    final api = AuthScope.read(context).api;
    setState(() { _loadingAnnouncements = true; _announcementsError = null; });
    try {
      final page = await api.announcements(widget.community.id, after: more ? _announcementsCursor : null);
      if (!mounted) return;
      final seen = more ? {for (final a in _announcements!) a.id} : const <String>{};
      setState(() {
        _announcements = [if (more) ..._announcements!, ...page.items.where((a) => !seen.contains(a.id))];
        _announcementsCursor = page.nextCursor;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _announcementsError = error);
    } finally {
      if (mounted) setState(() => _loadingAnnouncements = false);
    }
  }

  Future<void> _postAnnouncement() async {
    final posted = await showModalBottomSheet<Announcement>(context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => _AnnouncementSheet(communityId: widget.community.id));
    if (posted == null || !mounted) return;
    setState(() {
      _announcements = [posted, ...?_announcements?.where((a) => a.id != posted.id)];
      _tab = _CommunityTab.announcements;
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Announcement posted.')));
  }

  /// The first page of members, or the next one with [more].
  Future<void> _loadMembers({bool more = false}) async {
    if (_loadingMembers || (more && _membersCursor == null)) return;
    final api = AuthScope.read(context).api;
    setState(() { _loadingMembers = true; _membersError = null; });
    try {
      if (api.appAccountId == null) await api.bootstrap();
      final page = await api.members(widget.community.id, after: more ? _membersCursor : null);
      if (!mounted) return;
      final seen = more ? {for (final m in _members!) m.accountId} : const <String>{};
      setState(() {
        _members = [if (more) ..._members!, ...page.items.where((m) => !seen.contains(m.accountId))];
        _membersCursor = page.nextCursor;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _membersError = error);
    } finally {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  Future<void> _editDescription() async {
    final saved = await showModalBottomSheet<String?>(context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => _DescriptionSheet(communityId: widget.community.id, initial: _description ?? ''));
    if (saved == null || !mounted) return;
    setState(() => _description = saved.isEmpty ? null : saved);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(saved.isEmpty ? 'Description removed.' : 'Description saved.')));
  }

  /// A Leader opens the community to Discover or closes it again (ADR-083). Closing keeps every member.
  Future<void> _changeVisibility() async {
    final next = _visibility == CommunityVisibility.public ? CommunityVisibility.private : CommunityVisibility.public;
    final opening = next == CommunityVisibility.public;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(opening ? 'Make this community public?' : 'Make this community private?'),
      content: Text(opening
          ? 'Any rider on Groupify can find it on Discover and join as a Member. New members see its rides, announcements '
              'and members, and can join a live ride.'
          : 'It leaves Discover and nobody new can join it. Everyone who is a member now stays.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(opening ? 'Make public' : 'Make private')),
      ]));
    if (confirmed != true || !mounted) return;
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await api.setCommunityVisibility(widget.community.id, next);
      if (!mounted) return;
      setState(() => _visibility = saved);
      messenger.showSnackBar(SnackBar(content: Text(saved == CommunityVisibility.public
          ? 'Riders can now find and join ${widget.community.name}.' : '${widget.community.name} is private.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(error.kind == ApiFailure.forbidden
          ? 'Only the Leader can change who can join.' : error.message)));
    }
  }

  /// A member who is not the Leader leaves (ADR-085): off the community's live rides and out of going to planned ones.
  Future<void> _leave() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('Leave ${widget.community.name}?'),
      content: const Text('You leave any live ride of this community, stop sharing your location with it, and are no longer '
          'going to its planned rides. To come back you need an invite code, or the community must be public.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, true), style: TextButton.styleFrom(foregroundColor: AppColors.dangerText),
          child: const Text('Leave')),
      ]));
    if (confirmed != true || !mounted) return;
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await api.leaveCommunity(widget.community.id);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('You left ${widget.community.name}.')));
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(switch (error.kind) {
        ApiFailure.conflict => (_role ?? widget.community.role) == CommunityRole.leader
            ? 'A Leader cannot leave the community yet.'
            : 'Your SOS must be resolved before you leave.',
        ApiFailure.forbidden => 'You are no longer a member of this community.',
        _ => error.message,
      })));
    }
  }

  /// Whether this rider may remove [member]: a Leader removes Co-leaders and Members, a Co-leader removes Members.
  bool _canRemove(Member member, String? me) {
    final role = _role ?? widget.community.role;
    if (member.accountId == me) return false;
    return role == CommunityRole.leader ? member.role != CommunityRole.leader
        : role == CommunityRole.coLeader && member.role == CommunityRole.member;
  }

  Future<void> _remove(Member member) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('Remove ${member.name}?'),
      content: Text('${member.name} leaves any live ride of ${widget.community.name} and no longer sees its rides, announcements '
          'or members. They can come back with an invite code, or by Discover while the community is public.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, true), style: TextButton.styleFrom(foregroundColor: AppColors.dangerText),
          child: const Text('Remove')),
      ]));
    if (confirmed != true || !mounted) return;
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await api.removeMember(widget.community.id, member.accountId);
      if (!mounted) return;
      setState(() => _members = _members?.where((m) => m.accountId != member.accountId).toList());
      messenger.showSnackBar(SnackBar(content: Text('${member.name} was removed.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.kind == ApiFailure.notFound) setState(() => _members = _members?.where((m) => m.accountId != member.accountId).toList());
      messenger.showSnackBar(SnackBar(content: Text(switch (error.kind) {
        ApiFailure.conflict => '${member.name} has an open SOS. Resolve it first.',
        ApiFailure.forbidden => 'You cannot remove ${member.name}.',
        ApiFailure.notFound => '${member.name} is no longer a member.',
        _ => error.message,
      })));
    }
  }

  Future<void> _loadMore() async {
    if (_ridesCursor == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final result = await AuthScope.read(context).api.rides(widget.community.id, after: _ridesCursor);
      if (!mounted) return;
      final seen = {for (final r in _rides!) r.id};
      setState(() { _rides = [..._rides!, ...result.rides.items.where((r) => !seen.contains(r.id))]; _ridesCursor = result.rides.nextCursor; });
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Community get _community => Community(id: widget.community.id, name: widget.community.name, role: _role ?? widget.community.role,
    visibility: _visibility);

  Future<void> _openRide(String rideId) async {
    // Ride details are full screen (design 09 has no tab bar).
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => RideScreen(community: _community, rideId: rideId)));
    if (mounted) _load();
  }

  Future<void> _createRide() async {
    // Create Ride is full screen (design 08 has no tab bar).
    final created = await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<CreatedRide>(
      builder: (_) => CreateRideScreen(communities: [_community], initial: _community)));
    if (created != null && mounted) await _openRide(created.rideId);
  }

  @override
  Widget build(BuildContext context) {
    final role = _role ?? widget.community.role;
    final rides = _rides;
    final live = rides?.where((r) => r.state == RideState.active).toList() ?? <Ride>[];
    final planned = (rides?.where((r) => r.state == RideState.draft).toList() ?? <Ride>[])..sort((a, b) => a.instant.compareTo(b.instant));
    final upcoming = [...live, ...planned];

    return Scaffold(body: RefreshIndicator(onRefresh: _load, child: ListView(padding: EdgeInsets.zero, children: [
      HeroHeader(seed: widget.community.id, height: 200, onBack: () => Navigator.of(context).pop(), menu: PopupMenuButton<String>(
        tooltip: 'More',
        icon: const Icon(Icons.more_vert, color: AppColors.text),
        style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.85), minimumSize: const Size(48, 48)),
        onSelected: (value) => switch (value) {
          'plan' => _createRide(), 'announce' => _postAnnouncement(), 'describe' => _editDescription(),
          'visibility' => _changeVisibility(), 'invite' => showInviteSheet(context, _community), 'leave' => _leave(), _ => _load() },
        itemBuilder: (_) => [
          if (role.canManage) const PopupMenuItem(value: 'plan', child: Text('Plan a ride')),
          if (role.canManage) const PopupMenuItem(value: 'announce', child: Text('Post an announcement')),
          if (role.canManage) PopupMenuItem(value: 'describe', child: Text(_description == null ? 'Add a description' : 'Edit description')),
          // Only the Leader chooses who may join; the switch waits until the server has said which it is.
          if (role == CommunityRole.leader && _visibility != null) PopupMenuItem(value: 'visibility',
            child: Text(_visibility == CommunityVisibility.public ? 'Make private' : 'Make public')),
          if (role.canManage) const PopupMenuItem(value: 'invite', child: Text('Invite riders')),
          const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
          // A Leader cannot leave until leadership can be handed over (ADR-085).
          if (role != CommunityRole.leader) const PopupMenuItem(value: 'leave', child: Text('Leave community')),
        ],
      )),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xl), child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 92, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Transform.translate(offset: const Offset(0, -40), child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.xl + 5)),
              child: Artwork(seed: widget.community.id, width: 92, height: 92, radius: Radii.xl),
            )),
            const SizedBox(width: Space.lg),
            Expanded(child: Padding(padding: const EdgeInsets.only(top: Space.md), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text(widget.community.name, style: AppText.section.copyWith(fontSize: 24, fontWeight: FontWeight.w800),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(height: 2),
                Text(communitySubtitle(_visibility, widget.community.memberCount, role), style: AppText.muted),
              ]))),
          ])),
          Text(_description ?? (role.canManage
              ? 'You can plan rides here and start them when your group is ready.'
              : 'Rides your leaders plan show up here. Join a live ride to ride together.'), style: AppText.body.copyWith(color: AppColors.textMuted)),
          const SizedBox(height: Space.lg),
          Row(children: [
            Expanded(child: Semantics(label: 'You are a ${role.label} of this community', excludeSemantics: true, child: OutlinedButton.icon(
              onPressed: null, style: OutlinedButton.styleFrom(disabledForegroundColor: AppColors.text),
              icon: const Icon(Icons.check, color: AppColors.brand), label: const Text('Joined')))),
            const SizedBox(width: Space.lg),
            Expanded(child: role.canManage
                ? OutlinedButton.icon(onPressed: _createRide, icon: const Icon(Icons.add), label: const Text('Plan Ride'))
                : OutlinedButton.icon(onPressed: () => setState(() => _tab = _CommunityTab.past), icon: const Icon(Icons.history),
                    label: const Text('My Rides'))),
          ]),
          const SizedBox(height: Space.xl),
          ChipTabs<_CommunityTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab), options: [
            (_CommunityTab.overview, 'Overview'),
            (_CommunityTab.members, widget.community.memberCount == null ? 'Members' : 'Members (${widget.community.memberCount})'),
            (_CommunityTab.announcements, 'Announcements'),
            (_CommunityTab.rides, rides == null ? 'Rides' : 'Rides (${rides.length}${_ridesCursor != null ? '+' : ''})'),
            (_CommunityTab.past, 'Past'),
          ]),
          const Padding(padding: EdgeInsets.symmetric(vertical: Space.lg), child: Divider(height: 1, color: AppColors.border)),
          ...switch (_tab) {
            _CommunityTab.overview => _overview(upcoming, role),
            _CommunityTab.members => _memberList(),
            _CommunityTab.announcements => _announcementList(role),
            _CommunityTab.rides => _rideList(role),
            _CommunityTab.past => _past(),
          },
          const SizedBox(height: Space.xxl),
        ]),
      ))),
    ])));
  }

  List<Widget> _rideStates() => [
    if (_rides == null && _ridesError == null) const InlineState(kind: StateKind.loading, title: 'Loading rides…'),
    if (_ridesError != null && _rides == null)
      InlineState(kind: StateKind.error, title: 'Rides could not be loaded', message: _ridesError!.message, actionLabel: 'Retry', onAction: _load),
  ];

  List<Widget> _overview(List<Ride> upcoming, CommunityRole role) {
    final rides = _rides;
    final activity = <({Ride ride, String text, DateTime at, IconData icon})>[
      for (final ride in rides ?? const <Ride>[]) ...[
        (ride: ride, icon: Icons.campaign_outlined, at: ride.createdAt,
          text: ride.scheduledFor != null ? 'New ride planned for ${rideWhen(ride.scheduledFor!)}.' : 'New ride planned to start right away.'),
        if (ride.startedAt != null) (ride: ride, icon: Icons.play_circle_outline, at: ride.startedAt!, text: 'The ride started. Open it to join.'),
        if (ride.endedAt != null) (ride: ride, icon: Icons.flag_outlined, at: ride.endedAt!, text: 'The ride finished.'),
      ],
    ]..sort((a, b) => b.at.compareTo(a.at));

    final announcements = _announcements;
    return [
      SubHeading('Announcements', trailing: announcements?.isNotEmpty == true
          ? _ViewAll(onTap: () => setState(() => _tab = _CommunityTab.announcements)) : null),
      const SizedBox(height: Space.md),
      ..._announcementStates(),
      if (announcements != null && announcements.isNotEmpty) AnnouncementCard(announcement: announcements.first, preview: true,
        onTap: () => setState(() => _tab = _CommunityTab.announcements)),
      if (announcements != null && announcements.isEmpty) _noAnnouncements(role),
      const SizedBox(height: Space.xl),
      SubHeading('Up Next', trailing: upcoming.length > 1 ? _ViewAll(onTap: () => setState(() => _tab = _CommunityTab.rides)) : null),
      const SizedBox(height: Space.md),
      ..._rideStates(),
      if (upcoming.isNotEmpty) RideRow(ride: upcoming.first, onTap: () => _openRide(upcoming.first.id)),
      if (rides != null && upcoming.isEmpty) InlineState(icon: Icons.calendar_today_outlined, title: 'No rides planned',
        message: role.canManage ? 'Plan the next ride for your group.' : 'Your leaders have not planned a ride yet.',
        actionLabel: role.canManage ? 'Plan' : null, onAction: _createRide),
      const SizedBox(height: Space.xl),
      SubHeading('Ride Activity', trailing: activity.length > 3 ? _ViewAll(onTap: () => setState(() => _tab = _CommunityTab.rides)) : null),
      const SizedBox(height: Space.md),
      if (rides != null && activity.isEmpty) const InlineState(icon: Icons.campaign_outlined, title: 'Nothing yet',
        message: 'New, started and finished rides show up here.'),
      for (final item in activity.take(3)) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: OutlineCard(
        onTap: () => _openRide(item.ride.id),
        semanticLabel: '${item.ride.title}, ${shortDate(item.at)}, ${item.text}',
        padding: const EdgeInsets.all(Space.lg),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 48, height: 48, decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
            child: Icon(item.icon, color: AppColors.brand)),
          const SizedBox(width: Space.lg),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.ride.title, style: AppText.title),
            Text('${shortDate(item.at)} · ${timeAgo(item.at)}', style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
            const SizedBox(height: Space.xs),
            Text(item.text, style: AppText.muted.copyWith(color: AppColors.text)),
          ])),
        ]),
      )),
    ];
  }

  List<Widget> _announcementStates() => [
    if (_announcements == null && _announcementsError == null) const InlineState(kind: StateKind.loading, title: 'Loading announcements…'),
    if (_announcementsError != null && _announcements == null) InlineState(kind: StateKind.error, title: 'Announcements could not be loaded',
      message: _announcementsError!.message, actionLabel: 'Retry', onAction: _loadAnnouncements),
  ];

  Widget _noAnnouncements(CommunityRole role) => InlineState(icon: Icons.campaign_outlined, title: 'No announcements yet',
    message: role.canManage ? 'Post news for everyone in this community.' : 'News from your leaders shows up here.',
    actionLabel: role.canManage ? 'Post' : null, onAction: role.canManage ? _postAnnouncement : null);

  List<Widget> _announcementList(CommunityRole role) {
    final announcements = _announcements;
    return [
      if (role.canManage) Padding(padding: const EdgeInsets.only(bottom: Space.lg), child: FilledButton.icon(
        onPressed: _postAnnouncement, icon: const Icon(Icons.campaign_outlined), label: const Text('Post Announcement'))),
      ..._announcementStates(),
      if (announcements != null && announcements.isEmpty && !role.canManage) _noAnnouncements(role),
      for (final announcement in announcements ?? const <Announcement>[])
        Padding(padding: const EdgeInsets.only(bottom: Space.md), child: AnnouncementCard(announcement: announcement)),
      if (_announcementsError != null && announcements != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
        child: Text(_announcementsError!.message, style: AppText.muted.copyWith(color: AppColors.dangerText))),
      if (_announcementsCursor != null) OutlinedButton(
        onPressed: _loadingAnnouncements ? null : () => _loadAnnouncements(more: true),
        child: Text(_loadingAnnouncements ? 'Loading…' : 'Older announcements')),
      if (announcements != null && announcements.isNotEmpty) const Padding(padding: EdgeInsets.only(top: Space.md), child: Text(
        'Leaders and Co-leaders post announcements. Every member of this community can read them.', style: AppText.caption)),
    ];
  }

  List<Widget> _rideList(CommunityRole role) {
    final rides = _rides;
    return [
      ..._rideStates(),
      if (rides != null && rides.isEmpty) InlineState(icon: Icons.calendar_today_outlined, title: 'No rides yet',
        message: role.canManage ? 'Plan the first ride for your group.' : 'Your leaders have not planned a ride yet.'),
      for (final ride in rides ?? const <Ride>[]) Padding(padding: const EdgeInsets.only(bottom: Space.md),
        child: RideRow(ride: ride, onTap: () => _openRide(ride.id))),
      if (_ridesCursor != null) OutlinedButton(onPressed: _loadingMore ? null : _loadMore, child: Text(_loadingMore ? 'Loading…' : 'More rides')),
    ];
  }

  List<Widget> _memberList() {
    final members = _members;
    final me = AuthScope.read(context).api.appAccountId;
    return [
      if (members == null && _membersError == null) const InlineState(kind: StateKind.loading, title: 'Loading members…'),
      if (_membersError != null && members == null) InlineState(kind: StateKind.error, title: 'Members could not be loaded',
        message: _membersError!.message, actionLabel: 'Retry', onAction: _loadMembers),
      for (final member in members ?? const <Member>[])
        Row(children: [
          Expanded(child: MemberRow(communityId: widget.community.id, member: member, you: member.accountId == me)),
          if (_canRemove(member, me)) IconButton(tooltip: 'Remove ${member.name}', onPressed: () => _remove(member),
            icon: const Icon(Icons.person_remove_outlined, color: AppColors.iconMuted)),
        ]),
      if (_membersError != null && members != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
        child: Text(_membersError!.message, style: AppText.muted.copyWith(color: AppColors.dangerText))),
      if (_membersCursor != null) Padding(padding: const EdgeInsets.only(top: Space.md), child: OutlinedButton(
        onPressed: _loadingMembers ? null : () => _loadMembers(more: true),
        child: Text(_loadingMembers ? 'Loading…' : 'More members'))),
      if (members != null) Padding(padding: const EdgeInsets.only(top: Space.md), child: Text(
        'Names and pictures come from each rider\'s own profile and are shown only to members of this community.',
        style: AppText.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4))),
    ];
  }

  List<Widget> _past() {
    final history = _history;
    final stats = _stats;
    return [
      if (history == null && _historyError == null) const InlineState(kind: StateKind.loading, title: 'Loading your past rides…'),
      if (_historyError != null && history == null) InlineState(kind: StateKind.error, title: 'Past rides could not be loaded',
        message: _historyError!.message, actionLabel: 'Retry', onAction: _load),
      if (stats != null) OutlineCard(padding: const EdgeInsets.symmetric(vertical: Space.lg), child: IntrinsicHeight(child: Row(children: [
        _Stat(value: '${stats.completedRides}', label: stats.completedRides == 1 ? 'Ride' : 'Rides'),
        const VerticalDivider(width: 1, color: AppColors.border),
        _Stat(value: duration(stats.totalDurationSeconds), label: 'Riding time'),
      ]))),
      if (stats != null) const SizedBox(height: Space.lg),
      if (history != null && history.isEmpty) const InlineState(icon: Icons.history, title: 'No past rides yet',
        message: 'Rides you join here show up once they finish.'),
      for (final entry in history ?? const <RideHistoryEntry>[]) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: OutlineCard(
        onTap: () => _openRide(entry.ride.id),
        semanticLabel: 'Completed ${entry.ride.title}, ${rideWhen(entry.ride.endedAt!)}, ${duration(entry.durationSeconds)}'
            '${entry.distanceMeters == null ? '' : ', ${km(entry.distanceMeters! / 1000)}'}',
        child: Row(children: [
          Artwork(seed: entry.ride.id, ride: true, width: 64, height: 64),
          const SizedBox(width: Space.lg),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.ride.title, style: AppText.title),
            Text(rideWhen(entry.ride.endedAt!), style: AppText.muted),
            Text([duration(entry.durationSeconds), if (entry.distanceMeters != null) km(entry.distanceMeters! / 1000),
              '${entry.breakpointCount} ${entry.breakpointCount == 1 ? 'breakpoint' : 'breakpoints'}'].join(' · '),
              style: AppText.muted),
          ])),
          const Icon(Icons.chevron_right, color: AppColors.iconMuted),
        ]),
      )),
      if (history != null && history.isNotEmpty) const Text('Only rides you joined are listed here.', style: AppText.caption),
    ];
  }
}

class _ViewAll extends StatelessWidget {
  const _ViewAll({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(onPressed: onTap, child: const Text('View All'));
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(child: Column(children: [
    Text(value, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text)),
    Text(label, style: AppText.muted),
  ]));
}

class RideRow extends StatelessWidget {
  const RideRow({super.key, required this.ride, required this.onTap});
  final Ride ride;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlineCard(onTap: onTap, semanticLabel: '${ride.title}, ${rideWhen(ride.instant)}', child: Row(children: [
    Artwork(seed: ride.id, ride: true, width: 72, height: 72),
    const SizedBox(width: Space.lg),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(ride.title, style: AppText.title),
      Text(rideWhen(ride.instant), style: AppText.muted),
      const SizedBox(height: Space.xs),
      RideStatusPill(ride: ride),
    ])),
    const Icon(Icons.chevron_right, color: AppColors.iconMuted),
  ]));
}

class RideStatusPill extends StatelessWidget {
  const RideStatusPill({super.key, required this.ride});
  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg) = switch (ride.state) {
      RideState.active => (ride.joined ? 'Live · Joined' : 'Live', AppColors.successText, AppColors.successBackground),
      RideState.draft => ('Planned', AppColors.brand, AppColors.accentSoft),
      RideState.completed => ('Completed', AppColors.textMuted, AppColors.surfaceMuted),
    };
    return Container(padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(fontFamily: 'Montserrat', fontSize: 12, fontWeight: FontWeight.w700, color: fg)));
  }
}

/// One announcement: the design 06 card with the megaphone tile, title, date and author, and the text. A [preview] shows
/// the first three lines.
class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard({super.key, required this.announcement, this.preview = false, this.onTap});
  final Announcement announcement;
  final bool preview;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OutlineCard(
    onTap: onTap,
    semanticLabel: 'Announcement: ${announcement.title}, ${shortDate(announcement.createdAt)}, ${announcement.byline}. ${announcement.body}',
    padding: const EdgeInsets.all(Space.lg),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 48, height: 48, decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
        child: const Icon(Icons.campaign_outlined, color: AppColors.brand)),
      const SizedBox(width: Space.lg),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(announcement.title, style: AppText.title),
        Text('${shortDate(announcement.createdAt)} · ${announcement.byline}', style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
        const SizedBox(height: Space.xs),
        Text(announcement.body, style: AppText.muted.copyWith(color: AppColors.text),
          maxLines: preview ? 3 : null, overflow: preview ? TextOverflow.ellipsis : null),
      ])),
    ]),
  );
}

/// Writes an announcement. Pops with the posted announcement, or null when nothing was posted.
class _AnnouncementSheet extends StatefulWidget {
  const _AnnouncementSheet({required this.communityId});
  final String communityId;

  @override
  State<_AnnouncementSheet> createState() => _AnnouncementSheetState();
}

class _AnnouncementSheetState extends State<_AnnouncementSheet> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _posting = false;
  String? _error;

  /// Kept while the text stays the same, so trying again after a lost reply cannot post it twice.
  String? _key;

  static const titleMax = 80, bodyMax = 1000;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _changed(String _) => setState(() { _key = null; _error = null; });

  Future<void> _post() async {
    setState(() { _posting = true; _error = null; });
    _key ??= newRequestKey();
    try {
      final posted = await AuthScope.read(context).api.postAnnouncement(widget.communityId, requestKey: _key!,
        title: _title.text.trim(), body: _body.text.trim());
      if (mounted) Navigator.of(context).pop(posted);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _posting = false;
          _error = error.kind == ApiFailure.forbidden ? 'Only Leaders and Co-leaders can post announcements.' : error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _title.text.trim().characters.length, body = _body.text.trim().characters.length;
    final ready = title > 0 && title <= titleMax && body > 0 && body <= bodyMax && !_title.text.contains('\n');
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('New announcement', style: AppText.section)),
        const SizedBox(height: Space.xs),
        const Text('Every member of this community can read it.', style: AppText.muted),
        const SizedBox(height: Space.lg),
        TextField(controller: _title, autofocus: true, enabled: !_posting, maxLines: 1, textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next, onChanged: _changed,
          decoration: InputDecoration(labelText: 'Title', hintText: 'Hilltop Sunrise Ride', counterText: '$title / $titleMax')),
        const SizedBox(height: Space.md),
        TextField(controller: _body, enabled: !_posting, minLines: 4, maxLines: 8, textCapitalization: TextCapitalization.sentences,
          onChanged: _changed,
          decoration: InputDecoration(labelText: 'Announcement', hintText: 'Route, timing and meetup point', alignLabelWithHint: true,
            errorText: _error, counterText: '$body / $bodyMax')),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _posting || !ready ? null : _post, child: Text(_posting ? 'Posting…' : 'Post')),
      ])),
    );
  }
}

/// Writes the community description. Pops with the saved text, '' when it was cleared, or null when nothing was saved.
class _DescriptionSheet extends StatefulWidget {
  const _DescriptionSheet({required this.communityId, required this.initial});
  final String communityId;
  final String initial;

  @override
  State<_DescriptionSheet> createState() => _DescriptionSheetState();
}

class _DescriptionSheetState extends State<_DescriptionSheet> {
  late final _text = TextEditingController(text: widget.initial);
  bool _saving = false;
  String? _error;

  static const maxLength = 300;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() { _saving = true; _error = null; });
    try {
      final saved = await AuthScope.read(context).api.setCommunityDescription(widget.communityId, _text.text);
      if (mounted) Navigator.of(context).pop(saved ?? '');
    } on ApiException catch (error) {
      if (mounted) setState(() { _saving = false; _error = error.message; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final length = _text.text.trim().characters.length;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('Community description', style: AppText.section)),
        const SizedBox(height: Space.xs),
        const Text('Every member sees this under the community name.', style: AppText.muted),
        const SizedBox(height: Space.lg),
        TextField(controller: _text, autofocus: true, minLines: 3, maxLines: 6, enabled: !_saving,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: 'What is this community about?', errorText: _error,
            counterText: '$length / $maxLength')),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _saving || length > maxLength ? null : _save,
          child: Text(_saving ? 'Saving…' : length == 0 && widget.initial.isNotEmpty ? 'Remove description' : 'Save')),
      ]),
    );
  }
}

/// "Private community · 248 members" as in design 06. Where the visibility is not known, such as a community opened
/// from a ride or an activity item, only the count (or the rider's role) is shown rather than guessing.
String communitySubtitle(CommunityVisibility? visibility, int? memberCount, CommunityRole role) {
  final detail = memberCount == null ? role.label : members(memberCount);
  return switch (visibility) {
    CommunityVisibility.public => 'Public community · $detail',
    CommunityVisibility.private => 'Private community · $detail',
    null => detail,
  };
}
