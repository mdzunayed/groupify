import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import 'ride_art.dart';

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

/// "Sun, Jan 17" in the device timezone.
String fullDay(DateTime time) => '${_days[time.weekday - 1]}, ${shortDate(time)}';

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

/// Decorative art for a ride (an illustrated road) or a community (its club patch), picked stably from the id.
class Artwork extends StatelessWidget {
  const Artwork({super.key, required this.seed, this.ride = false, this.width = 64, this.height = 64, this.radius = Radii.lg});
  final String seed;
  final bool ride;
  final double width, height, radius;

  @override
  Widget build(BuildContext context) => ride
      ? RideArt(seed: seed, width: width, height: height, radius: radius)
      : SizedBox(width: width, height: height, child: Center(child: ClubPatch(id: seed, size: math.min(width, height))));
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
    return ConstrainedBox(constraints: const BoxConstraints(minHeight: 56), child: Row(children: [
      if (onBack != null) Padding(padding: const EdgeInsets.only(right: Space.xs),
        child: IconButton(onPressed: onBack, tooltip: 'Back', icon: const Icon(Icons.arrow_back), style: IconButton.styleFrom(padding: EdgeInsets.zero))),
      Expanded(child: Semantics(header: true, child: Text(title, style: onBack == null ? AppText.name : AppText.section.copyWith(fontSize: 26)))),
      for (final action in actions) Padding(padding: const EdgeInsets.only(left: Space.sm), child: action),
    ]));
  }
}

/// A round header button on a pale disc (design pages 16 and 20).
class HeaderIcon extends StatelessWidget {
  const HeaderIcon({super.key, required this.icon, required this.label, required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(onPressed: onPressed, tooltip: label, iconSize: 22, color: context.colors.text,
    style: IconButton.styleFrom(backgroundColor: context.colors.surfaceMuted, disabledBackgroundColor: context.colors.surfaceMuted,
      disabledForegroundColor: context.colors.iconMuted, fixedSize: const Size(44, 44), minimumSize: const Size(44, 44)),
    icon: Icon(icon, semanticLabel: label));
}

/// Pill-in-track switcher ("My Communities · Discover", "Upcoming · My Rides · Past"). The selected tab is ink.
class SegmentTabs<T> extends StatelessWidget {
  const SegmentTabs({super.key, required this.options, required this.value, required this.onChanged});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(Space.xs),
      decoration: BoxDecoration(color: context.colors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.field)),
      child: Row(children: [
        for (final (option, label) in options)
          Expanded(child: Semantics(selected: option == value, button: true, child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () { if (option != value) onChanged(option); },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: option == value ? context.colors.ink : Colors.transparent, borderRadius: BorderRadius.circular(Radii.field - 4)),
              // A label too long for its third, such as "Participants (18)", is made a little smaller rather than cut off.
              padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.sm),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontFamily: AppText.sans, fontSize: 14,
                fontWeight: FontWeight.w700, color: option == value ? context.colors.onInk : context.colors.textMuted))),
            ),
          ))),
      ]),
    );
  }
}

/// Bordered white card with the design's 20 radius.
class OutlineCard extends StatelessWidget {
  const OutlineCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(Space.md), this.semanticLabel,
    this.color, this.borderColor});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final String? semanticLabel;

  /// The card and its edge: surface and border by default.
  final Color? color, borderColor;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card),
      side: BorderSide(color: borderColor ?? context.colors.border));
    return Semantics(container: true, label: semanticLabel, button: onTap != null, child: Material(color: color ?? context.colors.surface, shape: shape, clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child))));
  }
}

/// loading is grey, empty is blue, error (a failed load) is amber and sessionEnded is amber with a sign-in action
/// (design page 49).
enum StateKind { loading, empty, error, sessionEnded }

/// A quiet state that sits inside a section, so the page keeps the design's layout around it.
///
/// Pass the [failure] of a failed load: when the server refused the session (401), the state says the session ended and
/// offers "Sign in again" in place of a Retry that could never work.
class InlineState extends StatelessWidget {
  const InlineState({super.key, this.kind = StateKind.empty, this.icon, required this.title, this.message, this.actionLabel,
    this.onAction, this.failure});

  /// A failed load: amber with Retry, or the ended session when [error] is a 401.
  const InlineState.forError(ApiException error, {super.key, required this.title, VoidCallback? onRetry, this.icon})
      : kind = StateKind.error, message = null, actionLabel = 'Retry', onAction = onRetry, failure = error;

  final StateKind kind;
  final IconData? icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final ApiException? failure;

  bool get _sessionEnded => kind == StateKind.sessionEnded || failure?.kind == ApiFailure.authentication;

  @override
  Widget build(BuildContext context) {
    final ended = _sessionEnded;
    final kind = ended ? StateKind.sessionEnded : this.kind;
    final (background, foreground, iconColor, defaultIcon) = switch (kind) {
      StateKind.loading => (context.colors.surfaceMuted, context.colors.text, context.colors.textMuted, Icons.schedule),
      StateKind.empty => (context.colors.accentSoft, context.colors.brandText, AppColors.brand, Icons.route),
      StateKind.error => (context.colors.noticeBackground, context.colors.noticeText, context.colors.noticeText, Icons.wifi_off_rounded),
      StateKind.sessionEnded => (context.colors.noticeBackground, context.colors.noticeText, context.colors.noticeText, Icons.lock_outline),
    };
    final title = ended ? 'Your session ended' : this.title;
    final message = ended ? 'Sign in again to carry on. Nothing you saved is lost.' : this.message ?? failure?.message;
    final actionLabel = ended ? 'Sign in again' : this.actionLabel;
    final onAction = ended ? () {
      Navigator.of(context).popUntil((route) => route.isFirst);
      context.getInheritedWidgetOfExactType<AuthScope>()?.notifier?.endSession();
    } : this.onAction;
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(Radii.button)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: kind == StateKind.loading
            ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: context.colors.textMuted))
            : Icon(ended ? Icons.lock_outline : icon ?? defaultIcon, size: 20, color: iconColor)),
        const SizedBox(width: Space.md),
        Expanded(child: Semantics(liveRegion: kind == StateKind.error || ended, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: AppText.label.copyWith(fontSize: 14, color: kind == StateKind.loading ? context.colors.text : foreground)),
          if (message != null) Padding(padding: const EdgeInsets.only(top: 2),
            child: Text(message, style: context.type.muted.copyWith(color: context.colors.text))),
        ]))),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(width: Space.sm),
          TextButton(onPressed: onAction, style: TextButton.styleFrom(foregroundColor: foreground, minimumSize: const Size(48, 44),
            padding: const EdgeInsets.symmetric(horizontal: Space.sm), textStyle: AppText.title.copyWith(fontSize: 14)),
            child: Text(actionLabel)),
        ],
      ]),
    );
  }
}

/// Standard scrollable tab page body: 20 px side padding, centred and capped at 560 wide.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.onRefresh, this.gap = Space.lg});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final list = ListView.separated(
      padding: EdgeInsets.fromLTRB(Space.lgPlus, MediaQuery.paddingOf(context).top + Space.lg, Space.lgPlus, Space.xxl),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: children.length,
      separatorBuilder: (_, _) => SizedBox(height: gap),
      itemBuilder: (_, index) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: children[index])),
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

// ---------- Detail pages ----------

/// Full-bleed road scene at the top of Community and Ride details, with back and "more" over it, and an optional
/// [overlay] (the sign and title) on a dark fade at the bottom.
class HeroHeader extends StatelessWidget {
  const HeroHeader({super.key, required this.seed, this.height = 240, this.onBack, this.menu, this.overlay});
  final String seed;
  final double height;
  final VoidCallback? onBack;
  final Widget? menu;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    // Below the buttons, so a long title or large text grows the header instead of running under them.
    const buttons = 64.0;
    return Stack(children: [
      Positioned.fill(child: RideArt(seed: seed, alignment: Alignment.bottomCenter)),
      if (overlay == null) SizedBox(height: height + top, width: double.infinity)
      else ...[
        const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
          end: Alignment.bottomCenter, colors: [Colors.transparent, AppColors.shadow, AppColors.nightGlass], stops: [0.3, 0.6, 1])))),
        Padding(padding: EdgeInsets.fromLTRB(Space.lgPlus, top + buttons, Space.lgPlus, Space.lg), child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height - buttons - Space.lg, minWidth: double.infinity),
          child: Align(alignment: Alignment.bottomLeft, child: overlay))),
      ],
      Positioned(top: top + Space.sm, left: Space.md, child: onBack == null ? const SizedBox()
          : RoundIcon(icon: Icons.arrow_back, label: 'Back', onPressed: onBack, translucent: true)),
      if (menu != null) Positioned(top: top + Space.sm, right: Space.md, child: menu!),
    ]);
  }
}

/// How dark the fade behind a poster's white text is: night at 60%. Every poster has pure white in it (helmets, clouds,
/// the sun), and white text over night at 60% on white still passes 4.5:1 (test/theme_test.dart checks every colour of
/// every poster).
const posterScrim = 0.6;

/// A full-bleed road scene at the top of Home and Ride details (design pages 10–16 and 31): it runs behind the status bar,
/// with white text on a dark fade, and the page's content sheet overlaps its bottom edge by [overlap].
///
/// The fade sits behind the text itself (a band under [top], a ramp into [bottom]), so it holds 4.5:1 however tall the
/// text grows with large type.
class Poster extends StatelessWidget {
  const Poster({super.key, required this.asset, this.top, this.middle, required this.bottom, this.minHeight = 360,
    this.overlap = Radii.poster, this.topScrim = true});

  /// The poster SVG (see `RideArt.posterFor`).
  final String asset;

  /// Under the status bar: the greeting and bell, or back and more.
  final Widget? top;

  /// Below [top] on the art: the ride's plate.
  final Widget? middle;

  /// At the foot of the poster: the sign, the title and the line under it.
  final Widget bottom;

  /// The height of the poster below the status bar, before large text makes it taller.
  final double minHeight;

  /// How far the content sheet below rides up over the poster.
  final double overlap;

  /// Whether [top] sits on a dark band. Text there needs it; glass buttons alone (Ride details) leave the sky clear.
  final bool topScrim;

  @override
  Widget build(BuildContext context) {
    final status = MediaQuery.paddingOf(context).top;
    final dim = AppColors.night.withValues(alpha: posterScrim);
    // Buttons, signs and the title stay separate for screen readers rather than merging into one node.
    return AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Semantics(container: true,
      explicitChildNodes: true, child: ClipRect(child: Stack(children: [
      Positioned.fill(child: ColoredBox(color: AppColors.nightCard,
        child: BrandArt(asset, alignment: Alignment.bottomCenter))),
      ConstrainedBox(constraints: BoxConstraints(minHeight: minHeight + status, minWidth: double.infinity),
        child: IntrinsicHeight(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (top == null) SizedBox(height: status)
          else if (!topScrim) Padding(padding: EdgeInsets.fromLTRB(Space.lgPlus, status + Space.sm, Space.lgPlus, Space.sm), child: top)
          else ...[
            ColoredBox(color: dim, child: Padding(padding: EdgeInsets.fromLTRB(Space.lgPlus, status + Space.sm, Space.lgPlus, Space.sm),
              child: top)),
            _Fade(from: dim, to: Colors.transparent, height: Space.xl),
          ],
          if (middle != null) Padding(padding: const EdgeInsets.symmetric(horizontal: Space.lgPlus), child: Align(
            alignment: Alignment.centerLeft, child: middle)),
          const Spacer(),
          _Fade(from: Colors.transparent, to: dim, height: 64),
          DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [dim, AppColors.night.withValues(alpha: 0.9)])),
            child: Padding(padding: EdgeInsets.fromLTRB(Space.lgPlus, 0, Space.lgPlus, Space.lg + overlap), child: bottom)),
        ]))),
    ]))));
  }
}

class _Fade extends StatelessWidget {
  const _Fade({required this.from, required this.to, required this.height});
  final Color from, to;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(height: height, child: DecoratedBox(decoration: BoxDecoration(
    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [from, to]))));
}

/// The page content under a [Poster]: a surface with 28 px top corners that rides up over the poster's foot.
class PosterSheet extends StatelessWidget {
  const PosterSheet({super.key, required this.child, this.overlap = Radii.poster});
  final Widget child;
  final double overlap;

  @override
  Widget build(BuildContext context) => Transform.translate(offset: Offset(0, -overlap), child: DecoratedBox(
    decoration: BoxDecoration(color: context.colors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.poster))),
    child: child));
}

/// A circular icon button: outlined on the page, a dark glass disc over artwork (the same in both themes, design pages 10
/// and 31), and raised on the night screens.
class RoundIcon extends StatelessWidget {
  const RoundIcon({super.key, required this.icon, required this.label, required this.onPressed, this.translucent = false,
    this.night = false, this.size = 44});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool translucent;
  final bool night;
  final double size;

  @override
  Widget build(BuildContext context) {
    final background = night ? AppColors.nightRaised : translucent ? AppColors.night.withValues(alpha: 0.55) : context.colors.surface;
    final onDark = night || translucent;
    final foreground = onPressed == null ? (onDark ? AppColors.nightMuted : context.colors.iconMuted) : onDark ? Colors.white : context.colors.text;
    return Semantics(container: true, button: true, label: label, excludeSemantics: true, child: Material(
      color: background,
      shape: CircleBorder(side: translucent ? BorderSide.none : BorderSide(color: night ? AppColors.nightBorder : context.colors.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onPressed, child: SizedBox(width: size, height: size, child: Icon(icon, size: 22, color: foreground))),
    ));
  }
}

/// The design's scrollable pill chips ("Overview · Members (248) · Rides (6)"): the selected one is ink, the others outlined.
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
          color: option == value ? context.colors.ink : context.colors.surface,
          shape: StadiumBorder(side: BorderSide(color: option == value ? context.colors.ink : context.colors.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: () { if (option != value) onChanged(option); }, child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Text(label, style: TextStyle(fontFamily: AppText.sans, fontSize: 14, fontWeight: FontWeight.w700,
              color: option == value ? context.colors.onInk : context.colors.text)),
          )),
        ),
      )),
    ]));
  }
}

/// "The formation", "The route", "Next out" headings on the detail pages, in Barlow.
class SubHeading extends StatelessWidget {
  const SubHeading(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final heading = Semantics(header: true, child: Text(text, style: AppText.section));
    if (trailing == null) return SizedBox(width: double.infinity, child: heading);
    // The action moves under the heading when both do not fit, as on a small phone with large text.
    return SizedBox(width: double.infinity, child: Wrap(alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center, children: [heading, trailing!]));
  }
}

/// A dashed rounded outline, for locked tiles, unsent messages and "Add Breakpoint".
class DashedBorder extends CustomPainter {
  const DashedBorder({required this.color, this.radius = Radii.card, this.dash = 4, this.gap = 3, this.width = 1.2});
  final Color color;
  final double radius, dash, gap, width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = width;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(width / 2));
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash + gap) {
        canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedBorder oldDelegate) => oldDelegate.color != color || oldDelegate.radius != radius;
}

enum QuickTone { plain, ptt, sos }

/// A Home quick action (design pages 10–12 and 49). A locked one keeps its full-contrast label, gets a dashed edge and a
/// lock badge, and still answers a tap with [onTap], which explains why it is locked. It is never faded.
class QuickAction extends StatelessWidget {
  const QuickAction({super.key, required this.icon, required this.label, required this.onTap, this.locked = false,
    this.tone = QuickTone.plain, this.lockedHint = 'Locked. Turns on during a live ride.'});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool locked;
  final QuickTone tone;
  final String lockedHint;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, iconColor, border) = locked
        ? (context.colors.surfaceMuted, context.colors.text, context.colors.text, null)
        : switch (tone) {
            QuickTone.plain => (context.colors.surface, context.colors.text, AppColors.brand, context.colors.border),
            QuickTone.ptt => (AppColors.brand, Colors.white, Colors.white, AppColors.brand),
            QuickTone.sos => (AppColors.sos, Colors.white, Colors.white, AppColors.sos),
          };
    final tile = Material(
      color: background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card),
        side: border == null ? BorderSide.none : BorderSide(color: border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: CustomPaint(
        foregroundPainter: locked ? DashedBorder(color: context.colors.iconMuted) : null,
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 76), child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.md),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 24, color: iconColor),
            const SizedBox(height: Space.sm),
            FittedBox(child: Text(label, maxLines: 1, style: TextStyle(fontFamily: AppText.sans, fontSize: 12, fontWeight: FontWeight.w700,
              color: foreground))),
          ]))),
      )),
    );
    return Semantics(container: true, button: true, label: label, hint: locked ? lockedHint : null, excludeSemantics: true, child: Stack(
      clipBehavior: Clip.none, fit: StackFit.passthrough, children: [
        tile,
        if (locked) Positioned(top: -8, right: -6, child: Container(width: 24, height: 24, alignment: Alignment.center,
          decoration: BoxDecoration(color: context.colors.surface, shape: BoxShape.circle, border: Border.all(color: context.colors.iconMuted)),
          child: Icon(Icons.lock_outline, size: 13, color: context.colors.text))),
      ]));
  }
}

// ---------- Distance and menus ----------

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

/// A full-width menu row with an icon, a label and a chevron (Profile, design page 42). Without [onTap] it shows [detail] instead.
class MenuRow extends StatelessWidget {
  const MenuRow({super.key, required this.icon, required this.label, this.onTap, this.detail, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final String? detail;

  /// Danger-red icon and label, for actions that close the account.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(button: true, enabled: enabled, label: detail == null ? label : '$label, $detail', excludeSemantics: true, child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.colors.border))),
        child: Row(children: [
          Icon(icon, size: 22, color: !enabled ? context.colors.textMuted : danger ? context.colors.dangerText : context.colors.text),
          const SizedBox(width: Space.lg),
          Expanded(child: Text(label, style: AppText.title.copyWith(color: !enabled ? context.colors.textMuted : danger ? context.colors.dangerText : context.colors.text))),
          if (detail != null) Text(detail!, style: context.type.muted) else Icon(Icons.chevron_right, color: context.colors.iconMuted),
        ]),
      ),
    ));
  }
}
