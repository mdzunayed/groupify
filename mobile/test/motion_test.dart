import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/live/sos.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/home_screen.dart';
import 'package:groupify/screens/live_ride_screen.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/screens/sos_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/formation.dart';
import 'package:groupify/widgets/member_avatar.dart';
import 'package:groupify/widgets/motion.dart';
import 'package:groupify/widgets/road_sign.dart';
import 'package:material_ui/material_ui.dart';

import 'counts_test.dart' as counts;
import 'going_test.dart' as going;
import 'live_restyle_test.dart' as live;
import 'live_ride_test.dart' as live_ride;
import 'ride_details_test.dart' as details;
import 'sos_test.dart' as sos;

/// Motion, design page 76.
/// Built once, so pumping a new screen does not run the app's theme change.
final theme = buildTheme();

Widget app(Widget home, {bool reduceMotion = false}) => MaterialApp(theme: theme,
  builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion), child: child!),
  home: home);

final crew = [
  for (final (i, name) in ['Sana K.', 'Rafi M.', 'Joya T.', 'Anik R.'].indexed)
    Member(accountId: '0000000$i-0000-4000-8000-000000000000', displayName: name,
      role: i == 0 ? CommunityRole.leader : CommunityRole.member),
];

Widget formation() => Center(child: SizedBox(width: 360,
  child: FormationStrip(communityId: 'c', riders: crew, leader: crew.first, total: 6)));

Ride ride(int i) => Ride.fromJson({'id': 'ride-$i', 'communityId': 'c', 'title': 'Ride $i', 'state': 'draft',
  'mode': 'scheduled', 'scheduledFor': '2027-01-${'${i + 1}'.padLeft(2, '0')}T07:00:00.000Z', 'createdAt': '2026-12-01T00:00:00.000Z', 'joined': false});

/// The plates in a list of [count] cards that are still turning.
Finder turning() => find.descendant(of: find.byType(PlateFlip), matching: find.byType(Transform));

/// An SOS the server recorded: the rider's own active SOS.
Future<SosController> recorded() async {
  final server = sos.client((request) => switch ((request.method, request.url.path)) {
    ('POST', _) => sos.json({'emergency': sos.record(sos.mine), 'deliveryStatus': 'unconfirmed'}),
    ('GET', '${sos.base}/emergencies/${sos.mine}/receipts') =>
      sos.json({'emergencyId': sos.mine, 'intendedRecipients': 3, 'foregroundAcknowledgedRecipients': 1}),
    _ => sos.active([sos.record(sos.mine, relation: 'trigger', location: sos.point)]),
  });
  final controller = SosController(api: server.api, communityId: sos.c, rideId: sos.r, store: sos.TestStore());
  await controller.start(sos.me);
  await controller.activate();
  await controller.refreshStatus();
  // As the live screen does before it opens the SOS screen.
  controller.focus(sos.mine);
  return controller;
}

void main() {
  group('the crew rolls in', () {
    testWidgets('once, 420 ms each and 60 ms apart, the Leader first', (tester) async {
      await tester.pumpWidget(app(formation()));
      final avatars = find.byType(MemberAvatar);
      double left(int i) => tester.getTopLeft(avatars.at(i)).dx;
      final road = tester.getTopLeft(find.byType(FormationStrip)).dx;
      // On the first frame every rider is still off the road's left edge.
      for (var i = 0; i < crew.length; i++) {
        expect(left(i), lessThan(road), reason: 'rider $i');
      }
      await tester.pumpAndSettle();
      final places = [for (var i = 0; i < crew.length; i++) left(i)];
      expect(places.first, greaterThan(places.last), reason: 'the Leader leads');

      // Replayed from the start: at 420 ms the Leader is in place and the last rider (and the +2) are not.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(formation()));
      await tester.pump(Motion.formationStep);
      expect(left(0), moreOrLessEquals(places[0], epsilon: 0.5));
      expect(left(crew.length - 1), lessThan(places.last - 1));
      // 420 ms plus 60 ms for each of the four riders and the +2 behind the Leader.
      // An animation is done once its time has passed, so one more millisecond.
      await tester.pump(Motion.formationGap * crew.length + const Duration(milliseconds: 1));
      for (var i = 0; i < crew.length; i++) {
        expect(left(i), moreOrLessEquals(places[i], epsilon: 0.5), reason: 'rider $i');
      }
      expect(tester.hasRunningAnimations, isFalse);

      // It plays once: a new list of riders does not roll in again.
      await tester.pumpWidget(app(Center(child: SizedBox(width: 360,
        child: FormationStrip(communityId: 'c', riders: crew.reversed.toList(), leader: crew.first, total: 6)))));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.bySemanticsLabel(RegExp('^Formation: Sana K.')), findsOneWidget);
    });

    testWidgets('with reduced motion every rider is in place on the first frame', (tester) async {
      await tester.pumpWidget(app(formation()));
      await tester.pumpAndSettle();
      final places = [for (var i = 0; i < crew.length; i++) tester.getTopLeft(find.byType(MemberAvatar).at(i)).dx];
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(formation(), reduceMotion: true));
      expect(tester.hasRunningAnimations, isFalse);
      expect([for (var i = 0; i < crew.length; i++) tester.getTopLeft(find.byType(MemberAvatar).at(i)).dx], places);
    });

    testWidgets('Ride details settles with motion on, and its formation is in place', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(AuthScope(auth: AuthController(api: details.api([])), child: app(
        RideScreen(community: details.community, rideId: going.planned))));
      await tester.pumpAndSettle();
      expect(find.byType(FormationStrip), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('the route draws itself', () {
    double distance(double a, double b) => (b - a).abs();
    double lerp(double a, double b, double f) => a + (b - a) * f;

    test('drawnPart gives the first share of the whole path, across lines', () {
      final lines = [[0.0, 1.0], [1.0, 3.0]];
      expect(drawnPart(lines, 0, distance: distance, lerp: lerp), isEmpty);
      expect(drawnPart(lines, 1, distance: distance, lerp: lerp), lines);
      expect(drawnPart(lines, 0.25, distance: distance, lerp: lerp), [[0.0, 0.75]]);
      expect(drawnPart(lines, 0.5, distance: distance, lerp: lerp), [[0.0, 1.0], [1.0, 1.5]]);
      expect(drawnPart(lines, 0.999, distance: distance, lerp: lerp).last.last, moreOrLessEquals(2.997));
    });

    testWidgets('PlayOnce plays when it appears and again when its trigger changes, and is done at once with reduced motion',
        (tester) async {
      final seen = <double>[];
      Widget play(Object trigger, {bool reduceMotion = false}) => app(PlayOnce(trigger: trigger, duration: Motion.routeDraw,
        curve: Curves.easeInOutCubic, builder: (context, t) {
          seen.add(t);
          return const SizedBox();
        }), reduceMotion: reduceMotion);
      await tester.pumpWidget(play(1));
      expect(seen.last, 0);
      await tester.pump(Motion.routeDraw ~/ 2);
      expect(seen.last, moreOrLessEquals(0.5, epsilon: 0.03));
      await tester.pumpAndSettle();
      expect(seen.last, 1);
      await tester.pumpWidget(play(1));
      await tester.pump();
      expect(seen.last, 1, reason: 'the same trigger does not replay');
      await tester.pumpWidget(play(2));
      expect(seen.last, 0, reason: 'a moved stop replays');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(play(3, reduceMotion: true));
      expect(seen.last, 1);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('plates flip up', () {
    Widget list(List<int> rides, {bool reduceMotion = false, List<int>? taps}) => app(ListView(children: [
      for (final (index, i) in rides.indexed)
        OutlineCard(onTap: () => taps?.add(i), child: Row(children: [RidePlate(ride: ride(i), size: 40, listIndex: index)])),
    ]), reduceMotion: reduceMotion);

    setUp(PlateFlip.forgetSeen);

    testWidgets('in the first five cards only, 260 ms, the first time a ride appears, and never delay a tap', (tester) async {
      final taps = <int>[];
      await tester.pumpWidget(list([for (var i = 0; i < 7; i++) i], taps: taps));
      expect(turning(), findsNWidgets(5));
      // The card is live from its first frame.
      await tester.tap(find.byType(OutlineCard).first);
      expect(taps, [0]);
      await tester.pump(Motion.plateFlip + const Duration(milliseconds: 1));
      expect(turning(), findsNothing);
      // Only the tap's ink is still spreading.
      await tester.pumpAndSettle();

      // The same rides in a new list, in a new order, are already known.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(list([6, 5, 4, 3, 2, 1, 0]));
      expect(turning(), findsNothing);
      // A ride not seen before flips, if it is in the first five.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(list([7, 0, 8, 1, 2, 9]));
      expect(turning(), findsNWidgets(2));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(r'^Planned, ')), findsNWidgets(6));
    });

    testWidgets('with reduced motion the plates are upright at once', (tester) async {
      await tester.pumpWidget(list([0, 1, 2], reduceMotion: true));
      expect(turning(), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('live breathes, SOS pulses', () {
    testWidgets('the live dot breathes every 2.4 s only while the ride is live, and rests between breaths', (tester) async {
      await tester.pumpWidget(app(const Center(child: StatusChip(label: 'In Progress', tone: ChipTone.live, dot: true, breathe: true))));
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(Motion.livePeriod);
      expect(tester.hasRunningAnimations, isTrue, reason: 'the next breath');
      await tester.pumpAndSettle();

      await tester.pumpWidget(app(const Center(child: StatusChip(label: 'Ended', tone: ChipTone.neutral, dot: true))));
      await tester.pump(Motion.livePeriod * 2);
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('Ended'), findsOneWidget);
    });

    testWidgets('the live screen settles with motion on, and its In Progress dot breathes', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(AuthScope(auth: AuthController(api: live.api()), child: app(LiveRideScreen(community: live_ride.community,
        rideId: live_ride.r, positionSource: live_ride.FakeSource(), sosStore: MemorySosStore()))));
      await tester.pumpAndSettle();
      final chip = tester.widget<StatusChip>(find.widgetWithText(StatusChip, 'In Progress'));
      expect(chip.breathe, isTrue);
      await live.close(tester);
    });

    testWidgets("the rider's own active SOS pulses every 1.6 s, settles between pulses, and is ready before it", (tester) async {
      final controller = await tester.runAsync(recorded);
      addTearDown(controller!.dispose);
      expect(controller.myActive, isTrue);
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app(LightOnly(child: SosScreen(sos: controller))));
      // Its buttons work from the first frame.
      expect(find.byTooltip('Close'), findsOneWidget);
      await tester.pumpAndSettle();
      final beat = tester.widget<Beat>(find.byType(Beat));
      expect(beat.period, Motion.sosPeriod);
      expect(beat.active, isTrue);
      expect(tester.hasRunningAnimations, isFalse, reason: 'still between pulses');
      await tester.pump(Motion.sosPeriod);
      expect(tester.hasRunningAnimations, isTrue, reason: 'the next pulse');
      await tester.pumpAndSettle();
      expect(find.textContaining('not an emergency call'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('with reduced motion the SOS rings stay still', (tester) async {
      final controller = await tester.runAsync(recorded);
      addTearDown(controller!.dispose);
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(app(LightOnly(child: SosScreen(sos: controller)), reduceMotion: true));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(Motion.sosPeriod * 3);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('live Home settles with motion on', (tester) async {
      await tester.pumpWidget(AuthScope(auth: AuthController(api: counts.api()), child: app(ShellScope(
        select: (tab, {RidesFilter? rides}) {}, child: const Scaffold(body: HomeScreen())))));
      await tester.pumpAndSettle();
      expect(find.text('Happening now'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
