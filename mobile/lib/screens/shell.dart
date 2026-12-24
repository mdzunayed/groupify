import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../live/push.dart';
import '../main.dart';
import '../theme.dart';
import 'groups_screen.dart';
import 'home_screen.dart';
import 'live_ride_screen.dart';
import 'ride_screen.dart';
import 'profile_screen.dart';
import 'rides_screen.dart';

enum AppTab { home, groups, rides, profile }

/// Lets any screen inside the shell switch tabs (e.g. Home → Rides, Profile → My Rides).
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required this.select, this.createCommunity, required super.child});
  final void Function(AppTab tab, {RidesFilter? rides}) select;

  /// Opens "Start a community" on Groups (from the Leaders-plan sheet, design page 14).
  final VoidCallback? createCommunity;

  static ShellScope of(BuildContext context) => context.getInheritedWidgetOfExactType<ShellScope>()!;

  @override
  bool updateShouldNotify(ShellScope oldWidget) => false;
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppTab _tab = AppTab.home;
  RidesFilter _ridesFilter = RidesFilter.upcoming;
  int _ridesVersion = 0;
  // Each tab keeps its own page stack, so pages such as Community details keep the tab bar (as in design 06).
  final _navigators = {for (final tab in AppTab.values) tab: GlobalKey<NavigatorState>()};
  final _createCommunity = ValueNotifier<int>(0);
  StreamSubscription<PushOpen>? _taps;
  bool _listening = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_listening) return;
    _listening = true;
    final push = AuthScope.read(context).push;
    if (push == null) return;
    _taps = push.opened.listen(_openFromNotification);
    final pending = push.takePending();
    if (pending != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openFromNotification(pending));
  }

  @override
  void dispose() {
    unawaited(_taps?.cancel());
    _createCommunity.dispose();
    super.dispose();
  }

  /// A tapped notification opens its ride (ADR-083): the live ride for an SOS or a message, Ride Details for a start.
  /// The ride opens only from the rider's own communities; anything else is ignored.
  Future<void> _openFromNotification(PushOpen open) async {
    final api = AuthScope.read(context).api;
    Community? community;
    try {
      String? after;
      for (var page = 0; page < 20 && community == null; page++) {
        final result = await api.communities(after: after);
        for (final item in result.items) {
          if (item.id.toLowerCase() == open.communityId) community = item;
        }
        after = result.nextCursor;
        if (after == null) break;
      }
    } on ApiException {
      return;
    }
    if (!mounted || community == null) return;
    final found = community;
    final route = open.kind == PushKind.rideStarted
        ? MaterialPageRoute<void>(builder: (_) => RideScreen(community: found, rideId: open.rideId))
        : MaterialPageRoute<void>(builder: (_) => LightOnly(child: LiveRideScreen(community: found, rideId: open.rideId,
            openSos: open.kind == PushKind.sos)));
    await Navigator.of(context, rootNavigator: true).push(route);
  }

  void _startCommunity() {
    _select(AppTab.groups);
    _navigators[AppTab.groups]!.currentState?.popUntil((route) => route.isFirst);
    _createCommunity.value++;
  }

  void _select(AppTab tab, {RidesFilter? rides}) {
    setState(() {
      if (tab == _tab && rides == null) _navigators[tab]!.currentState?.popUntil((route) => route.isFirst);
      _tab = tab;
      if (rides != null) {
        _ridesFilter = rides;
        _ridesVersion++;
        _navigators[AppTab.rides]!.currentState?.popUntil((route) => route.isFirst);
      }
    });
  }

  Widget _tabNavigator(AppTab tab, Widget root) => Navigator(
    key: _navigators[tab],
    onGenerateRoute: (settings) => MaterialPageRoute<void>(settings: settings, builder: (_) => root),
  );

  @override
  Widget build(BuildContext context) {
    return ShellScope(select: _select, createCommunity: _startCommunity, child: NavigatorPopHandler(
      onPopWithResult: (_) => _navigators[_tab]!.currentState?.maybePop(),
      child: Scaffold(
        body: IndexedStack(index: _tab.index, children: [
          _tabNavigator(AppTab.home, const HomeScreen()),
          _tabNavigator(AppTab.groups, GroupsScreen(createRequests: _createCommunity)),
          KeyedSubtree(key: ValueKey(_ridesVersion), child: _tabNavigator(AppTab.rides, RidesScreen(initialFilter: _ridesFilter))),
          _tabNavigator(AppTab.profile, const ProfileScreen()),
        ]),
        bottomNavigationBar: GroupifyTabBar(current: _tab, onSelect: (tab) => _select(tab)),
      ),
    ));
  }
}

class GroupifyTabBar extends StatelessWidget {
  const GroupifyTabBar({super.key, required this.current, required this.onSelect});
  final AppTab current;
  final ValueChanged<AppTab> onSelect;

  static const _items = [
    (AppTab.home, 'Home', Icons.home_outlined, Icons.home_outlined),
    (AppTab.groups, 'Groups', Icons.people_outline, Icons.people_outline),
    (AppTab.rides, 'Rides', Icons.route_outlined, Icons.route_outlined),
    (AppTab.profile, 'Profile', Icons.person_outline, Icons.person_outline),
  ];

  /// Design pages 10–12: a brand bar over the selected tab, brand icon and label; the others are muted.
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: context.colors.surface, border: Border(top: BorderSide(color: context.colors.border))),
      child: SafeArea(top: false, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 64), child: IntrinsicHeight(child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (tab, label, icon, _) in _items)
          Expanded(child: Semantics(selected: tab == current, button: true, label: label, excludeSemantics: true, child: InkWell(
            onTap: () => onSelect(tab),
            child: Column(children: [
              AnimatedContainer(duration: const Duration(milliseconds: 180), width: 28, height: 3,
                decoration: BoxDecoration(color: tab == current ? AppColors.brand : Colors.transparent,
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(3)))),
              const SizedBox(height: Space.sm),
              Icon(icon, size: 24, color: tab == current ? AppColors.brand : context.colors.textMuted),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, style: TextStyle(fontFamily: AppText.sans, fontSize: 12, fontWeight: FontWeight.w700,
                color: tab == current ? AppColors.brand : context.colors.textMuted)),
              const SizedBox(height: Space.sm),
            ]),
          ))),
      ])))),
    );
  }
}
