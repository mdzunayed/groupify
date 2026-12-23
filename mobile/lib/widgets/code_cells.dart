import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A 6-digit code drawn as six boxes, as design pages 9 and 45 show it.
///
/// There is one real [TextField] over the boxes, so autofill of one-time codes, pasting, the keyboard and screen readers
/// work as with any field. The boxes only draw what it holds. [label] sits above and is read with the field.
class CodeCells extends StatefulWidget {
  const CodeCells({super.key, required this.controller, required this.label, this.enabled = true, this.autofocus = false,
    this.onSubmitted, this.length = 6});
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final int length;

  @override
  State<CodeCells> createState() => _CodeCellsState();
}

class _CodeCellsState extends State<CodeCells> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.label, style: AppText.label),
      const SizedBox(height: Space.sm),
      LayoutBuilder(builder: (context, box) {
        const gap = Space.sm;
        final width = ((box.maxWidth - gap * (widget.length - 1)) / widget.length).clamp(28.0, 56.0);
        return SizedBox(height: 56, child: Stack(children: [
          ExcludeSemantics(child: ListenableBuilder(listenable: widget.controller, builder: (context, _) {
            final text = widget.controller.text;
            return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (var i = 0; i < widget.length; i++)
                Container(
                  width: width,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.enabled ? context.colors.surface : context.colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(Radii.field),
                    border: Border.all(
                      color: _focus.hasFocus && i == text.length.clamp(0, widget.length - 1) ? AppColors.brand : context.colors.iconMuted,
                      width: _focus.hasFocus && i == text.length.clamp(0, widget.length - 1) ? 2 : 1.5),
                  ),
                  child: i < text.length
                      ? FittedBox(child: Text(text[i], style: TextStyle(fontFamily: AppText.barlow, fontSize: 26,
                          fontWeight: FontWeight.w700, color: context.colors.text)))
                      : null,
                ),
            ]);
          })),
          // The field itself, unseen over the boxes: taps, typing, pasting and autofill all go to it.
          Positioned.fill(child: Opacity(opacity: 0, alwaysIncludeSemantics: true, child: TextField(
            controller: widget.controller,
            focusNode: _focus,
            autofocus: widget.autofocus,
            enabled: widget.enabled,
            keyboardType: TextInputType.number,
            maxLength: widget.length,
            autofillHints: const [AutofillHints.oneTimeCode],
            showCursor: false,
            enableInteractiveSelection: false,
            decoration: const InputDecoration(counterText: '', border: InputBorder.none, enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none, disabledBorder: InputBorder.none, filled: false),
            onSubmitted: widget.onSubmitted,
          ))),
        ]));
      }),
    ]));
  }
}
