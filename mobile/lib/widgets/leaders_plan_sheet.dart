import 'package:material_ui/material_ui.dart';

import '../screens/shell.dart';
import '../theme.dart';
import 'motion.dart';
import 'member_avatar.dart';

/// Design page 14: a Member who taps Create Ride or Plan learns why they cannot plan one, with two ways forward. Role
/// checks are unchanged: only Leaders and Co-leaders reach Create Ride. A rider in no community yet is told that instead.
Future<void> showLeadersPlanSheet(BuildContext context, {bool inCommunities = true}) {
  final shell = ShellScope.of(context);
  return showModalBottomSheet<void>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true, builder: (sheet) => SafeArea(child: SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Align(alignment: Alignment.centerLeft, child: Container(width: 56, height: 56, alignment: Alignment.center,
        decoration: BoxDecoration(color: context.colors.accentSoft, borderRadius: BorderRadius.circular(Radii.button)),
        child: const Crown(size: 28))),
      const SizedBox(height: Space.lg),
      Semantics(header: true, child: const Text('Leaders plan the rides.', style: AppText.section)),
      const SizedBox(height: Space.sm),
      Text(inCommunities
          ? 'You are a member in your communities, so you cannot plan a ride there yet. Ask a Leader, or start a community of your own.'
          : 'Rides are planned inside a community, and you are not in one yet. Join one from Groups, or start your own.',
        style: AppText.body),
      const SizedBox(height: Space.xl),
      FilledButton(onPressed: () {
        Navigator.of(sheet).pop();
        shell.select(AppTab.groups);
        shell.createCommunity?.call();
      }, child: const Text('Create a community')),
      const SizedBox(height: Space.md),
      OutlinedButton(onPressed: () {
        Navigator.of(sheet).pop();
        shell.select(AppTab.groups);
      }, child: const Text('Go to Groups')),
    ]),
  )));
}
