import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/live/sos.dart';
import 'package:groupify/screens/sos_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/sheets.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'live_restyle_test.dart' as live;
import 'live_ride_test.dart' as ride;
import 'sos_test.dart' as sos;

/// An SOS whose first try finds no connection: saved on the phone and waiting to try again.
Future<SosController> waiting() async {
  final server = sos.client((request) {
    if (request.method == 'POST') throw http.ClientException('offline');
    return sos.active(const []);
  });
  final controller = SosController(api: server.api, communityId: sos.c, rideId: sos.r, store: sos.TestStore(),
    interval: const Duration(minutes: 5));
  await controller.start(sos.me);
  await controller.activate();
  return controller;
}

Future<void> openSos(WidgetTester tester, SosController controller, {Size size = const Size(430, 932), double scale = 1}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(theme: buildTheme(),
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
    home: LightOnly(child: SosScreen(sos: controller))));
  await tester.pumpAndSettle();
}

void main() {
  group('SOS not sent yet (page 50)', () {
    testWidgets('says plainly it has not gone out, not to wait for it, and offers Try now and Stop sending', (tester) async {
      final controller = await tester.runAsync(waiting);
      addTearDown(controller!.dispose);
      expect(controller.phase, SosPhase.waiting);
      await openSos(tester, controller);

      expect(find.text('Not sent yet'), findsOneWidget);
      // "On its own" only because it really does try again by itself in this phase.
      expect(find.text('No connection to the Groupify service. Trying again on its own.'), findsOneWidget);
      expect(find.text('Do not wait for this. If you are in danger, call your local emergency number now.'), findsOneWidget);
      expect(find.textContaining('It is not an emergency call'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Try now'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Stop sending'), findsOneWidget);
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, AppColors.sosDeep);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'an SOS that has not gone out does not pulse');

      await tester.tap(find.widgetWithText(OutlinedButton, 'Stop sending'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmSheet), findsOneWidget);
      expect(find.text('Stop sending this SOS?'), findsOneWidget);
      expect(find.byType(EmergencyNote), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Keep trying'));
      await tester.pumpAndSettle();
      expect(controller.phase, SosPhase.waiting, reason: 'keeping it changes nothing');
    });

    testWidgets('fits a small phone with large text, with the buttons reachable', (tester) async {
      final controller = await tester.runAsync(waiting);
      addTearDown(controller!.dispose);
      await openSos(tester, controller, size: const Size(320, 568), scale: 1.6);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.widgetWithText(OutlinedButton, 'Stop sending'), 200,
        scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(FilledButton, 'Close'), findsOneWidget);
    });
  });

  group('live ride sheets', () {
    testWidgets('a tap on a blank figure says why it is blank, truthfully (page 38)', (tester) async {
      await live.openAt(tester, live.api());
      // ETA is never known: its figure is blank, read as not available, and says why when tapped.
      final eta = find.bySemanticsLabel('ETA: not available');
      expect(eta, findsOneWidget);
      await tester.ensureVisible(eta);
      await tester.tap(eta);
      await tester.pumpAndSettle();
      expect(find.text('We do not guess'), findsOneWidget);
      expect(find.textContaining('ETA and turn-by-turn directions are not part of rides yet.'), findsOneWidget);
      expect(find.textContaining('Covered is blank until you share your location on this screen.'), findsOneWidget);
      expect(find.textContaining('does not measure'), findsNothing, reason: 'the app does measure what is shared');
      await tester.tap(find.widgetWithText(FilledButton, 'Got it'));
      await tester.pumpAndSettle();
      expect(find.text('We do not guess'), findsNothing);
      await live.close(tester);
    });

    testWidgets('PTT off on a closed ride explains why, and offers no chat that is closed (page 48)', (tester) async {
      await live.openAt(tester, live.api(state: 'completed'));
      await tester.tap(find.text('PTT off'));
      await tester.pumpAndSettle();
      expect(find.text('PTT is off for now'), findsOneWidget);
      expect(find.text('This ride is no longer open here, so push-to-talk is closed.'), findsOneWidget);
      expect(find.text('Open ride chat'), findsNothing);
      expect(find.textContaining('sound'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Got it'));
      await tester.pumpAndSettle();
      expect(find.text('PTT is off for now'), findsNothing);
      await live.close(tester);
    });

    testWidgets('Leave asks with the confirm sheet: Leave ride or Stay (page 43)', (tester) async {
      await live.openAt(tester, live.api());
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave ride').last);
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmSheet), findsOneWidget);
      expect(find.text('Leave this ride?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Stay'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmSheet), findsNothing);
      expect(find.text('In Progress'), findsOneWidget, reason: 'staying keeps the rider on the ride');
      await live.close(tester);
    });

    testWidgets('Resolve asks with the confirm sheet and keeps the not-an-emergency line (page 54)', (tester) async {
      await live.openAt(tester, live.api(role: 'Leader', sos: true),
        at: Community(id: ride.c, name: 'Mountain Riders', role: CommunityRole.leader));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Resolve'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmSheet), findsOneWidget);
      expect(find.descendant(of: find.byType(ConfirmSheet), matching: find.textContaining('not a call to emergency services')),
        findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Keep active'));
      await tester.pumpAndSettle();
      await live.close(tester);
    });

    testWidgets('the numbers, PTT-off and SOS list sheets fit a small phone with large text', (tester) async {
      const small = Size(320, 568);
      await live.openAt(tester, live.api(), size: small, scale: 1.6);
      await tester.ensureVisible(find.bySemanticsLabel('ETA: not available'));
      await tester.tap(find.bySemanticsLabel('ETA: not available'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Got it'), 200, scrollable: find.byType(Scrollable).last);
      expect(tester.takeException(), isNull);
      await live.close(tester);

      await live.openAt(tester, live.api(state: 'completed'), size: small, scale: 1.6);
      await tester.tap(find.text('PTT off'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Got it'), 200, scrollable: find.byType(Scrollable).last);
      expect(tester.takeException(), isNull);
      await live.close(tester);

      await live.openAt(tester, live.api(role: 'Leader', sos: true), size: small, scale: 1.6,
        at: Community(id: ride.c, name: 'Mountain Riders', role: CommunityRole.leader));
      await tester.tap(find.text('Sana Karim needs help'));
      await tester.pumpAndSettle();
      expect(find.text('SOS on this ride'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('Seeing an SOS here'), 200, scrollable: find.byType(Scrollable).last);
      expect(tester.takeException(), isNull);
      await live.close(tester);
    });
  });
}
