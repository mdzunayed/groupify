import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Motion (design page 76). Things arrive the way a crew does: together, one behind another, then still.
///
/// - Motion never delays a tap: every widget is tappable from its first frame.
/// - With reduced motion on (`MediaQuery.disableAnimations`), everything appears in its final place and nothing loops.
/// - Loops ([Pulse]) run one short animation on a timer, so no frame is scheduled between pulses and widget tests'
///   `pumpAndSettle` still settles.
class Motion {
  /// False when the rider asked for reduced motion.
  static bool of(BuildContext context) => !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// Every bottom sheet and confirmation: 300 ms in, 200 ms out, easeOutCubic.
  static const sheet = AnimationStyle(duration: Duration(milliseconds: 300), reverseDuration: Duration(milliseconds: 200),
    curve: Curves.easeOutCubic, reverseCurve: Curves.easeOutCubic);

  /// The sheet style for this rider: [sheet], or none with reduced motion.
  static AnimationStyle sheetFor(BuildContext context) => of(context) ? sheet : AnimationStyle.noAnimation;

  /// The formation rolls in: 420 ms each, 60 ms apart, easeOutCubic, Leader first.
  static const formationStep = Duration(milliseconds: 420);
  static const formationGap = Duration(milliseconds: 60);

  /// The route draws itself: 900 ms, easeInOutCubic.
  static const routeDraw = Duration(milliseconds: 900);

  /// A ride plate flips up: 260 ms, easeOutBack, first five cards only.
  static const plateFlip = Duration(milliseconds: 260);
  static const plateFlipCards = 5;

  /// Live breathes every 2.4 s while the ride is active; the rider's own active SOS pulses every 1.6 s.
  static const livePeriod = Duration(milliseconds: 2400);
  static const sosPeriod = Duration(milliseconds: 1600);
}

/// A ring that grows out of [child] and fades, once every [period], while [active]. Nothing moves with reduced motion,
/// and between pulses nothing is animating. The ring is decoration: [child] says what it means.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.period, required this.color, required this.child, this.active = true,
    this.spread = 1.0});
  final Duration period;
  final Color color;
  final Widget child;
  final bool active;

  /// How far the ring grows, as a share of the child's size.
  final double spread;

  /// The green live dot that breathes every 2.4 s while the ride is active.
  static Widget live({double size = 8, bool active = true}) => Pulse(period: Motion.livePeriod, color: AppColors.live,
    active: active, child: Container(width: size, height: size,
      decoration: const BoxDecoration(color: AppColors.live, shape: BoxShape.circle)));

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final _ring = AnimationController(vsync: this);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(Pulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active || oldWidget.period != widget.period) _schedule();
  }

  void _schedule() {
    final run = widget.active && Motion.of(context);
    if (run && _timer != null) return;
    _timer?.cancel();
    _timer = null;
    if (!run) {
      _ring.value = 0;
      return;
    }
    // The ring takes half the period, then everything is still until the next one.
    _ring.duration = Duration(milliseconds: widget.period.inMilliseconds ~/ 2);
    _ring.forward(from: 0);
    _timer = Timer.periodic(widget.period, (_) { if (mounted) _ring.forward(from: 0); });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
    Positioned.fill(child: ExcludeSemantics(child: AnimatedBuilder(animation: _ring, builder: (context, _) {
      final t = Curves.easeOutCubic.transform(_ring.value);
      if (_ring.value == 0 || _ring.value == 1) return const SizedBox();
      return Transform.scale(scale: 1 + widget.spread * t, child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle,
        color: widget.color.withValues(alpha: 0.45 * (1 - t)))));
    }))),
    widget.child,
  ]);
}
