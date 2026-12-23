import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/formation.dart';
import 'package:groupify/widgets/member_avatar.dart';
import 'package:groupify/widgets/motion.dart';
import 'package:groupify/widgets/road_sign.dart';
import 'package:groupify/widgets/sheets.dart';
import 'package:groupify/widgets/ride_art.dart';
import 'package:material_ui/material_ui.dart';

import 'motion_test.dart' as motion;

/// WCAG 2 relative luminance.
double luminance(Color color) {
  double channel(double value) => value <= 0.04045 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b);
}

double contrast(Color a, Color b) {
  final values = [luminance(a), luminance(b)]..sort();
  return (values[1] + 0.05) / (values[0] + 0.05);
}

void main() {
  // The token pairs used for text, checked in each theme.
  Map<String, (Color, Color)> themed(GColors c) => {
    'text / surface': (c.text, c.surface),
    'text / muted surface': (c.text, c.surfaceMuted),
    'muted text / surface': (c.textMuted, c.surface),
    'muted text / muted surface': (c.textMuted, c.surfaceMuted),
    'success text / success background': (c.successText, c.successBackground),
    'success text / surface': (c.successText, c.surface),
    'danger text / danger background': (c.dangerText, c.dangerBackground),
    'danger text / surface': (c.dangerText, c.surface),
    'brand text / accent soft': (c.brandText, c.accentSoft),
    'brand text / surface': (c.brandText, c.surface),
    'notice text / notice background': (c.noticeText, c.noticeBackground),
    'text / accent soft (InlineState message)': (c.text, c.accentSoft),
    'text / notice background (InlineState message)': (c.text, c.noticeBackground),
    'text / danger background': (c.text, c.dangerBackground),
    'on ink / ink (selected tab)': (c.onInk, c.ink),
    'white / announcement': (Colors.white, c.announcement),
    'night muted / announcement': (AppColors.nightMuted, c.announcement),
  };

  for (final (name, colors) in [('light', GColors.light), ('dark', GColors.dark)]) {
    test('$name: text colours meet normal-text contrast (4.5:1) on the surfaces they are used on', () {
      for (final MapEntry(key: pair, value: (foreground, background)) in themed(colors).entries) {
        expect(contrast(foreground, background), greaterThanOrEqualTo(4.5), reason: '$name $pair');
      }
    });
  }

  test('the fixed colours (the same in both themes) meet 4.5:1', () {
    const pairs = {
      'on brand / brand': (AppColors.onBrand, AppColors.brand),
      'white / finished sign': (Colors.white, AppColors.finished),
      'white / live sign': (Colors.white, AppColors.liveSign),
      'white / SOS': (Colors.white, AppColors.sos),
      'white / SOS active screen': (Colors.white, AppColors.sosActive),
      'white / SOS status card and not-sent screen': (Colors.white, AppColors.sosDeep),
      'night notice text / SOS active screen': (AppColors.nightNoticeText, AppColors.sosActive),
      'light danger text / white (Show on map on the SOS card)': (AppColors.lightDangerText, Colors.white),
      'light text / white (white cards that stay light)': (AppColors.lightText, Colors.white),
      'light muted text / white': (AppColors.lightTextMuted, Colors.white),
      'white / avatar on night': (Colors.white, AppColors.nightRaised),
      'white / night': (Colors.white, AppColors.night),
      'night muted / night': (AppColors.nightMuted, AppColors.night),
      'night muted / night card': (AppColors.nightMuted, AppColors.nightCard),
      'night muted / night raised': (AppColors.nightMuted, AppColors.nightRaised),
      'night brand text / night card': (AppColors.nightBrandText, AppColors.nightCard),
      'night notice text / night notice': (AppColors.nightNoticeText, AppColors.nightNotice),
    };
    for (final MapEntry(key: name, value: (foreground, background)) in pairs.entries) {
      expect(contrast(foreground, background), greaterThanOrEqualTo(4.5), reason: name);
    }
  });

  // The 12 pairs on the colour board (design page 74), by the board's names, in one theme.
  Map<String, (Color, Color)> board(GColors c) => {
    'Text on white': (c.text, c.surface),
    'Muted text on white': (c.textMuted, c.surface),
    'Muted text on mist': (c.textMuted, c.surfaceMuted),
    'White on brand': (Colors.white, AppColors.brand),
    'Brand text on soft': (c.brandText, c.accentSoft),
    'Live text on green': (c.successText, c.successBackground),
    'White on live sign': (Colors.white, AppColors.liveSign),
    'Notice text on amber': (c.noticeText, c.noticeBackground),
    'White on SOS': (Colors.white, AppColors.sos),
    'Danger text on soft red': (c.dangerText, c.dangerBackground),
    'Muted text on night': (AppColors.nightMuted, AppColors.nightCard),
    'Amber on night': (AppColors.nightNoticeText, AppColors.nightNotice),
  };

  test('the 12 pairs on the colour board (design page 74) pass 4.5:1 with the ratios the design states', () {
    const stated = {
      'Text on white': 19.3, 'Muted text on white': 6.7, 'Muted text on mist': 6.1, 'White on brand': 4.9,
      'Brand text on soft': 6.5, 'Live text on green': 5.5, 'White on live sign': 6.2, 'Notice text on amber': 7.3,
      'White on SOS': 5.2, 'Danger text on soft red': 6.1, 'Muted text on night': 9.2, 'Amber on night': 10.3,
    };
    final pairs = board(GColors.light);
    expect(pairs.keys, stated.keys);
    for (final MapEntry(key: name, value: (foreground, background)) in pairs.entries) {
      final ratio = contrast(foreground, background);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: name);
      expect(ratio, closeTo(stated[name]!, 0.1), reason: '$name: the board says ${stated[name]}');
    }
  });

  test('the same 12 pairs pass 4.5:1 with their dark values', () {
    for (final MapEntry(key: name, value: (foreground, background)) in board(GColors.dark).entries) {
      expect(contrast(foreground, background), greaterThanOrEqualTo(4.5), reason: 'dark $name');
    }
  });

  test('brand, SOS red, the road signs and the night family are the same in both themes', () {
    final light = buildTheme(Brightness.light), dark = buildTheme(Brightness.dark);
    expect(dark.colorScheme.primary, light.colorScheme.primary);
    expect(dark.colorScheme.primary, AppColors.brand);
    // Only the GColors tokens change; everything in AppColors is a constant.
    expect(light.extension<GColors>(), GColors.light);
    expect(dark.extension<GColors>(), GColors.dark);
  });

  test('white initials pass 4.5:1 on every avatar disc', () {
    for (final color in AppColors.avatars) {
      expect(contrast(Colors.white, color), greaterThanOrEqualTo(4.5), reason: '$color');
    }
  });

  test('white words on the dimmed welcome picture pass 4.5:1, even over its brightest sky', () {
    // welcome.svg's sky runs from #3A2B7C through #E0526A to #FFC36B; the scrim is night at 60%.
    for (final sky in const [Color(0xFF3A2B7C), Color(0xFFE0526A), Color(0xFFFFC36B)]) {
      final dimmed = Color.alphaBlend(AppColors.night.withValues(alpha: 0.6), sky);
      expect(contrast(Colors.white, dimmed), greaterThanOrEqualTo(4.5), reason: '$sky');
    }
  });

  test('the contrast helper matches known WCAG values', () {
    expect(contrast(Colors.black, Colors.white), closeTo(21, 0.01));
    expect(contrast(const Color(0xFF777777), Colors.white), closeTo(4.48, 0.01));
  });

  test('the type scale never goes below 12 and uses Barlow Condensed only for display, name, section and figure', () {
    const type = GText(GColors.light);
    final styles = [AppText.display, AppText.name, AppText.section, AppText.figure, AppText.title, AppText.body, AppText.button,
      type.muted, type.caption, type.greeting, AppText.label];
    for (final style in styles) {
      expect(style.fontSize, greaterThanOrEqualTo(12));
    }
    expect([AppText.display, AppText.name, AppText.section, AppText.figure].map((s) => (s.fontFamily, s.fontSize, s.fontWeight)), [
      ('BarlowCondensed', 42, FontWeight.w700), ('BarlowCondensed', 34, FontWeight.w700),
      ('BarlowCondensed', 23, FontWeight.w700), ('BarlowCondensed', 32, FontWeight.w700),
    ]);
    expect([AppText.title, AppText.body, AppText.button, type.muted, type.caption].map((s) => (s.fontFamily, s.fontSize, s.fontWeight)), [
      ('Montserrat', 15, FontWeight.w700), ('Montserrat', 15, FontWeight.w500), ('Montserrat', 16, FontWeight.w700),
      ('Montserrat', 13, FontWeight.w500), ('Montserrat', 12, FontWeight.w600),
    ]);
  });

  for (final (name, brightness, c) in [('light', Brightness.light, GColors.light), ('dark', Brightness.dark, GColors.dark)]) {
    test('$name: the theme takes every main colour from the tokens, not from a seed', () {
      final theme = buildTheme(brightness);
      final scheme = theme.colorScheme;
      expect(theme.brightness, brightness);
      expect(scheme.primary, AppColors.brand);
      expect(scheme.error, c.dangerText);
      expect(scheme.surface, c.surface);
      expect(scheme.onSurface, c.text);
      expect(scheme.onSurfaceVariant, c.textMuted);
      expect(scheme.outlineVariant, c.border);
      expect(scheme.surfaceContainerHighest, c.surfaceMuted);
      expect(theme.scaffoldBackgroundColor, c.surface);
      expect(theme.dialogTheme.backgroundColor, c.surface);
      expect(theme.bottomSheetTheme.backgroundColor, c.surface);
      expect(theme.popupMenuTheme.color, c.surface);
      expect(theme.appBarTheme.backgroundColor, c.surface);
      expect(theme.datePickerTheme.backgroundColor, c.surface);
      expect(theme.timePickerTheme.backgroundColor, c.surface);
      expect(theme.inputDecorationTheme.fillColor, c.surface);
      expect(theme.switchTheme.trackColor?.resolve({WidgetState.selected}), AppColors.brand);
      // A selected chip is ink with white in light, near-white with ink in dark.
      expect(theme.chipTheme.selectedColor, c.ink);
      expect(theme.chipTheme.checkmarkColor, c.onInk);
      expect(theme.filledButtonTheme.style?.minimumSize?.resolve({}), const Size.fromHeight(56));
      expect(theme.textButtonTheme.style?.foregroundColor?.resolve({}), c.brandText);
    });
  }

  test('a selected tab is near-white with dark text in the dark theme', () {
    expect(GColors.dark.ink, const Color(0xFFF5F7FA));
    expect(GColors.dark.onInk, const Color(0xFF0B0E14));
  });

  testWidgets('context.colors follows the theme, and LightOnly keeps the live, PTT and SOS screens light in dark mode',
      (tester) async {
    late GColors page, live;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: Builder(builder: (context) {
        page = context.colors;
        return LightOnly(child: Builder(builder: (context) {
          live = context.colors;
          return const SizedBox();
        }));
      })));
    expect(page, GColors.dark);
    expect(live, GColors.light);
  });

  test('white words on a poster pass 4.5:1 over every colour in every poster scene', () {
    for (final scene in roadScenes) {
      final svg = File(RideArt.poster(scene)).readAsStringSync();
      final colors = RegExp(r'#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{3})\b').allMatches(svg).map((m) {
        final hex = m.group(1)!.length == 3 ? m.group(1)!.split('').map((c) => '$c$c').join() : m.group(1)!;
        return Color(int.parse('FF$hex', radix: 16));
      }).toSet();
      expect(colors, isNotEmpty);
      for (final color in colors) {
        final dimmed = Color.alphaBlend(AppColors.night.withValues(alpha: posterScrim), color);
        expect(contrast(Colors.white, dimmed), greaterThanOrEqualTo(4.5), reason: '$scene: $color');
      }
    }
  });

  testWidgets('with animations disabled every moving piece is in its final place on the first frame and nothing runs',
      (tester) async {
    // Page 76: "With reduced motion on, everything appears in its final place, with no loops."
    PlateFlip.forgetSeen();
    final opened = <bool>[];
    Widget page() => MaterialApp(theme: buildTheme(Brightness.dark), darkTheme: buildTheme(Brightness.dark),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
      home: Scaffold(body: ListView(children: [
        SizedBox(width: 360, child: FormationStrip(communityId: 'c', riders: motion.crew, leader: motion.crew.first, total: 6)),
        for (var i = 0; i < 3; i++) RidePlate(ride: motion.ride(i), listIndex: i),
        const StatusChip(label: 'In Progress', tone: ChipTone.live, dot: true, breathe: true),
        Pulse.live(),
        Pulse(period: Motion.sosPeriod, color: AppColors.sos, child: const Text('SOS')),
        Builder(builder: (context) => TextButton(child: const Text('Open'), onPressed: () async =>
          opened.add(await showConfirmSheet(context, title: 'Leave this ride?', message: 'Your position stops.',
            confirmLabel: 'Leave ride', cancelLabel: 'Stay')))),
      ])));
    await tester.pumpWidget(page());
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.descendant(of: find.byType(PlateFlip), matching: find.byType(Transform)), findsNothing);
    final strip = tester.getTopLeft(find.byType(FormationStrip)).dx;
    final avatars = find.byType(MemberAvatar);
    expect(avatars, findsNWidgets(motion.crew.length));
    for (var i = 0; i < motion.crew.length; i++) {
      expect(tester.getTopLeft(avatars.at(i)).dx, greaterThanOrEqualTo(strip), reason: 'rider $i is on the road');
    }
    await tester.pump(Motion.livePeriod * 2);
    expect(tester.hasRunningAnimations, isFalse, reason: 'no loops');
    // A sheet is up on the next frame, in its final place (only the tap's own ink still spreads).
    await tester.tap(find.text('Open'));
    await tester.pump();
    final up = tester.getRect(find.text('Leave this ride?'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Leave this ride?')), up);
    await tester.tap(find.widgetWithText(TextButton, 'Stay'));
    await tester.pump();
    expect(opened, [false]);
    expect(find.text('Leave this ride?'), findsNothing);
  });
}
