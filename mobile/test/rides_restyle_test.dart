import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/plan_sheets.dart';
import 'package:groupify/widgets/sheets.dart';
import 'package:material_ui/material_ui.dart';

import 'counts_test.dart' as counts;
import 'going_test.dart' as going;
import 'layout_test.dart' show small;
import 'ride_details_test.dart' as details;

final mountain = Community(id: '11111111-1111-4111-8111-111111111111', name: 'Mountain Riders', role: CommunityRole.leader);
final weekend = Community(id: '22222222-2222-4222-8222-222222222222', name: 'Weekend Bikers', role: CommunityRole.coLeader);

/// Opens [sheet] from a button, so its result can be read.
Future<List<Object?>> openSheet(WidgetTester tester, Future<Object?> Function(BuildContext) sheet,
    {Brightness brightness = Brightness.light}) async {
  final results = <Object?>[];
  await tester.binding.setSurfaceSize(const Size(430, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(theme: buildTheme(brightness), home: Scaffold(body: Builder(builder: (context) =>
    Center(child: TextButton(onPressed: () async => results.add(await sheet(context)), child: const Text('Open')))))));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  group('search (page 25)', () {
    testWidgets('looks through every tab at once, counts the matches and says what it covers', (tester) async {
      await counts.open(tester, const RidesScreen());
      await tester.tap(find.byTooltip('Search rides'));
      await tester.pumpAndSettle();
      // The field takes the title's place, with a way back.
      expect(find.text('Rides'), findsNothing);
      expect(find.text('Upcoming'), findsNothing);
      expect(find.text('Search covers the rides already loaded on this phone.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'hill');
      await tester.pump();
      expect(find.text('2 rides match “hill”'), findsOneWidget);
      expect(find.text('Sunday Hills Ride'), findsOneWidget);
      expect(find.text('Hilltop Sunrise Ride'), findsOneWidget);

      // A finished ride is found from the search too, with its own line.
      await tester.enterText(find.byType(TextField), 'loop');
      await tester.pump();
      expect(find.text('1 ride matches “loop”'), findsOneWidget);
      expect(find.text('Lakeside Loop Ride'), findsOneWidget);
      expect(find.text('12 joined · Mountain Riders'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text('No rides match “zzz”.'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(find.text('No rides match “zzz”.'), findsNothing);
      expect(find.byType(OutlineCard), findsNothing, reason: 'an empty search lists nothing');

      await tester.tap(find.byTooltip('Close search'));
      await tester.pumpAndSettle();
      expect(find.text('Rides'), findsOneWidget);
      expect(find.text('Search covers the rides already loaded on this phone.'), findsNothing);
      expect(find.text('Sunday Hills Ride'), findsOneWidget, reason: 'the Upcoming tab is back');
      expect(find.text('Lakeside Loop Ride'), findsNothing);
    });
  });

  group('Who is riding? (page 27)', () {
    testWidgets('lists the communities as radio cards and resolves to the chosen one', (tester) async {
      final results = await openSheet(tester, (context) => showCommunityChoice(context, communities: [mountain, weekend],
        current: mountain));
      expect(find.text('Who is riding?'), findsOneWidget);
      expect(find.text('You can plan rides where you are a Leader or Co-leader.'), findsOneWidget);
      expect(find.text('Co-leader'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('Mountain Riders, Leader')).flagsCollection.isChecked, CheckedState.isTrue);
      expect(tester.getSemantics(find.bySemanticsLabel('Weekend Bikers, Co-leader')).flagsCollection.isChecked, CheckedState.isFalse);
      expect(find.widgetWithText(FilledButton, 'Choose Mountain Riders'), findsOneWidget);

      await tester.tap(find.text('Weekend Bikers'));
      await tester.pump();
      expect(tester.getSemantics(find.bySemanticsLabel('Weekend Bikers, Co-leader')).flagsCollection.isChecked, CheckedState.isTrue);
      await tester.tap(find.widgetWithText(FilledButton, 'Choose Weekend Bikers'));
      await tester.pumpAndSettle();
      expect((results.single as Community?)?.id, weekend.id);
    });
  });

  group('When do you roll out? (page 28)', () {
    // A Wednesday morning.
    final now = DateTime(2027, 1, 27, 9, 10);

    Future<List<Object?>> open(WidgetTester tester, {DateTime? initial}) => openSheet(tester, (context) =>
      showModalBottomSheet<RollOut>(context: context, isScrollControlled: true,
        builder: (_) => RollOutSheet(initial: initial, now: now)));

    testWidgets('picks a day from the week strip and a time in 15-minute steps', (tester) async {
      final results = await open(tester);
      expect(find.text('When do you roll out?'), findsOneWidget);
      expect(find.text('January 2027'), findsOneWidget);
      // Tomorrow at 7:00 AM to start with, as before.
      expect(find.widgetWithText(FilledButton, 'Set Thu, Jan 28 · 7:00 AM'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('Thursday, January 28')).flagsCollection.isSelected, Tristate.isTrue);

      await tester.tap(find.bySemanticsLabel('Saturday, January 30'));
      await tester.pump();
      await tester.tap(find.byTooltip('15 minutes earlier'));
      await tester.tap(find.byTooltip('15 minutes earlier'));
      await tester.pump();
      expect(find.text('6:30 AM'), findsOneWidget);
      expect(find.bySemanticsLabel('6:30 AM, local time'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Set Sat, Jan 30 · 6:30 AM'));
      await tester.pumpAndSettle();
      final choice = results.single as RollOut?;
      expect(choice?.ready, isFalse);
      expect(choice?.at, DateTime(2027, 1, 30, 6, 30));
    });

    testWidgets('days before today cannot be chosen, and a time that has passed cannot be set', (tester) async {
      await open(tester, initial: DateTime(2027, 1, 27, 9, 30));
      expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.arrow_back)).onPressed, isNull,
        reason: 'nothing before this week can be chosen');
      expect(tester.getSemantics(find.bySemanticsLabel('Tuesday, January 26')).flagsCollection.isEnabled, Tristate.isFalse);

      await tester.tap(find.byTooltip('15 minutes earlier'));
      await tester.pump();
      expect(find.text('9:15 AM'), findsOneWidget);
      expect(find.text('That time has passed. Choose a later one.'), findsNothing);
      await tester.tap(find.byTooltip('15 minutes earlier'));
      await tester.pump();
      expect(find.text('That time has passed. Choose a later one.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Set Wed, Jan 27 · 9:00 AM')).onPressed, isNull);
    });

    testWidgets('the next week is one tap away, and the system picker reaches further', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Next week'));
      await tester.pump();
      expect(find.text('February 2027'), findsOneWidget, reason: 'the strip shows Feb 1–7');
      await tester.tap(find.bySemanticsLabel('Friday, February 5'));
      await tester.pump();
      expect(find.widgetWithText(FilledButton, 'Set Fri, Feb 5 · 7:00 AM'), findsOneWidget);

      await tester.tap(find.text('Pick another date'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('"When the group is ready" is still a choice', (tester) async {
      final results = await open(tester);
      await tester.ensureVisible(find.text('When the group is ready'));
      await tester.tap(find.text('When the group is ready'));
      await tester.pumpAndSettle();
      expect((results.single as RollOut?)?.ready, isTrue);
      expect((results.single as RollOut?)?.at, isNull);
    });

    testWidgets('fits a small phone with large text, light and dark', (tester) async {
      for (final brightness in Brightness.values) {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        await tester.pumpWidget(MaterialApp(theme: buildTheme(brightness),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!),
          home: Scaffold(body: Builder(builder: (context) => TextButton(child: const Text('Open'), onPressed: () =>
            showModalBottomSheet<RollOut>(context: context, isScrollControlled: true,
              builder: (_) => RollOutSheet(now: now)))))));
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('When the group is ready'), 200, scrollable: find.byType(Scrollable).last);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
      await tester.binding.setSurfaceSize(null);
    });
  });

  group('Ride details (pages 31, 65)', () {
    testWidgets('the poster runs behind the status bar with the sign, title and line, and the tabs sit on the sheet',
        (tester) async {
      await small(tester, details.api([]), RideScreen(community: details.community, rideId: going.planned), scroll: false);
      expect(tester.getTopLeft(find.byType(Poster)).dy, 0);
      // Back, the sign and the title are separate for screen readers: a button is not read as the header.
      expect(find.bySemanticsLabel('Back'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('Back')).flagsCollection.isHeader, isFalse);
      expect(tester.getSemantics(find.text('Hilltop Sunrise Ride')).flagsCollection.isHeader, isTrue);
      expect(find.byTooltip('More'), findsOneWidget);
      expect(find.text('Planned'), findsOneWidget);
      expect(find.byType(PosterSheet), findsOneWidget);
    });

    testWidgets('Start Ride asks with the page-32 sheet, and only Start Ride confirms', (tester) async {
      await small(tester, details.api([]), RideScreen(community: details.community, rideId: going.planned), scroll: false);
      await tester.tap(find.widgetWithText(FilledButton, 'Start Ride'));
      await tester.pumpAndSettle();
      expect(find.byType(SheetTitle), findsOneWidget);
      expect(find.text('Ready to roll out?'), findsOneWidget);
      expect(find.text('Location stays off until each rider shares it'), findsOneWidget);
      expect(find.byType(InfoRow), findsWidgets);
      await tester.ensureVisible(find.widgetWithText(TextButton, 'Not yet'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Not yet'));
      await tester.pumpAndSettle();
      expect(find.text('Ready to roll out?'), findsNothing);
    });
  });
}
