import 'package:material_ui/material_ui.dart';

/// Groupify design tokens (design/groupify-master-design-pages-v2.pdf, pages 73–78).
///
/// One colour, one meaning (page 74):
/// - Blue: main actions, the rider's own marker and route, planned rides.
/// - Green: live now. Never "success".
/// - Solid red: SOS only. Delete, leave, end and resolve use dangerText on dangerBackground.
/// - Amber: something is not working as usual (failed loads, sharing stopped, voice not connected).
/// - Ink: titles, selected tabs, chat announcements, live screens.
///
/// Two kinds of token:
/// - [AppColors]: the same in both themes (brand, SOS red, the road signs, the night family of the live, PTT and SOS
///   screens). Constants.
/// - [GColors]: the tokens with a light and a dark value (surfaces, text, the soft backgrounds). Read them from the theme
///   with `context.colors`, so a screen follows the rider's light or dark setting.
///
/// Every text colour passes 4.5:1 on the surface it is used on, in both themes (test/theme_test.dart). iconMuted and
/// [AppColors.live] are for icons, outlines and dots only, never text.
class AppColors {
  static const brand = Color(0xFF2563FF);
  static const onBrand = Colors.white;

  /// The live dot. Dots only, never text.
  static const live = Color(0xFF22C55E);

  /// The green LIVE sign: white on it passes 4.5:1. The same in both themes, like every road sign.
  static const liveSign = Color(0xFF15703A);

  /// Solid SOS red. Only SOS may use it.
  static const sos = Color(0xFFD9121F);

  /// The SOS active screen.
  static const sosActive = Color(0xFFA80D18);

  /// The status card on the SOS active screen, and the screen while the SOS has not been sent yet (design page 50).
  static const sosDeep = Color(0xFF7E0A12);

  /// A disabled SOS button.
  static const sosDisabled = Color(0xFFF5B5B5);

  /// Something is not working as usual: amber icons and edges, never text.
  static const notice = Color(0xFFE08A00);

  /// The grey "Completed" sign.
  static const finished = Color(0xFF4A5362);

  // The night family: live screens, PTT and SOS, the same in both themes.
  static const night = Color(0xFF0B0E14);
  static const nightCard = Color(0xFF151A24);
  static const nightRaised = Color(0xFF212938);
  static const nightBorder = Color(0xFF384256);
  static const nightMuted = Color(0xFFB4BDCB);
  static const nightBrandText = Color(0xFF9DBBFF);
  static const nightRoute = Color(0xFF5B8CFF);
  static const nightNotice = Color(0xFF33270F);
  static const nightNoticeText = Color(0xFFFFD27A);

  /// Light-theme text and white, for the few places that are light in both themes (a white card on SOS red, a pin label
  /// on the light map tiles).
  static const lightText = Color(0xFF0B0E14);
  static const lightTextMuted = Color(0xFF545C69);
  static const lightDangerText = Color(0xFFB3121D);

  /// The Leader's crown; an icon colour only, never text.
  static const crown = Color(0xFFF5A623);

  /// Initials discs for riders without a picture, picked by a stable hash of the account (design page 19). White text
  /// passes 4.5:1 on each, in both themes.
  static const avatars = [
    Color(0xFF1E3A8A), Color(0xFF1F5E4A), Color(0xFF7A4300), Color(0xFF4C2F8F),
    Color(0xFF2B4A5E), Color(0xFF8A2A2A), Color(0xFF0D5C63),
  ];

  // Translucent helpers (shadows, halos and lines), never text.
  static const shadowSoft = Color(0x33000000);
  static const shadow = Color(0x40000000);
  static const shadowStrong = Color(0x66000000);
  static const nightGrid = Color(0x10FFFFFF);
  static const nightGlass = Color(0xF2151A24);
  static const routeHalo = Color(0x665B8CFF);
  static const sosHalo = Color(0x47D9121F);
  static const sosFill = Color(0x26D9121F);
  static const sosEdge = Color(0x80D9121F);
  static const onSosLine = Color(0x66FFFFFF);
  static const onSosEdge = Color(0x99FFFFFF);
}

/// The tokens that have a light and a dark value (design pages 74 and 78). Read them with `context.colors`.
@immutable
class GColors extends ThemeExtension<GColors> {
  const GColors({
    required this.surface, required this.surfaceMuted, required this.border,
    required this.text, required this.textMuted, required this.iconMuted,
    required this.accentSoft, required this.brandText,
    required this.successText, required this.successBackground,
    required this.noticeText, required this.noticeBackground,
    required this.dangerText, required this.dangerBackground, required this.dangerBorder,
    required this.ink, required this.onInk, required this.announcement, required this.poster,
  });

  final Color surface, surfaceMuted, border;
  final Color text, textMuted;

  /// Icons and outlines only, never text.
  final Color iconMuted;

  /// The soft blue fill, and blue text on it ([brandText]; plain brand is only 4.3:1 on light accentSoft).
  final Color accentSoft, brandText;

  /// Live text and its soft green background.
  final Color successText, successBackground;

  /// Something is not working as usual.
  final Color noticeText, noticeBackground;

  /// Delete, leave, end, resolve and field errors.
  final Color dangerText, dangerBackground, dangerBorder;

  /// A selected tab or chip, and the text on it: ink with white in light, near-white with ink in dark.
  final Color ink, onInk;

  /// A Leader's announcement card in chat; white text on it.
  final Color announcement;

  /// The block a poster sits on while it loads (design page 12).
  final Color poster;

  /// The page behind everything.
  Color get background => surface;

  static const light = GColors(
    surface: Color(0xFFFFFFFF), surfaceMuted: Color(0xFFF2F4F7), border: Color(0xFFE1E6ED),
    text: Color(0xFF0B0E14), textMuted: Color(0xFF545C69), iconMuted: Color(0xFF858C98),
    accentSoft: Color(0xFFEAF0FF), brandText: Color(0xFF1746D1),
    successText: Color(0xFF15703A), successBackground: Color(0xFFE3F6EA),
    noticeText: Color(0xFF7A4300), noticeBackground: Color(0xFFFFF3DA),
    dangerText: Color(0xFFB3121D), dangerBackground: Color(0xFFFDECEC), dangerBorder: Color(0xFFF5B5B5),
    ink: Color(0xFF0B0E14), onInk: Color(0xFFFFFFFF), announcement: Color(0xFF0B0E14), poster: Color(0xFFE1E6ED),
  );

  /// The same names after sunset (design pages 60–72): the surfaces turn to asphalt, the artwork stays.
  static const dark = GColors(
    surface: Color(0xFF151A24), surfaceMuted: Color(0xFF0B0E14), border: Color(0xFF2C3547),
    text: Color(0xFFF5F7FA), textMuted: Color(0xFFB4BDCB), iconMuted: Color(0xFF8E98A8),
    accentSoft: Color(0xFF1B2A52), brandText: Color(0xFF9DBBFF),
    successText: Color(0xFF6FE09B), successBackground: Color(0xFF12301F),
    noticeText: Color(0xFFFFD27A), noticeBackground: Color(0xFF33270F),
    dangerText: Color(0xFFFFA3A8), dangerBackground: Color(0xFF3A1519), dangerBorder: Color(0xFF7A2A30),
    ink: Color(0xFFF5F7FA), onInk: Color(0xFF0B0E14), announcement: Color(0xFF212938), poster: Color(0xFF212938),
  );

  @override
  GColors copyWith({Color? surface, Color? surfaceMuted, Color? border, Color? text, Color? textMuted, Color? iconMuted,
      Color? accentSoft, Color? brandText, Color? successText, Color? successBackground, Color? noticeText,
      Color? noticeBackground, Color? dangerText, Color? dangerBackground, Color? dangerBorder, Color? ink, Color? onInk,
      Color? announcement, Color? poster}) => GColors(
    surface: surface ?? this.surface, surfaceMuted: surfaceMuted ?? this.surfaceMuted, border: border ?? this.border,
    text: text ?? this.text, textMuted: textMuted ?? this.textMuted, iconMuted: iconMuted ?? this.iconMuted,
    accentSoft: accentSoft ?? this.accentSoft, brandText: brandText ?? this.brandText,
    successText: successText ?? this.successText, successBackground: successBackground ?? this.successBackground,
    noticeText: noticeText ?? this.noticeText, noticeBackground: noticeBackground ?? this.noticeBackground,
    dangerText: dangerText ?? this.dangerText, dangerBackground: dangerBackground ?? this.dangerBackground,
    dangerBorder: dangerBorder ?? this.dangerBorder, ink: ink ?? this.ink, onInk: onInk ?? this.onInk,
    announcement: announcement ?? this.announcement, poster: poster ?? this.poster,
  );

  @override
  GColors lerp(GColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return GColors(
      surface: l(surface, other.surface), surfaceMuted: l(surfaceMuted, other.surfaceMuted), border: l(border, other.border),
      text: l(text, other.text), textMuted: l(textMuted, other.textMuted), iconMuted: l(iconMuted, other.iconMuted),
      accentSoft: l(accentSoft, other.accentSoft), brandText: l(brandText, other.brandText),
      successText: l(successText, other.successText), successBackground: l(successBackground, other.successBackground),
      noticeText: l(noticeText, other.noticeText), noticeBackground: l(noticeBackground, other.noticeBackground),
      dangerText: l(dangerText, other.dangerText), dangerBackground: l(dangerBackground, other.dangerBackground),
      dangerBorder: l(dangerBorder, other.dangerBorder), ink: l(ink, other.ink), onInk: l(onInk, other.onInk),
      announcement: l(announcement, other.announcement), poster: l(poster, other.poster),
    );
  }
}

/// Spacing scale: 4, 8, 12, 16, 20, 24, 32.
class Space {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0, xxl = 32.0;
  static const lgPlus = 20.0;
}

/// Radii: 8 signs, 14 fields, 16 buttons, 20 cards, 28 posters and sheets.
class Radii {
  static const sign = 8.0, field = 14.0, button = 16.0, card = 20.0, poster = 28.0;

  // Shorter names used across the screens.
  static const sm = sign, md = field, lg = button, xl = card, xxl = poster;
}

/// Barlow Condensed carries names, dates and numbers; Montserrat everything you read or tap (page 75).
///
/// These styles have no colour: text takes the theme's text colour from the page it sits on. Muted text, captions and the
/// greeting need the theme's muted colour, so they come from `context.type`.
class AppText {
  static const barlow = 'BarlowCondensed';
  static const sans = 'Montserrat';

  static const display = TextStyle(fontFamily: barlow, fontSize: 42, height: 1.05, fontWeight: FontWeight.w700);
  static const name = TextStyle(fontFamily: barlow, fontSize: 34, height: 1.1, fontWeight: FontWeight.w700);
  static const section = TextStyle(fontFamily: barlow, fontSize: 23, height: 1.2, fontWeight: FontWeight.w700);
  static const figure = TextStyle(fontFamily: barlow, fontSize: 32, height: 1.1, fontWeight: FontWeight.w700);

  static const title = TextStyle(fontFamily: sans, fontSize: 15, height: 1.35, fontWeight: FontWeight.w700);
  static const body = TextStyle(fontFamily: sans, fontSize: 15, height: 1.5, fontWeight: FontWeight.w500);
  static const button = TextStyle(fontFamily: sans, fontSize: 16, height: 1.25, fontWeight: FontWeight.w700);

  /// A bold Montserrat label, such as a state title or a menu row.
  static const label = TextStyle(fontFamily: sans, fontSize: 15, height: 1.35, fontWeight: FontWeight.w700);
}

/// The styles that carry a theme colour: muted text, captions and the greeting. Read them with `context.type`.
class GText {
  const GText(this.colors);
  final GColors colors;

  static const _muted = TextStyle(fontFamily: AppText.sans, fontSize: 13, height: 1.45, fontWeight: FontWeight.w500);
  static const _caption = TextStyle(fontFamily: AppText.sans, fontSize: 12, height: 1.4, fontWeight: FontWeight.w600);
  static const _greeting = TextStyle(fontFamily: AppText.sans, fontSize: 15, height: 1.4, fontWeight: FontWeight.w500);

  TextStyle get muted => _muted.copyWith(color: colors.textMuted);

  /// The smallest size in the app.
  TextStyle get caption => _caption.copyWith(color: colors.textMuted);

  /// "Good morning," above the name.
  TextStyle get greeting => _greeting.copyWith(color: colors.textMuted);
}

/// `context.colors` and `context.type`: the theme's tokens for the page this widget is on.
extension GroupifyThemeContext on BuildContext {
  GColors get colors => Theme.of(this).extension<GColors>() ?? GColors.light;
  GText get type => GText(colors);
}

/// Button variants from the kit (page 77). Each is a [ButtonStyle] for the button class the widget already uses, so
/// finders that look buttons up by class keep working.
class GButtons {
  static const _shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.button)));

  /// The quiet choice beside a main action ("I'm going" beside "Start Ride"): accentSoft with brandText.
  static ButtonStyle quiet(BuildContext context, {Size minimumSize = const Size.fromHeight(56)}) {
    final c = context.colors;
    return FilledButton.styleFrom(
      backgroundColor: c.accentSoft, foregroundColor: c.brandText,
      disabledBackgroundColor: c.surfaceMuted, disabledForegroundColor: c.textMuted,
      minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);
  }

  /// Delete, leave, end and resolve: dangerText on dangerBackground. Never solid red.
  static ButtonStyle danger(BuildContext context, {Size minimumSize = const Size.fromHeight(56)}) {
    final c = context.colors;
    return FilledButton.styleFrom(
      backgroundColor: c.dangerBackground, foregroundColor: c.dangerText,
      disabledBackgroundColor: c.surfaceMuted, disabledForegroundColor: c.textMuted,
      minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);
  }

  /// Send SOS. SOS only, and the same in both themes.
  static ButtonStyle sos({Size minimumSize = const Size.fromHeight(56)}) => FilledButton.styleFrom(
    backgroundColor: AppColors.sos, foregroundColor: Colors.white,
    disabledBackgroundColor: AppColors.sosDisabled, disabledForegroundColor: Colors.white,
    minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);

  /// A secondary button on the night screens (PTT, live): nightRaised with white text.
  static ButtonStyle onNight({Size minimumSize = const Size.fromHeight(56)}) => FilledButton.styleFrom(
    backgroundColor: AppColors.nightRaised, foregroundColor: Colors.white,
    disabledBackgroundColor: AppColors.nightCard, disabledForegroundColor: AppColors.nightMuted,
    minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);

  /// An outlined look for a [TextButton] that must keep its class (sheet and dialog cancels).
  static ButtonStyle outlinedText(BuildContext context, {Size minimumSize = const Size(64, 48)}) {
    final c = context.colors;
    return TextButton.styleFrom(
      foregroundColor: c.text, minimumSize: minimumSize, shape: _shape.copyWith(side: BorderSide(color: c.iconMuted)),
      padding: const EdgeInsets.symmetric(horizontal: Space.lg), textStyle: AppText.button.copyWith(fontSize: 15));
  }

  /// The danger look for a [TextButton] that must keep its class (sheet and dialog confirms).
  static ButtonStyle dangerText(BuildContext context, {Size minimumSize = const Size(64, 48)}) {
    final c = context.colors;
    return TextButton.styleFrom(
      foregroundColor: c.dangerText, backgroundColor: c.dangerBackground,
      disabledForegroundColor: c.textMuted, minimumSize: minimumSize, shape: _shape,
      padding: const EdgeInsets.symmetric(horizontal: Space.lg), textStyle: AppText.button.copyWith(fontSize: 15));
  }
}

ColorScheme _scheme(Brightness brightness, GColors c) => ColorScheme(
  brightness: brightness,
  primary: AppColors.brand,
  onPrimary: AppColors.onBrand,
  primaryContainer: c.accentSoft,
  onPrimaryContainer: c.brandText,
  secondary: AppColors.brand,
  onSecondary: AppColors.onBrand,
  secondaryContainer: c.accentSoft,
  onSecondaryContainer: c.brandText,
  tertiary: c.successText,
  onTertiary: brightness == Brightness.light ? Colors.white : AppColors.night,
  tertiaryContainer: c.successBackground,
  onTertiaryContainer: c.successText,
  error: c.dangerText,
  onError: brightness == Brightness.light ? Colors.white : AppColors.night,
  errorContainer: c.dangerBackground,
  onErrorContainer: c.dangerText,
  surface: c.surface,
  onSurface: c.text,
  onSurfaceVariant: c.textMuted,
  surfaceDim: c.surfaceMuted,
  surfaceBright: c.surface,
  surfaceContainerLowest: c.surface,
  surfaceContainerLow: c.surface,
  surfaceContainer: c.surface,
  surfaceContainerHigh: c.surfaceMuted,
  surfaceContainerHighest: c.surfaceMuted,
  outline: c.iconMuted,
  outlineVariant: c.border,
  shadow: AppColors.night,
  scrim: AppColors.night,
  inverseSurface: c.ink,
  onInverseSurface: c.onInk,
  inversePrimary: brightness == Brightness.light ? AppColors.nightBrandText : AppColors.brand,
  surfaceTint: Colors.transparent,
);

/// The app theme for [brightness]: every colour from the tokens, never from a seed.
ThemeData buildTheme([Brightness brightness = Brightness.light]) {
  final c = brightness == Brightness.light ? GColors.light : GColors.dark;
  final type = GText(c);
  const buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.button)));
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.field), borderSide: BorderSide(color: color, width: width));
  // Snackbars and tooltips stay ink in light; in dark they are a raised card, so they still stand off the page.
  final toast = brightness == Brightness.light ? AppColors.night : AppColors.nightRaised;

  final base = ThemeData(useMaterial3: true, brightness: brightness, fontFamily: AppText.sans,
    colorScheme: _scheme(brightness, c), scaffoldBackgroundColor: c.background, canvasColor: c.surface,
    extensions: [c]);
  return base.copyWith(
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme.apply(bodyColor: c.text, displayColor: c.text),
    iconTheme: IconThemeData(color: c.text, size: 24),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: c.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.lg),
      border: field(c.iconMuted),
      enabledBorder: field(c.iconMuted),
      disabledBorder: field(c.border),
      focusedBorder: field(AppColors.brand, 2),
      errorBorder: field(c.dangerText),
      focusedErrorBorder: field(c.dangerText, 2),
      labelStyle: type.muted,
      floatingLabelStyle: type.caption.copyWith(color: c.text, fontWeight: FontWeight.w700),
      hintStyle: AppText.body.copyWith(color: c.textMuted),
      errorStyle: type.caption.copyWith(color: c.dangerText),
      helperStyle: type.caption,
      counterStyle: type.caption,
      prefixIconColor: c.text,
      suffixIconColor: c.textMuted,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: AppColors.brand, foregroundColor: AppColors.onBrand,
      disabledBackgroundColor: c.border, disabledForegroundColor: c.textMuted,
      minimumSize: const Size.fromHeight(56), shape: buttonShape, textStyle: AppText.button, elevation: 0)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: c.text, disabledForegroundColor: c.textMuted, minimumSize: const Size.fromHeight(56),
      side: BorderSide(color: c.iconMuted), shape: buttonShape, textStyle: AppText.button)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: c.brandText,
      disabledForegroundColor: c.textMuted, minimumSize: const Size(48, 44), textStyle: AppText.title)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.text, minimumSize: const Size(44, 44))),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface, selectedColor: c.ink, disabledColor: c.surfaceMuted,
      labelStyle: type.caption.copyWith(color: c.text, fontWeight: FontWeight.w700),
      secondaryLabelStyle: type.caption.copyWith(color: c.onInk, fontWeight: FontWeight.w700),
      side: BorderSide(color: c.border), shape: const StadiumBorder(), checkmarkColor: c.onInk,
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.surfaceMuted : Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? c.border
          : s.contains(WidgetState.selected) ? AppColors.brand : c.iconMuted),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent)),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brand : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: BorderSide(color: c.iconMuted, width: 1.5)),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.selected) ? AppColors.brand : c.iconMuted)),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface, surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.poster)),
      titleTextStyle: AppText.section.copyWith(color: c.text), contentTextStyle: AppText.body.copyWith(color: c.textMuted),
      actionsPadding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl)),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface, surfaceTintColor: Colors.transparent, modalBackgroundColor: c.surface,
      dragHandleColor: c.iconMuted, dragHandleSize: const Size(36, 4), showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.poster)))),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: toast, contentTextStyle: type.muted.copyWith(color: Colors.white),
      actionTextColor: AppColors.nightBrandText, behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field))),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface, surfaceTintColor: Colors.transparent, textStyle: AppText.body.copyWith(color: c.text),
      labelTextStyle: WidgetStatePropertyAll(AppText.body.copyWith(color: c.text)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field), side: BorderSide(color: c.border))),
    menuTheme: MenuThemeData(style: MenuStyle(backgroundColor: WidgetStatePropertyAll(c.surface),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent))),
    appBarTheme: AppBarThemeData(backgroundColor: c.surface, foregroundColor: c.text,
      surfaceTintColor: Colors.transparent, elevation: 0, titleTextStyle: AppText.section.copyWith(color: c.text)),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: AppColors.brand, linearTrackColor: c.surfaceMuted,
      circularTrackColor: Colors.transparent),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.surface, surfaceTintColor: Colors.transparent, headerBackgroundColor: c.ink,
      headerForegroundColor: c.onInk, todayForegroundColor: WidgetStatePropertyAll(c.brandText),
      todayBorder: const BorderSide(color: AppColors.brand),
      dayForegroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white
          : s.contains(WidgetState.disabled) ? c.iconMuted : c.text),
      dayBackgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brand : null),
      yearForegroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : c.text),
      yearBackgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brand : null),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.poster))),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: c.surface, dialBackgroundColor: c.surfaceMuted, dialHandColor: AppColors.brand,
      dialTextColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : c.text),
      hourMinuteColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? c.accentSoft : c.surfaceMuted),
      hourMinuteTextColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? c.brandText : c.text),
      dayPeriodColor: c.accentSoft, dayPeriodTextColor: c.text, entryModeIconColor: c.text,
      helpTextStyle: type.caption.copyWith(color: c.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.poster))),
    listTileTheme: ListTileThemeData(iconColor: c.text, textColor: c.text, titleTextStyle: AppText.title.copyWith(color: c.text),
      subtitleTextStyle: type.muted),
    tooltipTheme: TooltipThemeData(decoration: BoxDecoration(color: toast, borderRadius: BorderRadius.circular(Radii.sign)),
      textStyle: type.caption.copyWith(color: Colors.white)),
    textSelectionTheme: TextSelectionThemeData(cursorColor: AppColors.brand, selectionColor: AppColors.brand.withValues(alpha: 0.25),
      selectionHandleColor: AppColors.brand),
  );
}

/// Draws [child] in the light theme whatever the rider's setting. The live, PTT and SOS active screens look the same in
/// both themes (design page 78), and so do the sheets they open.
class LightOnly extends StatelessWidget {
  const LightOnly({super.key, required this.child});
  final Widget child;

  static final _light = buildTheme(Brightness.light);

  @override
  Widget build(BuildContext context) => Theme(data: _light, child: child);
}
