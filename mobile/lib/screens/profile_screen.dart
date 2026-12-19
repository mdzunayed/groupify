import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/overview.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'rides_screen.dart';
import 'help_screen.dart';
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

    return PageBody(onRefresh: _load, children: [
      ScreenTitle('Profile', actions: [HeaderIcon(icon: Icons.settings_outlined, label: 'Settings', onPressed: _openSettings)]),
      Column(children: [
        CircleAvatar(radius: 56, backgroundColor: AppColors.accentSoft,
          foregroundImage: _photo == null ? null : MemoryImage(_photo!),
          child: Text(name.isEmpty ? 'R' : name.characters.first.toUpperCase(),
            style: const TextStyle(fontFamily: 'Montserrat', fontSize: 44, fontWeight: FontWeight.w800, color: AppColors.brand))),
        const SizedBox(height: Space.md),
        Semantics(header: true, child: Text(name, style: AppText.name.copyWith(fontSize: 24), maxLines: 1, overflow: TextOverflow.ellipsis)),
        const SizedBox(height: Space.xs),
        Text(!_profileLoaded && _profileError == null ? 'Loading your details…' : riderLine, style: AppText.muted,
          textAlign: TextAlign.center),
        if (vehicle != null) Text(vehicle, style: AppText.muted, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
      if (_profileError != null) InlineState(kind: StateKind.error, title: 'Rider details unavailable', message: _profileError!.message,
        actionLabel: 'Retry', onAction: _load),
      if (_profileLoaded && profile == null) InlineState(icon: Icons.edit_outlined, title: 'Finish your rider details',
        message: 'Add your name and riding type.', actionLabel: 'Edit', onAction: _openSettings),
      OutlineCard(padding: const EdgeInsets.symmetric(vertical: Space.lg), child: IntrinsicHeight(child: Row(children: [
        _Stat(value: rides, label: 'Rides'),
        const VerticalDivider(width: 1, color: AppColors.border),
        _Stat(value: distance, label: 'km'),
        const VerticalDivider(width: 1, color: AppColors.border),
        _Stat(value: groups, label: 'Groups'),
      ]))),
      Text(_statsFailed ? 'Some numbers could not be loaded. They show “—” until they can.'
          : measured == 0 ? 'Distance counts the location you share on rides.'
          : measured < completed ? 'Distance counts the $measured of $completed rides where you shared your location.'
          : 'Distance counts the location you shared on your rides.',
        textAlign: TextAlign.center, style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
      Column(children: [
        MenuRow(icon: Icons.route_outlined, label: 'My Rides', onTap: () => shell.select(AppTab.rides, rides: RidesFilter.mine)),
        MenuRow(icon: Icons.people_outline, label: 'Joined Groups', onTap: () => shell.select(AppTab.groups)),
        MenuRow(icon: Icons.bookmark_border, label: 'Saved Routes',
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SavedRoutesScreen()))),
        MenuRow(icon: Icons.settings_outlined, label: 'Settings', onTap: _openSettings),
        MenuRow(icon: Icons.help_outline, label: 'Help & Support',
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HelpScreen()))),
      ]),
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(child: Semantics(label: '${value == '—' ? 'not available' : value} $label', excludeSemantics: true,
    child: Column(children: [
      Text(value, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text)),
      const SizedBox(height: 2),
      Text(label, style: AppText.muted),
    ])));
}
