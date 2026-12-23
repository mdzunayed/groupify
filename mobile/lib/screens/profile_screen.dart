import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/overview.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/member_avatar.dart';
import '../widgets/ride_art.dart';
import 'rides_screen.dart';
import 'saved_routes_screen.dart';
import 'settings_screen.dart';
import 'shell.dart';

/// 13 · Profile.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Profile? _profile;
  Uint8List? _photo;
  bool _profileLoaded = false;
  ApiException? _profileError;
  RiderOverview? _overview;
  bool _statsFailed = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) { _started = true; _load(); }
  }

  Future<void> _load() async {
    final api = AuthScope.read(context).api;
    setState(() { _profileError = null; _statsFailed = false; });
    await Future.wait([
      () async {
        try {
          await api.bootstrap();
          final profile = await api.profile();
          Uint8List? photo;
          if (profile != null) {
            try { photo = await api.profilePhoto(); } catch (_) { /* Initials stand in for a missing picture. */ }
          }
          if (mounted) setState(() { _profile = profile; _photo = photo; _profileLoaded = true; });
        } on ApiException catch (error) {
          if (mounted) setState(() => _profileError = error);
        }
      }(),
      () async {
        try {
          final overview = await loadOverview(api, statistics: true);
          if (mounted) setState(() => _overview = overview);
        } on ApiException {
          if (mounted) setState(() => _statsFailed = true);
        }
      }(),
    ]);
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final account = AuthScope.of(context).account;
    final profile = _profile;
    final name = profile?.displayName ?? account?.displayName ?? 'Rider';
    // As in the design, "Rider · Joined Jan 2024"; the rider type replaces "Rider" and the vehicle goes on its own line.
    final since = profile?.memberSince;
    final riderLine = '${profile == null ? 'Rider' : '${profile.riderType == RiderType.motorcycle ? 'Motorcycle' : 'Bicycle'} rider'}'
        '${since == null ? '' : ' · Joined ${monthYear(since)}'}';
    final vehicle = profile?.vehicleDescription;
    final overview = _overview;
    final rides = overview?.completedRides?.toString() ?? '—';
    // Distance comes from the location riders share on rides (ADR-077); with none recorded it stays "—", never 0.
    final measured = overview?.measuredRides ?? 0;
    final distance = measured > 0 && overview?.distanceMeters != null ? kmTotal(overview!.distanceMeters!) : '—';
    final completed = overview?.completedRides ?? 0;
    final groups = overview == null ? '—' : '${overview.communities.length}${overview.moreCommunities ? '+' : ''}';
    final shell = ShellScope.of(context);
    final seed = account?.accountId ?? name;
    final initials = memberInitials(profile?.displayName ?? account?.displayName);
    final patches = overview?.communities ?? const <Community>[];

    // Design page 42: the road art, the avatar over its edge, the stats card, the rider's patches and the menu.
    return RefreshIndicator(onRefresh: _load, child: ListView(padding: EdgeInsets.zero, physics: const AlwaysScrollableScrollPhysics(),
      children: [
        HeroHeader(seed: seed, height: 170, menu: RoundIcon(icon: Icons.settings_outlined, label: 'Settings',
          onPressed: _openSettings, translucent: true)),
        Padding(padding: const EdgeInsets.fromLTRB(Space.lgPlus, 0, Space.lgPlus, Space.xxl), child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // The avatar rises over the art's edge.
              SizedBox(width: 96, height: 56, child: OverflowBox(alignment: Alignment.bottomCenter, minHeight: 0, maxHeight: 96,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: context.colors.surface, shape: BoxShape.circle),
                  child: Semantics(image: true, label: _photo == null ? 'No profile picture' : 'Your profile picture', excludeSemantics: true,
                    child: CircleAvatar(radius: 44, backgroundColor: AppColors.avatars[stableHash(seed) % AppColors.avatars.length],
                      foregroundImage: _photo == null ? null : MemoryImage(_photo!),
                      child: initials == null ? const Icon(Icons.person, size: 44, color: Colors.white)
                          : Text(initials, style: const TextStyle(fontFamily: AppText.barlow, fontSize: 34, fontWeight: FontWeight.w700,
                              color: Colors.white))))))),
              const SizedBox(width: Space.md),
              Expanded(child: Padding(padding: const EdgeInsets.only(top: Space.md), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Semantics(header: true, child: Text(name, style: AppText.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
                  Text(!_profileLoaded && _profileError == null ? 'Loading your details…' : riderLine, style: context.type.muted),
                  if (vehicle != null) Text(vehicle, style: context.type.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]))),
            ]),
            const SizedBox(height: Space.lg),
            if (_profileError != null) ...[
              InlineState.forError(_profileError!, title: 'Rider details unavailable', onRetry: _load),
              const SizedBox(height: Space.lg),
            ],
            if (_profileLoaded && profile == null) ...[
              InlineState(icon: Icons.edit_outlined, title: 'Finish your rider details',
                message: 'Add your name and riding type.', actionLabel: 'Edit', onAction: _openSettings),
              const SizedBox(height: Space.lg),
            ],
            Container(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              decoration: BoxDecoration(color: context.colors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.card)),
              child: IntrinsicHeight(child: Row(children: [
                _Stat(value: rides, label: 'Rides'),
                VerticalDivider(width: 1, color: context.colors.border),
                _Stat(value: distance, unit: 'km', label: 'Distance'),
                VerticalDivider(width: 1, color: context.colors.border),
                _Stat(value: groups, label: 'Groups'),
              ]))),
            const SizedBox(height: Space.sm),
            Text(_statsFailed || (overview?.partial ?? false) ? 'Some numbers could not be loaded. They show “—” until they can.'
                : measured == 0 ? 'Distance counts the location you share on rides.'
                : measured < completed ? 'Distance counts the $measured of $completed rides where you shared your location.'
                : 'Distance counts the location you shared on your rides.',
              textAlign: TextAlign.center, style: context.type.caption),
            if (patches.isNotEmpty) ...[
              const SizedBox(height: Space.xl),
              const SubHeading('Your patches'),
              const SizedBox(height: Space.md),
              // One patch for each community the rider is in.
              Wrap(spacing: Space.md, runSpacing: Space.md, children: [
                for (final community in patches) ClubPatch(id: community.id, name: community.name, size: 56),
              ]),
            ],
            const SizedBox(height: Space.lg),
            MenuRow(icon: Icons.route_outlined, label: 'My Rides', onTap: () => shell.select(AppTab.rides, rides: RidesFilter.mine)),
            MenuRow(icon: Icons.people_outline, label: 'Joined Groups', onTap: () => shell.select(AppTab.groups)),
            MenuRow(icon: Icons.bookmark_border, label: 'Saved Routes',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SavedRoutesScreen()))),
            MenuRow(icon: Icons.settings_outlined, label: 'Settings', onTap: _openSettings),
            const MenuRow(icon: Icons.help_outline, label: 'Help & Support', detail: 'Coming soon'),
          ]))),
        ),
      ]));
  }
}

/// A Barlow figure, with its unit beside it when known. An unknown figure is "—" and reads as "not available".
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.unit});
  final String value;
  final String label;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final known = value != '—';
    return Expanded(child: Semantics(container: true, label: '$label: ${known ? '$value${unit == null ? '' : ' $unit'}' : 'not available'}',
      excludeSemantics: true, child: Column(children: [
        FittedBox(child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic, children: [
            Text(value, style: AppText.figure.copyWith(fontSize: 28)),
            if (known && unit != null) Text(' $unit', style: context.type.caption.copyWith(color: context.colors.text)),
          ])),
        Text(label, style: context.type.caption),
      ])));
  }
}
