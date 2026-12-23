import 'dart:async';
import 'dart:math' as math;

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

/// One beat every [period] while [active]: [builder] gets a value that runs from 0 to 1 over the first half of the period,
/// then rests at 0 until the next beat. Between beats nothing animates, so widget tests' `pumpAndSettle` returns. With
/// reduced motion, or when not [active], the value stays 0 and no timer runs.
class Beat extends StatefulWidget {
  const Beat({super.key, required this.period, required this.builder, this.active = true});
  final Duration period;
  final bool active;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<Beat> createState() => _BeatState();
}

class _BeatState extends State<Beat> with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(Beat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active || oldWidget.period != widget.period) {
      _timer?.cancel();
      _timer = null;
      _schedule();
    }
  }

  void _schedule() {
    final run = widget.active && Motion.of(context);
    if (run && _timer != null) return;
    _timer?.cancel();
    _timer = null;
    if (!run) {
      _beat.value = 0;
      return;
    }
    _beat.duration = Duration(milliseconds: widget.period.inMilliseconds ~/ 2);
    _beat.forward(from: 0);
    _timer = Timer.periodic(widget.period, (_) { if (mounted) _beat.forward(from: 0); });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _beat,
    builder: (context, _) => widget.builder(context, _beat.value == 1 ? 0 : _beat.value));
}

/// A ring that grows out of [child] and fades, once every [period], while [active]. Nothing moves with reduced motion,
/// and between pulses nothing is animating. The ring is decoration: [child] says what it means.
class Pulse extends StatelessWidget {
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
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
    Positioned.fill(child: ExcludeSemantics(child: Beat(period: period, active: active, builder: (context, value) {
      if (value == 0) return const SizedBox();
      final t = Curves.easeOutCubic.transform(value);
      return Transform.scale(scale: 1 + spread * t, child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle,
        color: color.withValues(alpha: 0.45 * (1 - t)))));
    }))),
    child,
  ]);
}

/// Plays once: [builder] gets a value that runs from 0 to 1 over [duration] along [curve] when this first appears, and
/// again each time [trigger] changes. With reduced motion the value is 1 from the first frame. It never blocks a tap:
/// whatever [builder] returns is live from its first frame.
class PlayOnce extends StatefulWidget {
  const PlayOnce({super.key, required this.duration, required this.builder, this.curve = Curves.linear, this.trigger});
  final Duration duration;
  final Curve curve;
  final Object? trigger;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<PlayOnce> createState() => _PlayOnceState();
}

class _PlayOnceState extends State<PlayOnce> with SingleTickerProviderStateMixin {
  late final _play = AnimationController(vsync: this, duration: widget.duration);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Motion.of(context)) {
      _play.value = 1;
    } else if (!_started) {
      _play.forward(from: 0);
    }
    _started = true;
  }

  @override
  void didUpdateWidget(PlayOnce oldWidget) {
    super.didUpdateWidget(oldWidget);
    _play.duration = widget.duration;
    if (oldWidget.trigger != widget.trigger) {
      if (Motion.of(context)) {
        _play.forward(from: 0);
      } else {
        _play.value = 1;
      }
    }
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _play,
    builder: (context, _) => widget.builder(context, _play.value >= 1 ? 1 : widget.curve.transform(_play.value)));
}

/// A ride plate that flips up the first time its ride appears in a list (page 76): 260 ms, easeOutBack, and only in the
/// first five cards. Later appearances, later cards and reduced motion show it upright at once.
class PlateFlip extends StatefulWidget {
  const PlateFlip({super.key, required this.id, required this.index, required this.child});

  /// The ride, so each one flips once.
  final Object id;

  /// The card's place in its list, from 0.
  final int index;
  final Widget child;

  static final _seen = <Object>{};

  /// Lets a test see plates flip again.
  @visibleForTesting
  static void forgetSeen() => _seen.clear();

  @override
  State<PlateFlip> createState() => _PlateFlipState();
}

class _PlateFlipState extends State<PlateFlip> {
  // Every appearance counts as seen, also past the fifth card, so a ride flips only the very first time it shows.
  late final bool _flip = PlateFlip._seen.add(widget.id) && widget.index < Motion.plateFlipCards;

  @override
  Widget build(BuildContext context) => !_flip ? widget.child : PlayOnce(duration: Motion.plateFlip, curve: Curves.easeOutBack,
    builder: (context, t) => t >= 1 ? widget.child : Transform(alignment: Alignment.bottomCenter,
      transform: Matrix4.identity()..setEntry(3, 2, 0.002)..rotateX((1 - t) * math.pi / 2), child: widget.child));
}

/// The first [t] (0 to 1) of a path made of [lines] one after another, measured along its length: what a line drawing
/// itself has drawn so far. Lines past that point are left out and the line it stops in is cut short, so the result
/// can hold fewer lines, and its last line can hold a single point.
List<List<T>> drawnPart<T>(List<List<T>> lines, double t,
    {required double Function(T a, T b) distance, required T Function(T a, T b, double f) lerp}) {
  if (t >= 1) return lines;
  if (t <= 0) return const [];
  var total = 0.0;
  for (final line in lines) {
    for (var i = 1; i < line.length; i++) {
      total += distance(line[i - 1], line[i]);
    }
  }
  if (total == 0) return lines;
  var left = total * t;
  final drawn = <List<T>>[];
  for (final line in lines) {
    if (line.isEmpty) {
      drawn.add(line);
      continue;
    }
    final part = <T>[line.first];
    for (var i = 1; i < line.length; i++) {
      final d = distance(line[i - 1], line[i]);
      if (d >= left) {
        if (left > 0) part.add(lerp(line[i - 1], line[i], left / d));
        drawn.add(part);
        return drawn;
      }
      left -= d;
      part.add(line[i]);
    }
    drawn.add(part);
  }
  return drawn;
}
