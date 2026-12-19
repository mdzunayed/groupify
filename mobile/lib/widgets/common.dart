import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';

// ---------- Formatting ----------

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Sun, Jan 26 · 7:00 AM" in the device timezone.
/// "248 members", "1 member".
String members(int count) => '$count ${count == 1 ? 'member' : 'members'}';

/// "18 joined": how many riders are on an active ride, or took part in a completed one (design 07). A planned ride,
/// which cannot be joined yet, says how many are going ("18 going"), and nothing while nobody is. Null when the server
/// sent no count.
String? joinedCount(Ride ride) {
  final count = ride.participantCount;
  if (count == null) return null;
  if (ride.state != RideState.draft) return '$count joined';
  return count == 0 ? null : '$count going';
}

/// [joinedCount], or "You and 17 others joined" ("… going") when the rider is one of them (Home, design 04).
String? joinedText(Ride ride) {
  final count = ride.participantCount;
  if (!ride.yours) return joinedCount(ride);
  final others = count == null ? 0 : count - 1;
  final verb = ride.state == RideState.draft ? 'going' : 'joined';
  if (others <= 0) return ride.state == RideState.draft ? "You're going" : 'You joined';
  return 'You and $others ${others == 1 ? 'other' : 'others'} $verb';
}

String rideWhen(DateTime time) => '${_days[time.weekday - 1]}, ${_months[time.month - 1]} ${time.day} · ${clockTime(time)}';

/// "7:05 AM" in the device timezone.
String clockTime(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  return '$hour:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'AM' : 'PM'}';
}

/// "Jan 2024", for a month that is already in the timezone it should be read in (such as [Profile.memberSince], in UTC).
String monthYear(DateTime month) => '${_months[month.month - 1]} ${month.year}';

String shortDate(DateTime time) => '${_months[time.month - 1]} ${time.day}';

/// "Jan 14, 2027 at 7:05 PM" in the device timezone, for deadlines.
String fullDateTime(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  return '${shortDate(time)}, ${time.year} at $hour:$minute ${time.hour < 12 ? 'AM' : 'PM'}';
}

/// "12m ago", "3h ago", "2d ago", else a short date.
String timeAgo(DateTime time, [DateTime? now]) {
  final minutes = (now ?? DateTime.now()).difference(time).inMinutes;
  if (minutes < 1) return 'just now';
  if (minutes < 60) return '${minutes}m ago';
  final hours = (minutes / 60).round();
  if (hours < 24) return '${hours}h ago';
  final days = (hours / 24).round();
  if (days < 7) return '${days}d ago';
  return shortDate(time);
}

String duration(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m';
}

String greeting([DateTime? now]) {
  final hour = (now ?? DateTime.now()).hour;
  return hour < 5 ? 'Good evening,' : hour < 12 ? 'Good morning,' : hour < 17 ? 'Good afternoon,' : 'Good evening,';
}

// ---------- Artwork ----------

const _communityArt = ['thumb-mountain.jpg', 'thumb-city.jpg', 'thumb-hills.jpg', 'thumb-crew.jpg'];
const _rideArt = ['ride-lake.jpg', 'ride-sunset.jpg', 'ride-cycle.jpg'];

/// Decorative illustration for a community or ride, picked stably from its id.
class Artwork extends StatelessWidget {
  const Artwork({super.key, required this.seed, this.ride = false, this.width = 64, this.height = 64, this.radius = Radii.lg});
  final String seed;
  final bool ride;
  final double width, height, radius;

  @override
  Widget build(BuildContext context) {
    var hash = 0;
    for (final unit in seed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final list = ride ? _rideArt : _communityArt;
    return ExcludeSemantics(child: ClipRRect(borderRadius: BorderRadius.circular(radius),
      child: Image.asset('assets/images/${list[hash % list.length]}', width: width, height: height, fit: BoxFit.cover)));
  }
}

// ---------- Layout ----------

/// Large tab title with optional back action and trailing icon actions ("Groups  🔍 +").
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.title, {super.key, this.actions = const [], this.onBack});
  final String title;
  final List<Widget> actions;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: 56, child: Row(children: [
      if (onBack != null) Padding(padding: const EdgeInsets.only(right: Space.xs),
        child: IconButton(onPressed: onBack, tooltip: 'Back', icon: const Icon(Icons.arrow_back), style: IconButton.styleFrom(padding: EdgeInsets.zero))),
      Expanded(child: Semantics(header: true, child: Text(title, style: onBack == null ? AppText.display : AppText.display.copyWith(fontSize: 26)))),
      ...actions,
    ]));
  }
}

class HeaderIcon extends StatelessWidget {
  const HeaderIcon({super.key, required this.icon, required this.label, required this.onPressed, this.dot = false});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// A small brand dot on the icon, such as new activity on the bell. [label] should say so too.
  final bool dot;

  @override
  Widget build(BuildContext context) => IconButton(onPressed: onPressed, tooltip: label, iconSize: 28, color: AppColors.text,
    icon: Badge(isLabelVisible: dot, smallSize: 10, backgroundColor: AppColors.brand, child: Icon(icon, semanticLabel: label)));
}

/// Pill-in-track switcher ("My Communities · Discover", "Upcoming · My Rides · Past").
class SegmentTabs<T> extends StatelessWidget {
  const SegmentTabs({super.key, required this.options, required this.value, required this.onChanged});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.xs),
      decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.lg)),
      child: Row(children: [
        for (final (option, label) in options)
          Expanded(child: Semantics(selected: option == value, button: true, child: GestureDetector(
            onTap: () { if (option != value) onChanged(option); },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: option == value ? AppColors.brand : Colors.transparent, borderRadius: BorderRadius.circular(Radii.md)),
              // A label too long for its third, such as "Participants (18)", is made a little smaller rather than cut off.
              padding: const EdgeInsets.symmetric(horizontal: Space.xs),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontFamily: 'Montserrat', fontSize: 15,
                fontWeight: option == value ? FontWeight.w700 : FontWeight.w600, color: option == value ? AppColors.onBrand : AppColors.textMuted))),
            ),
          ))),
      ]),
    );
  }
}

/// Bordered white card with the design's 20 radius.
class OutlineCard extends StatelessWidget {
  const OutlineCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(Space.md), this.semanticLabel});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl), side: const BorderSide(color: AppColors.border));
    return Semantics(label: semanticLabel, button: onTap != null, child: Material(color: AppColors.surface, shape: shape, clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child))));
  }
}

enum StateKind { loading, empty, error }

/// A quiet state that sits inside a section, so the page keeps the design's layout around it.
class InlineState extends StatelessWidget {
  const InlineState({super.key, this.kind = StateKind.empty, this.icon, required this.title, this.message, this.actionLabel, this.onAction});
  final StateKind kind;
  final IconData? icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final error = kind == StateKind.error;
    return OutlineCard(padding: const EdgeInsets.all(Space.lg), child: Row(children: [
      Container(width: 44, height: 44, alignment: Alignment.center,
        decoration: BoxDecoration(color: error ? AppColors.dangerBackground : AppColors.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
        child: kind == StateKind.loading
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.brand))
            : Icon(icon ?? (error ? Icons.warning_amber_rounded : Icons.route), size: 22, color: error ? AppColors.danger : AppColors.brand)),
      const SizedBox(width: Space.md),
      Expanded(child: Semantics(liveRegion: error, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: AppText.label),
        if (message != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(message!, style: AppText.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4))),
      ]))),
      if (actionLabel != null && onAction != null) ...[
        const SizedBox(width: Space.sm),
        TextButton(onPressed: onAction, style: TextButton.styleFrom(backgroundColor: AppColors.accentSoft, minimumSize: const Size(48, 40),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))), child: Text(actionLabel!)),
      ],
    ]));
  }
}

/// Standard scrollable tab page body: 24 px side padding, centred and capped at 560 wide.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.onRefresh, this.gap = Space.lg});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final list = ListView.separated(
      padding: EdgeInsets.fromLTRB(Space.xl, MediaQuery.paddingOf(context).top + Space.lg, Space.xl, Space.xxl),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: children.length,
      separatorBuilder: (_, _) => SizedBox(height: gap),
      itemBuilder: (_, index) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: children[index])),
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

// ---------- Detail pages ----------

const _heroArt = ['hero-mountain.jpg', 'hero-lake.jpg', 'hero-sunset.jpg', 'hero-hills.jpg'];

int _stableHash(String seed) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return hash;
}

/// Full-bleed landscape at the top of Community and Ride details, with back and "more" over it.
class HeroHeader extends StatelessWidget {
  const HeroHeader({super.key, required this.seed, this.height = 240, this.onBack, this.menu});
  final String seed;
  final double height;
  final VoidCallback? onBack;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(height: height + top, child: Stack(fit: StackFit.expand, children: [
      ExcludeSemantics(child: Image.asset('assets/images/${_heroArt[_stableHash(seed) % _heroArt.length]}', fit: BoxFit.cover,
        alignment: Alignment.bottomCenter)),
      Positioned(top: top + Space.sm, left: Space.md, child: onBack == null ? const SizedBox()
          : RoundIcon(icon: Icons.arrow_back, label: 'Back', onPressed: onBack, translucent: true)),
      if (menu != null) Positioned(top: top + Space.sm, right: Space.md, child: menu!),
    ]));
  }
}

/// A circular icon button: outlined on white pages, translucent white over artwork.
class RoundIcon extends StatelessWidget {
  const RoundIcon({super.key, required this.icon, required this.label, required this.onPressed, this.translucent = false, this.size = 48});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool translucent;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(button: true, label: label, excludeSemantics: true, child: Material(
      color: translucent ? Colors.white.withValues(alpha: 0.85) : AppColors.surface,
      shape: CircleBorder(side: translucent ? BorderSide.none : const BorderSide(color: AppColors.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onPressed, child: SizedBox(width: size, height: size,
        child: Icon(icon, size: 24, color: onPressed == null ? AppColors.iconMuted : AppColors.text))),
    ));
  }
}

/// The design's scrollable pill chips ("Overview · Members (248) · Announcements").
class ChipTabs<T> extends StatelessWidget {
  const ChipTabs({super.key, required this.options, required this.value, required this.onChanged});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, child: Row(children: [
      for (final (option, label) in options) Padding(padding: const EdgeInsets.only(right: Space.sm), child: Semantics(
        selected: option == value, button: true, excludeSemantics: true, label: label,
        child: Material(
          color: option == value ? AppColors.brand : AppColors.surfaceMuted,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: () { if (option != value) onChanged(option); }, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
            child: Text(label, style: TextStyle(fontFamily: 'Montserrat', fontSize: 15, fontWeight: option == value ? FontWeight.w700 : FontWeight.w600,
              color: option == value ? AppColors.onBrand : AppColors.text)),
          )),
        ),
      )),
    ]));
  }
}

/// "Ride Leader", "Route", "Breakpoints (2)" headings on the detail pages.
class SubHeading extends StatelessWidget {
  const SubHeading(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: Semantics(header: true, child: Text(text, style: AppText.title))),
    ?trailing,
  ]);
}

/// Straight-line (great-circle) distance in kilometres. This is not a road distance.
double directKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

String km(double value) => value < 10 ? '${value.toStringAsFixed(1)} km' : '${value.round()} km';

/// A total distance for a stat tile, without the unit: "4.2" under 10 km, then whole kilometres with thousands
/// separators ("1,260"), as design 13 shows.
String kmTotal(int metres) {
  final value = metres / 1000;
  if (value < 10) return value.toStringAsFixed(1);
  final digits = value.round().toString();
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  return grouped.toString();
}

/// A full-width menu row with an icon, a label and a chevron (Profile design 13). Without [onTap] it shows [detail] instead.
class MenuRow extends StatelessWidget {
  const MenuRow({super.key, required this.icon, required this.label, this.onTap, this.detail, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final String? detail;

  /// Red icon and label, for actions that close the account.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(button: true, enabled: enabled, label: detail == null ? label : '$label, $detail', excludeSemantics: true, child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Icon(icon, size: 26, color: !enabled ? AppColors.iconMuted : danger ? AppColors.dangerText : AppColors.text),
          const SizedBox(width: Space.lg),
          Expanded(child: Text(label, style: TextStyle(fontFamily: 'Montserrat', fontSize: 17, fontWeight: FontWeight.w600,
            color: !enabled ? AppColors.textMuted : danger ? AppColors.dangerText : AppColors.text))),
          if (detail != null) Text(detail!, style: AppText.muted) else const Icon(Icons.chevron_right, color: AppColors.iconMuted),
        ]),
      ),
    ));
  }
}
