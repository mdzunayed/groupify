import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'groups_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'rides_screen.dart';

enum AppTab { home, groups, rides, profile }

/// Lets any screen inside the shell switch tabs (e.g. Home → Rides, Profile → My Rides).
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required this.select, required super.child});
  final void Function(AppTab tab, {RidesFilter? rides}) select;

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

  void _select(AppTab tab, {RidesFilter? rides}) {
    setState(() {
      _tab = tab;
      if (rides != null) { _ridesFilter = rides; _ridesVersion++; }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ShellScope(select: _select, child: Scaffold(
      body: IndexedStack(index: _tab.index, children: [
        const HomeScreen(),
        const GroupsScreen(),
        RidesScreen(key: ValueKey(_ridesVersion), initialFilter: _ridesFilter),
        const ProfileScreen(),
      ]),
      bottomNavigationBar: GroupifyTabBar(current: _tab, onSelect: (tab) => _select(tab)),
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

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.border))),
      child: SafeArea(top: false, child: SizedBox(height: 68, child: Row(children: [
        for (final (tab, label, icon, _) in _items)
          Expanded(child: Semantics(selected: tab == current, button: true, label: label, excludeSemantics: true, child: InkWell(
            onTap: () => onSelect(tab),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 28, color: tab == current ? AppColors.brand : AppColors.textMuted),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontFamily: 'Montserrat', fontSize: 13, fontWeight: tab == current ? FontWeight.w700 : FontWeight.w600,
                color: tab == current ? AppColors.brand : AppColors.textMuted)),
            ]),
          ))),
      ]))),
    );
  }
}
