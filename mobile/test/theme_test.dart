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
      'text / canvas': (AppColors.text, AppColors.canvas),
      'text / muted surface': (AppColors.text, AppColors.surfaceMuted),
      'muted text / background': (AppColors.textMuted, AppColors.background),
      'muted text / surface': (AppColors.textMuted, AppColors.surface),
      'muted text / canvas': (AppColors.textMuted, AppColors.canvas),
      'muted text / muted surface': (AppColors.textMuted, AppColors.surfaceMuted),
      'brand / background': (AppColors.brand, AppColors.background),
      'success text / success background': (AppColors.successText, AppColors.successBackground),
      'danger text / danger background': (AppColors.dangerText, AppColors.dangerBackground),
    };
    for (final MapEntry(key: name, value: (foreground, background)) in pairs.entries) {
      expect(contrast(foreground, background), greaterThanOrEqualTo(4.5), reason: name);
    }
  });

  test('the contrast helper matches known WCAG values', () {
    expect(contrast(Colors.black, Colors.white), closeTo(21, 0.01));
    expect(contrast(const Color(0xFF777777), Colors.white), closeTo(4.48, 0.01));
  });
}
