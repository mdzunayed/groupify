import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'common.dart';
import 'motion.dart';

/// Asks before something that cannot be undone or that stops something: leave, end, resolve, discard, replace, delete
/// (design pages 30, 42, 43, 44, 54 and 58). Resolves to true only when the rider confirms.
///
/// Both buttons are [TextButton]s, the confirm in the soft-red danger style (never solid red) and the cancel outlined.
Future<bool> showConfirmSheet(BuildContext context, {required String title, required String message,
    required String confirmLabel, required String cancelLabel, Widget? extra, bool danger = true}) async {
  final confirmed = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, useSafeArea: true,
    sheetAnimationStyle: Motion.sheetFor(context),
    builder: (_) => ConfirmSheet(title: title, message: message, confirmLabel: confirmLabel, cancelLabel: cancelLabel,
      extra: extra, danger: danger));
  return confirmed ?? false;
}

class ConfirmSheet extends StatelessWidget {
  const ConfirmSheet({super.key, required this.title, required this.message, required this.confirmLabel,
    required this.cancelLabel, this.extra, this.danger = true});
  final String title, message, confirmLabel, cancelLabel;

  /// Anything else the rider should see before choosing, such as the not-an-emergency line.
  final Widget? extra;

  /// Soft red for leave, end, resolve, discard, replace and delete; quiet blue otherwise.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    const full = Size.fromHeight(56);
    return SheetBody(children: [
      SheetTitle(title),
      const SizedBox(height: Space.md),
      Text(message, style: AppText.body.copyWith(color: context.colors.textMuted)),
      if (extra != null) ...[const SizedBox(height: Space.lg), extra!],
      const SizedBox(height: Space.xl),
      TextButton(onPressed: () => Navigator.pop(context, true),
        style: danger ? GButtons.dangerText(context, minimumSize: full)
            : TextButton.styleFrom(backgroundColor: context.colors.accentSoft, foregroundColor: context.colors.brandText,
                minimumSize: full, textStyle: AppText.button.copyWith(fontSize: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button))),
        child: Text(confirmLabel)),
      const SizedBox(height: Space.md),
      TextButton(onPressed: () => Navigator.pop(context, false), style: GButtons.outlinedText(context, minimumSize: full),
        child: Text(cancelLabel)),
    ]);
  }
}

/// How the icon of an [InfoSheet] is drawn: a dashed disc for something locked, an ink disc for something off.
enum InfoIconStyle { locked, off }

/// Explains why something is locked, off or blank, with one way forward (design pages 14, 38 and 48). Resolves to true
/// when the rider takes the main action.
Future<bool> showInfoSheet(BuildContext context, {required String title, IconData? icon,
    InfoIconStyle iconStyle = InfoIconStyle.locked, String? message, List<Widget> children = const [], Widget? notice,
    required String actionLabel, IconData? actionIcon, String? closeLabel = 'Close'}) async {
  final acted = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, useSafeArea: true,
    sheetAnimationStyle: Motion.sheetFor(context),
    builder: (_) => InfoSheet(title: title, icon: icon, iconStyle: iconStyle, message: message, notice: notice,
      actionLabel: actionLabel, actionIcon: actionIcon, closeLabel: closeLabel, children: children));
  return acted ?? false;
}

class InfoSheet extends StatelessWidget {
  const InfoSheet({super.key, required this.title, this.icon, this.iconStyle = InfoIconStyle.locked, this.message,
    this.children = const [], this.notice, required this.actionLabel, this.actionIcon, this.closeLabel = 'Close'});
  final String title;
  final IconData? icon;
  final InfoIconStyle iconStyle;
  final String? message;
  final List<Widget> children;
  final Widget? notice;
  final String actionLabel;
  final IconData? actionIcon;

  /// Null for a sheet with one button ("Got it").
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final heading = SheetTitle(title);
    return SheetBody(children: [
      if (icon == null) heading else Row(children: [
        ExcludeSemantics(child: switch (iconStyle) {
          InfoIconStyle.locked => CustomPaint(foregroundPainter: DashedBorder(color: c.iconMuted, radius: 28),
            child: Container(width: 56, height: 56, alignment: Alignment.center,
              decoration: BoxDecoration(color: c.surfaceMuted, shape: BoxShape.circle), child: Icon(icon, color: c.text))),
          InfoIconStyle.off => Container(width: 56, height: 56, alignment: Alignment.center,
            decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle), child: Icon(icon, color: c.onInk)),
        }),
        const SizedBox(width: Space.md),
        Expanded(child: heading),
      ]),
      if (message != null) ...[
        const SizedBox(height: Space.md),
        Text(message!, style: AppText.body.copyWith(color: c.textMuted)),
      ],
      if (children.isNotEmpty) ...[const SizedBox(height: Space.md), ...children],
      if (notice != null) ...[const SizedBox(height: Space.lg), notice!],
      const SizedBox(height: Space.xl),
      FilledButton(onPressed: () => Navigator.pop(context, true), child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (actionIcon != null) ...[Icon(actionIcon, size: 20), const SizedBox(width: Space.sm)],
        Flexible(child: Text(actionLabel, textAlign: TextAlign.center)),
      ])),
      if (closeLabel != null) ...[
        const SizedBox(height: Space.sm),
        TextButton(onPressed: () => Navigator.pop(context, false),
          style: TextButton.styleFrom(foregroundColor: c.textMuted, minimumSize: const Size.fromHeight(48)),
          child: Text(closeLabel!)),
      ],
    ]);
  }
}

/// The padded, scrollable body every sheet uses, so long text and large type always fit.
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(child: SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children)));
}

/// A sheet's Barlow title, read as a header.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(header: true, child: Text(text,
    style: AppText.section.copyWith(fontSize: 30, height: 1.1, color: context.colors.text)));
}

/// An icon beside a line of text, as in "We do not guess" (design page 38) and the Start Ride facts (page 32).
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Row(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExcludeSemantics(child: Icon(icon, size: 22, color: context.colors.brandText)),
      const SizedBox(width: Space.md),
      Expanded(child: Text(text, style: AppText.title.copyWith(fontSize: 14, fontWeight: FontWeight.w600,
        color: context.colors.text))),
    ]));
}

/// The soft-red line for emergencies: "In an emergency, call your local emergency number." (design page 14).
class EmergencyNote extends StatelessWidget {
  const EmergencyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(Space.lg),
    decoration: BoxDecoration(color: context.colors.dangerBackground, borderRadius: BorderRadius.circular(Radii.button)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExcludeSemantics(child: Icon(Icons.info_outline, size: 20, color: context.colors.dangerText)),
      const SizedBox(width: Space.md),
      Expanded(child: Text(text, style: AppText.title.copyWith(fontSize: 14, color: context.colors.dangerText))),
    ]));
}

/// A quiet note in the accent tint with an info icon, as under the ride search (design page 25).
class NoteBox extends StatelessWidget {
  const NoteBox({super.key, required this.text, this.icon = Icons.info_outline});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(Space.lg),
    decoration: BoxDecoration(color: context.colors.accentSoft, borderRadius: BorderRadius.circular(Radii.button)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ExcludeSemantics(child: Icon(icon, size: 20, color: context.colors.brandText)),
      const SizedBox(width: Space.md),
      Expanded(child: Text(text, style: AppText.body.copyWith(fontSize: 14, color: context.colors.text))),
    ]));
}

/// A grey block that holds a place while something loads (design page 12). Decorative: the screen says what is loading.
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({super.key, this.width, required this.height, this.radius = Radii.card, this.color});
  final double? width;
  final double height;
  final double radius;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: Container(width: width, height: height,
    decoration: BoxDecoration(color: color ?? context.colors.border, borderRadius: BorderRadius.circular(radius))));
}
