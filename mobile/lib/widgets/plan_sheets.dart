import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'common.dart';
import 'motion.dart';
import 'ride_art.dart';
import 'sheets.dart';

/// Design page 27: "Who is riding?". Lists only the communities the rider leads, as before. Resolves to the chosen one,
/// or null when the sheet is closed.
Future<Community?> showCommunityChoice(BuildContext context, {required List<Community> communities, required Community current}) =>
  showModalBottomSheet<Community>(context: context, isScrollControlled: true, useSafeArea: true,
    sheetAnimationStyle: Motion.sheetFor(context),
    builder: (_) => CommunityChoiceSheet(communities: communities, current: current));

class CommunityChoiceSheet extends StatefulWidget {
  const CommunityChoiceSheet({super.key, required this.communities, required this.current});
  final List<Community> communities;
  final Community current;

  @override
  State<CommunityChoiceSheet> createState() => _CommunityChoiceSheetState();
}

class _CommunityChoiceSheetState extends State<CommunityChoiceSheet> {
  late Community _picked = widget.current;

  @override
  Widget build(BuildContext context) => SheetBody(children: [
    const SizedBox(height: Space.sm),
    const SheetTitle('Who is riding?'),
    const SizedBox(height: Space.sm),
    Text('You can plan rides where you are a Leader or Co-leader.', style: AppText.body.copyWith(color: context.colors.textMuted)),
    const SizedBox(height: Space.lg),
    for (final community in widget.communities) Padding(padding: const EdgeInsets.only(bottom: Space.md),
      child: _ChoiceCard(community: community, selected: community.id == _picked.id,
        onTap: () => setState(() => _picked = community))),
    const SizedBox(height: Space.xs),
    FilledButton(onPressed: () => Navigator.of(context).pop(_picked), child: Text('Choose ${_picked.name}',
      maxLines: 1, overflow: TextOverflow.ellipsis)),
  ]);
}

/// A community as a radio card: its patch, its name, the rider's role and the choice mark.
class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.community, required this.selected, required this.onTap});
  final Community community;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(inMutuallyExclusiveGroup: true, checked: selected, button: true, excludeSemantics: true,
      label: '${community.name}, ${community.role.label}',
      child: Material(
        color: selected ? c.accentSoft : c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button),
          side: BorderSide(color: selected ? AppColors.brand : c.border, width: selected ? 2 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(Space.md), child: Row(children: [
          ClubPatch(id: community.id, size: 44),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(community.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: AppText.section.copyWith(fontSize: 22, height: 1.1, color: c.text)),
            Text(community.role.label, style: context.type.caption),
          ])),
          const SizedBox(width: Space.sm),
          Container(width: 26, height: 26, decoration: BoxDecoration(shape: BoxShape.circle,
              color: selected ? AppColors.brand : null, border: selected ? null : Border.all(color: c.iconMuted, width: 2)),
            child: selected ? const Icon(Icons.check, size: 16, color: Colors.white) : null),
        ]))),
      ));
  }
}

/// What the date sheet decided: a time, or "when the group is ready".
class RollOut {
  const RollOut.at(DateTime this.at) : ready = false;
  const RollOut.ready() : at = null, ready = true;
  final DateTime? at;
  final bool ready;
}

/// Design page 28: "When do you roll out?". A week of days drawn like the road sign the date becomes, the time in
/// 15-minute steps, and the system date picker for days past the strip. Keeps the "When the group is ready" choice and
/// the limits the form had: from today to a year ahead, never a time that has passed.
Future<RollOut?> showRollOut(BuildContext context, {DateTime? initial}) =>
  showModalBottomSheet<RollOut>(context: context, isScrollControlled: true, useSafeArea: true,
    sheetAnimationStyle: Motion.sheetFor(context), builder: (_) => RollOutSheet(initial: initial));

class RollOutSheet extends StatefulWidget {
  const RollOutSheet({super.key, this.initial, this.now});
  final DateTime? initial;

  /// The current time; tests pass a fixed one.
  final DateTime? now;

  @override
  State<RollOutSheet> createState() => _RollOutSheetState();
}

const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];
const _dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _dayShort = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

class _RollOutSheetState extends State<RollOutSheet> {
  static const step = 15;
  static const lastMinute = 24 * 60 - step;

  late final DateTime _now = widget.now ?? DateTime.now();
  late final DateTime _first = DateTime(_now.year, _now.month, _now.day);
  late final DateTime _last = _first.add(const Duration(days: 365));
  late DateTime _day;
  late int _minutes;
  late DateTime _week;

  static DateTime _monday(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

  @override
  void initState() {
    super.initState();
    final start = widget.initial ?? DateTime(_now.year, _now.month, _now.day + 1, 7);
    final day = DateTime(start.year, start.month, start.day);
    _day = day.isBefore(_first) ? _first : day.isAfter(_last) ? _last : day;
    _minutes = start.hour * 60 + start.minute;
    _week = _monday(_day);
  }

  DateTime get _at => DateTime(_day.year, _day.month, _day.day, _minutes ~/ 60, _minutes % 60);
  bool get _future => _at.isAfter(_now.add(const Duration(minutes: 1)));
  bool _allowed(DateTime day) => !day.isBefore(_first) && !day.isAfter(_last);

  void _pick(DateTime day) => setState(() { _day = day; _week = _monday(day); });

  Future<void> _another() async {
    final date = await showDatePicker(context: context, firstDate: _first, lastDate: _last, initialDate: _day);
    if (date != null && mounted) _pick(DateTime(date.year, date.month, date.day));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final days = [for (var i = 0; i < 7; i++) DateTime(_week.year, _week.month, _week.day + i)];
    final shown = days.any((d) => d == _day) ? _day : days.first;
    final previous = days.first.isAfter(_first);
    final next = !days.last.isAfter(_last) && DateTime(days.last.year, days.last.month, days.last.day + 1).isBefore(_last);
    final time = clockTime(_at);
    return SheetBody(children: [
      const SizedBox(height: Space.sm),
      const SheetTitle('When do you roll out?'),
      const SizedBox(height: Space.lg),
      Row(children: [
        _Round(icon: Icons.arrow_back, label: 'Previous week',
          onPressed: previous ? () => setState(() => _week = DateTime(_week.year, _week.month, _week.day - 7)) : null),
        Expanded(child: Semantics(liveRegion: true, child: Text('${_monthNames[shown.month - 1]} ${shown.year}',
          textAlign: TextAlign.center, style: AppText.section.copyWith(fontSize: 22, color: c.text)))),
        _Round(icon: Icons.arrow_forward, label: 'Next week',
          onPressed: next ? () => setState(() => _week = DateTime(_week.year, _week.month, _week.day + 7)) : null),
      ]),
      const SizedBox(height: Space.md),
      Row(children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: Space.xs),
          Expanded(child: _DayCell(day: days[i], selected: days[i] == _day,
            onTap: _allowed(days[i]) ? () => _pick(days[i]) : null)),
        ],
      ]),
      const SizedBox(height: Space.md),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
        decoration: BoxDecoration(color: c.surfaceMuted, borderRadius: BorderRadius.circular(Radii.card)),
        child: Row(children: [
          _Round(icon: Icons.remove, label: '$step minutes earlier', raised: true,
            onPressed: _minutes - step < 0 ? null : () => setState(() => _minutes -= step)),
          Expanded(child: Semantics(liveRegion: true, label: '$time, local time', excludeSemantics: true, child: Column(children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(time, style: AppText.display.copyWith(fontSize: 40, color: c.text))),
            Text('Local time', style: context.type.caption),
          ]))),
          _Round(icon: Icons.add, label: '$step minutes later', raised: true,
            onPressed: _minutes + step > lastMinute ? null : () => setState(() => _minutes += step)),
        ])),
      if (!_future) Padding(padding: const EdgeInsets.only(top: Space.sm),
        child: Text('That time has passed. Choose a later one.', style: context.type.caption.copyWith(color: c.dangerText))),
      const SizedBox(height: Space.lg),
      FilledButton(onPressed: _future ? () => Navigator.of(context).pop(RollOut.at(_at)) : null,
        child: FittedBox(fit: BoxFit.scaleDown, child: Text('Set ${rideWhen(_at)}'))),
      const SizedBox(height: Space.xs),
      TextButton(onPressed: _another, style: TextButton.styleFrom(foregroundColor: c.brandText, minimumSize: const Size.fromHeight(48)),
        child: const Text('Pick another date')),
      const SizedBox(height: Space.sm),
      TextButton.icon(onPressed: () => Navigator.of(context).pop(const RollOut.ready()), style: GButtons.quiet(context),
        icon: const Icon(Icons.bolt_outlined), label: const Text('When the group is ready')),
      const SizedBox(height: Space.xs),
      Text('The ride is created now and starts when you press Start Ride.', textAlign: TextAlign.center,
        style: context.type.caption),
    ]);
  }
}

/// A day in the strip, drawn like the date plate: the selected one is the blue sign.
class _DayCell extends StatelessWidget {
  const _DayCell({required this.day, required this.selected, required this.onTap});
  final DateTime day;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = selected ? Colors.white : onTap == null ? c.iconMuted : c.text;
    return Semantics(button: true, selected: selected, enabled: onTap != null, excludeSemantics: true,
      label: '${_dayNames[day.weekday - 1]}, ${_monthNames[day.month - 1]} ${day.day}',
      child: Material(
        color: selected ? AppColors.brand : c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sign),
          side: BorderSide(color: selected ? AppColors.brand : c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          decoration: selected ? BoxDecoration(borderRadius: BorderRadius.circular(Radii.sign - 2),
            border: Border.all(color: Colors.white, width: 1.5)) : null,
          child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_dayShort[day.weekday - 1], style: AppText.label.copyWith(fontFamily: AppText.barlow, fontSize: 12, color: ink)),
            Text('${day.day}', style: AppText.figure.copyWith(fontSize: 22, height: 1.1, color: ink)),
          ])),
        )),
      ));
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onPressed, this.raised = false});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IconButton(onPressed: onPressed, tooltip: label, icon: Icon(icon),
      style: IconButton.styleFrom(minimumSize: const Size(48, 48), backgroundColor: raised ? c.surface : c.surfaceMuted,
        foregroundColor: c.text, disabledBackgroundColor: raised ? c.surface : c.surfaceMuted, disabledForegroundColor: c.iconMuted));
  }
}
