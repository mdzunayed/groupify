import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/theme.dart';
import 'package:material_ui/material_ui.dart';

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
  test('text colours meet normal-text contrast (4.5:1) on the surfaces they are used on', () {
    const pairs = {
      'on brand / brand': (AppColors.onBrand, AppColors.brand),
      'text / background': (AppColors.text, AppColors.background),
      'text / surface': (AppColors.text, AppColors.surface),
      'text / muted surface': (AppColors.text, AppColors.surfaceMuted),
      'muted text / background': (AppColors.textMuted, AppColors.background),
      'muted text / surface': (AppColors.textMuted, AppColors.surface),
      'muted text / muted surface': (AppColors.textMuted, AppColors.surfaceMuted),
      'brand / background': (AppColors.brand, AppColors.background),
      'success text / success background': (AppColors.successText, AppColors.successBackground),
      'danger text / danger background': (AppColors.dangerText, AppColors.dangerBackground),
      'danger text / surface': (AppColors.dangerText, AppColors.surface),
      'brand text / accent soft': (AppColors.brandText, AppColors.accentSoft),
      'notice text / notice background': (AppColors.noticeText, AppColors.noticeBackground),
      'white / finished sign': (Colors.white, AppColors.finished),
      'white / live sign': (Colors.white, AppColors.successText),
      'white / SOS': (Colors.white, AppColors.sos),
      'white / SOS active screen': (Colors.white, AppColors.sosActive),
      'white / SOS status card': (Colors.white, AppColors.sosDeep),
      'night notice text / SOS active screen': (AppColors.nightNoticeText, AppColors.sosActive),
      'danger text / white (Show on map on the SOS card)': (AppColors.dangerText, Colors.white),
      'white / SOS (banner, marker label)': (Colors.white, AppColors.sos),
      'white / avatar on night': (Colors.white, AppColors.nightRaised),
      'notice text / white (unsent chat)': (AppColors.noticeText, Colors.white),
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

  test('the 12 pairs on the colour board (design page 47) pass 4.5:1 with the ratios the design states', () {
    const board = <String, (Color, Color, double)>{
      'Text on white': (AppColors.text, AppColors.surface, 19.3),
      'Muted text on white': (AppColors.textMuted, AppColors.surface, 6.7),
      'Muted text on mist': (AppColors.textMuted, AppColors.surfaceMuted, 6.1),
      'White on brand': (Colors.white, AppColors.brand, 4.9),
      'Brand text on soft': (AppColors.brandText, AppColors.accentSoft, 6.5),
      'Live text on green': (AppColors.successText, AppColors.successBackground, 5.5),
      'White on live sign': (Colors.white, AppColors.successText, 6.2),
      'Notice text on amber': (AppColors.noticeText, AppColors.noticeBackground, 7.3),
      'White on SOS': (Colors.white, AppColors.sos, 5.2),
      'Danger text on soft red': (AppColors.dangerText, AppColors.dangerBackground, 6.1),
      'Muted text on night': (AppColors.nightMuted, AppColors.nightCard, 9.2),
      'Amber on night': (AppColors.nightNoticeText, AppColors.nightNotice, 10.3),
    };
    for (final MapEntry(key: name, value: (foreground, background, stated)) in board.entries) {
      final ratio = contrast(foreground, background);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: name);
      expect(ratio, closeTo(stated, 0.1), reason: '$name: the board says $stated');
    }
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
    const styles = [AppText.display, AppText.name, AppText.section, AppText.figure, AppText.title, AppText.body, AppText.button,
      AppText.muted, AppText.caption, AppText.greeting, AppText.label];
    for (final style in styles) {
      expect(style.fontSize, greaterThanOrEqualTo(12));
    }
    expect([AppText.display, AppText.name, AppText.section, AppText.figure].map((s) => (s.fontFamily, s.fontSize, s.fontWeight)), [
      ('BarlowCondensed', 42, FontWeight.w700), ('BarlowCondensed', 34, FontWeight.w700),
      ('BarlowCondensed', 23, FontWeight.w700), ('BarlowCondensed', 32, FontWeight.w700),
    ]);
    expect([AppText.title, AppText.body, AppText.button, AppText.muted, AppText.caption].map((s) => (s.fontFamily, s.fontSize, s.fontWeight)), [
      ('Montserrat', 15, FontWeight.w700), ('Montserrat', 15, FontWeight.w500), ('Montserrat', 16, FontWeight.w700),
      ('Montserrat', 13, FontWeight.w500), ('Montserrat', 12, FontWeight.w600),
    ]);
  });

  test('the theme takes every main colour from the tokens, not from a seed', () {
    final theme = buildTheme();
    final scheme = theme.colorScheme;
    expect(scheme.primary, AppColors.brand);
    expect(scheme.error, AppColors.dangerText);
    expect(scheme.surface, AppColors.surface);
    expect(scheme.onSurface, AppColors.text);
    expect(scheme.onSurfaceVariant, AppColors.textMuted);
    expect(scheme.outlineVariant, AppColors.border);
    expect(scheme.surfaceContainerHighest, AppColors.surfaceMuted);
    expect(theme.snackBarTheme.backgroundColor, AppColors.ink);
    expect(theme.dialogTheme.backgroundColor, AppColors.surface);
    expect(theme.bottomSheetTheme.backgroundColor, AppColors.surface);
    expect(theme.popupMenuTheme.color, AppColors.surface);
    expect(theme.switchTheme.trackColor?.resolve({WidgetState.selected}), AppColors.brand);
    expect(theme.chipTheme.selectedColor, AppColors.ink);
    expect(theme.filledButtonTheme.style?.minimumSize?.resolve({}), const Size.fromHeight(56));
  });
}
