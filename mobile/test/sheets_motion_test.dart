import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/motion.dart';
import 'package:groupify/widgets/ride_art.dart';
import 'package:groupify/widgets/sheets.dart';
import 'package:material_ui/material_ui.dart';

/// A page with one button that runs [onTap] with its context.
Widget page(void Function(BuildContext) onTap, {Brightness brightness = Brightness.light, bool reduceMotion = false}) =>
    MaterialApp(theme: buildTheme(brightness),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion), child: child!),
      home: Scaffold(body: Builder(builder: (context) => Center(child: ElevatedButton(onPressed: () => onTap(context),
        child: const Text('Open'))))));

void main() {
  group('ConfirmSheet', () {
    testWidgets('confirms only with its confirm button; both are TextButtons, the confirm soft red', (tester) async {
      final results = <bool>[];
      await tester.pumpWidget(page((context) async => results.add(await showConfirmSheet(context, title: 'Leave this ride?',
        message: 'The ride carries on.', confirmLabel: 'Leave ride', cancelLabel: 'Stay'))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Leave this ride?'), findsOneWidget);
      final confirm = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Leave ride'));
      expect(confirm.style?.backgroundColor?.resolve({}), GColors.light.dangerBackground, reason: 'soft red, never solid red');
      expect(confirm.style?.foregroundColor?.resolve({}), GColors.light.dangerText);
      expect(tester.getSize(find.widgetWithText(TextButton, 'Leave ride')).height, greaterThanOrEqualTo(56));
      expect(find.widgetWithText(TextButton, 'Stay'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Stay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Leave ride'));
      await tester.pumpAndSettle();
      expect(results, [false, true]);
    });

    testWidgets('a swipe away counts as no', (tester) async {
      final results = <bool>[];
      await tester.pumpWidget(page((context) async => results.add(await showConfirmSheet(context, title: 'Delete it?',
        message: 'Gone.', confirmLabel: 'Delete', cancelLabel: 'Keep it'))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(results, [false]);
    });

    testWidgets('uses the dark tokens in the dark theme', (tester) async {
      await tester.pumpWidget(page((context) => showConfirmSheet(context, title: 'Delete it?', message: 'Gone.',
        confirmLabel: 'Delete', cancelLabel: 'Keep it'), brightness: Brightness.dark));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final confirm = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Delete'));
      expect(confirm.style?.backgroundColor?.resolve({}), GColors.dark.dangerBackground);
    });
  });

  testWidgets('InfoSheet says why, offers one way forward and Close, and resolves true only for the action', (tester) async {
    final results = <bool>[];
    await tester.pumpWidget(page((context) async => results.add(await showInfoSheet(context, title: 'SOS works on live rides',
      icon: Icons.lock_outline, message: 'Nobody would see it.', actionLabel: 'See upcoming rides',
      notice: const EmergencyNote('In an emergency, call your local emergency number.')))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('SOS works on live rides'), findsOneWidget);
    expect(find.bySemanticsLabel('SOS works on live rides'), findsOneWidget);
    expect(find.text('In an emergency, call your local emergency number.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'See upcoming rides'));
    await tester.pumpAndSettle();
    expect(results, [false, true]);
  });

  group('motion', () {
    testWidgets('a pulse settles between beats, so pumpAndSettle returns, and keeps beating while active', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Center(child: Pulse.live())));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(Motion.livePeriod);
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'the next beat started');
      await tester.pumpAndSettle();
    });

    testWidgets('with reduced motion nothing moves and nothing loops', (tester) async {
      await tester.pumpWidget(MaterialApp(builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!), home: Center(child: Pulse.live())));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(Motion.livePeriod * 3);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('sheets take 300 ms in, and appear at once with reduced motion', (tester) async {
      await tester.pumpWidget(page((context) => showConfirmSheet(context, title: 'Delete it?', message: 'Gone.',
        confirmLabel: 'Delete', cancelLabel: 'Keep it')));
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final halfway = tester.getTopLeft(find.text('Delete it?')).dy;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Delete it?')).dy, lessThan(halfway));

      await tester.pumpWidget(Container());
      await tester.pumpWidget(page((context) => showConfirmSheet(context, title: 'Delete it?', message: 'Gone.',
        confirmLabel: 'Delete', cancelLabel: 'Keep it'), reduceMotion: true));
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump();
      final first = tester.getTopLeft(find.text('Delete it?')).dy;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Delete it?')).dy, first);
    });
  });

  testWidgets('a poster runs behind the status bar and keeps its text clear of the sheet that overlaps it', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 44)), child: child!),
      home: Scaffold(body: ListView(padding: EdgeInsets.zero, children: [
        Poster(asset: RideArt.posterFor('ride'), top: const Text('Good morning,'), bottom: const Text('Lakeside Loop Ride')),
        const PosterSheet(child: SizedBox(height: 200, child: Text('Sheet'))),
      ]))));
    await tester.pump();
    expect(tester.getTopLeft(find.byType(Poster)).dy, 0, reason: 'the art starts under the status bar');
    expect(tester.getTopLeft(find.text('Good morning,')).dy, greaterThanOrEqualTo(44));
    expect(tester.getBottomLeft(find.text('Lakeside Loop Ride')).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.text('Sheet')).dy - Space.lg),
      reason: 'the title ends above the sheet');
    expect(tester.getBottomLeft(find.byType(Poster)).dy - tester.getTopLeft(find.text('Sheet')).dy, Radii.poster,
      reason: 'the sheet overlaps the foot of the poster');
  });

  test('every ride gets the poster of its own road scene', () {
    for (final id in ['a', 'ride-1', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2']) {
      final scene = RideArt.assetFor(id).split('/').last.replaceAll('.svg', '');
      expect(RideArt.posterFor(id), 'assets/art/posters/hero-$scene.svg');
      expect(artAssets, contains(RideArt.posterFor(id)));
    }
  });
}
