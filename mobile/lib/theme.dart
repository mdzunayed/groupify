import 'package:material_ui/material_ui.dart';

/// Groupify design tokens (design/groupify-master-design-pages.pdf, pages 46–50).
///
/// One colour, one meaning (page 47):
/// - Blue: main actions, the rider's own marker and route, planned rides.
/// - Green: live now. Never "success".
/// - Solid red: SOS only. Delete, leave, end and resolve use [dangerText] on [dangerBackground].
/// - Amber: something is not working as usual (failed loads, sharing stopped, voice not connected).
/// - Ink: titles, selected tabs, chat announcements, live screens.
///
/// Every text colour passes 4.5:1 on the surface it is used on (test/theme_test.dart). [iconMuted] and [live] are for
/// icons, outlines and dots only, never text.
class AppColors {
  static const brand = Color(0xFF2563FF);
  static const onBrand = Colors.white;

  /// Blue text on [accentSoft] (plain [brand] is only 4.3:1 there).
  static const brandText = Color(0xFF1746D1);
  static const accentSoft = Color(0xFFEAF0FF);

  static const text = Color(0xFF0B0E14);
  static const textMuted = Color(0xFF545C69);

  /// Icons and outlines only, never text.
  static const iconMuted = Color(0xFF858C98);

  static const background = Colors.white;
  static const surface = Colors.white;
  static const surfaceMuted = Color(0xFFF2F4F7);
  static const border = Color(0xFFE1E6ED);

  /// The live dot. Dots only, never text.
  static const live = Color(0xFF22C55E);

  /// Live text and the green live sign.
  static const successText = Color(0xFF15703A);
  static const successBackground = Color(0xFFE3F6EA);

  /// Solid SOS red. Only SOS may use it.
  static const sos = Color(0xFFD9121F);

  /// The SOS active screen.
  static const sosActive = Color(0xFFA80D18);

  /// The status card on the SOS active screen (design page 39).
  static const sosDeep = Color(0xFF7E0A12);

  /// Delete, leave, end, resolve and field errors.
  static const dangerText = Color(0xFFB3121D);
  static const dangerBackground = Color(0xFFFDECEC);
  static const dangerBorder = Color(0xFFF5B5B5);

  /// Something is not working as usual.
  static const notice = Color(0xFFE08A00);
  static const noticeText = Color(0xFF7A4300);
  static const noticeBackground = Color(0xFFFFF3DA);

  /// The grey "Completed" sign.
  static const finished = Color(0xFF4A5362);

  /// Ink: titles, selected tabs, chat announcements.
  static const ink = text;

  // The night family: live screens, PTT and a future dark theme.
  static const night = Color(0xFF0B0E14);
  static const nightCard = Color(0xFF151A24);
  static const nightRaised = Color(0xFF212938);
  static const nightBorder = Color(0xFF384256);
  static const nightMuted = Color(0xFFB4BDCB);
  static const nightBrandText = Color(0xFF9DBBFF);
  static const nightRoute = Color(0xFF5B8CFF);
  static const nightNotice = Color(0xFF33270F);
  static const nightNoticeText = Color(0xFFFFD27A);

  /// The Leader's crown; an icon colour only, never text.
  static const crown = Color(0xFFF5A623);

  /// Initials discs for riders without a picture, picked by a stable hash of the account (design page 19). White text
  /// passes 4.5:1 on each.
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

/// Barlow Condensed carries names, dates and numbers; Montserrat everything you read or tap (page 48).
class AppText {
  static const barlow = 'BarlowCondensed';
  static const sans = 'Montserrat';

  static const display = TextStyle(fontFamily: barlow, fontSize: 42, height: 1.05, fontWeight: FontWeight.w700, color: AppColors.text);
  static const name = TextStyle(fontFamily: barlow, fontSize: 34, height: 1.1, fontWeight: FontWeight.w700, color: AppColors.text);
  static const section = TextStyle(fontFamily: barlow, fontSize: 23, height: 1.2, fontWeight: FontWeight.w700, color: AppColors.text);
  static const figure = TextStyle(fontFamily: barlow, fontSize: 32, height: 1.1, fontWeight: FontWeight.w700, color: AppColors.text);

  static const title = TextStyle(fontFamily: sans, fontSize: 15, height: 1.35, fontWeight: FontWeight.w700, color: AppColors.text);
  static const body = TextStyle(fontFamily: sans, fontSize: 15, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.text);
  static const button = TextStyle(fontFamily: sans, fontSize: 16, height: 1.25, fontWeight: FontWeight.w700);
  static const muted = TextStyle(fontFamily: sans, fontSize: 13, height: 1.45, fontWeight: FontWeight.w500, color: AppColors.textMuted);

  /// The smallest size in the app.
  static const caption = TextStyle(fontFamily: sans, fontSize: 12, height: 1.4, fontWeight: FontWeight.w600, color: AppColors.textMuted);

  /// "Good morning," above the name.
  static const greeting = TextStyle(fontFamily: sans, fontSize: 15, height: 1.4, fontWeight: FontWeight.w500, color: AppColors.textMuted);

  /// A bold Montserrat label, such as a state title or a menu row.
  static const label = TextStyle(fontFamily: sans, fontSize: 15, height: 1.35, fontWeight: FontWeight.w700, color: AppColors.text);
}

/// Button variants from the kit (page 49). Each is a [ButtonStyle] for the button class the widget already uses, so
/// finders that look buttons up by class keep working.
class GButtons {
  static const _shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.button)));

  /// The quiet choice beside a main action ("I'm going" beside "Start Ride"): accentSoft with brandText.
  static ButtonStyle quiet({Size minimumSize = const Size.fromHeight(56)}) => FilledButton.styleFrom(
    backgroundColor: AppColors.accentSoft, foregroundColor: AppColors.brandText,
    disabledBackgroundColor: AppColors.surfaceMuted, disabledForegroundColor: AppColors.textMuted,
    minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);

  /// Delete, leave, end and resolve: dangerText on dangerBackground. Never solid red.
  static ButtonStyle danger({Size minimumSize = const Size.fromHeight(56)}) => FilledButton.styleFrom(
    backgroundColor: AppColors.dangerBackground, foregroundColor: AppColors.dangerText,
    disabledBackgroundColor: AppColors.surfaceMuted, disabledForegroundColor: AppColors.textMuted,
    minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);

  /// Send SOS. SOS only.
  static ButtonStyle sos({Size minimumSize = const Size.fromHeight(56)}) => FilledButton.styleFrom(
    backgroundColor: AppColors.sos, foregroundColor: Colors.white,
    disabledBackgroundColor: AppColors.dangerBorder, disabledForegroundColor: Colors.white,
    minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);

  /// A secondary button on the night screens (PTT, live): nightRaised with white text.
  static ButtonStyle onNight({Size minimumSize = const Size.fromHeight(56)}) => FilledButton.styleFrom(
    backgroundColor: AppColors.nightRaised, foregroundColor: Colors.white,
    disabledBackgroundColor: AppColors.nightCard, disabledForegroundColor: AppColors.nightMuted,
    minimumSize: minimumSize, shape: _shape, textStyle: AppText.button, elevation: 0);

  /// An outlined look for a [TextButton] that must keep its class (dialog cancels).
  static ButtonStyle outlinedText({Size minimumSize = const Size(64, 48)}) => TextButton.styleFrom(
    foregroundColor: AppColors.text, minimumSize: minimumSize, shape: _shape.copyWith(side: const BorderSide(color: AppColors.border)),
    padding: const EdgeInsets.symmetric(horizontal: Space.lg), textStyle: AppText.button.copyWith(fontSize: 15));

  /// The danger look for a [TextButton] that must keep its class (dialog confirms).
  static ButtonStyle dangerText({Size minimumSize = const Size(64, 48)}) => TextButton.styleFrom(
    foregroundColor: AppColors.dangerText, backgroundColor: AppColors.dangerBackground,
    disabledForegroundColor: AppColors.textMuted, minimumSize: minimumSize, shape: _shape,
    padding: const EdgeInsets.symmetric(horizontal: Space.lg), textStyle: AppText.button.copyWith(fontSize: 15));
}

const _scheme = ColorScheme(
  brightness: Brightness.light,
  primary: AppColors.brand,
  onPrimary: AppColors.onBrand,
  primaryContainer: AppColors.accentSoft,
  onPrimaryContainer: AppColors.brandText,
  secondary: AppColors.brand,
  onSecondary: AppColors.onBrand,
  secondaryContainer: AppColors.accentSoft,
  onSecondaryContainer: AppColors.brandText,
  tertiary: AppColors.successText,
  onTertiary: Colors.white,
  tertiaryContainer: AppColors.successBackground,
  onTertiaryContainer: AppColors.successText,
  error: AppColors.dangerText,
  onError: Colors.white,
  errorContainer: AppColors.dangerBackground,
  onErrorContainer: AppColors.dangerText,
  surface: AppColors.surface,
  onSurface: AppColors.text,
  onSurfaceVariant: AppColors.textMuted,
  surfaceDim: AppColors.surfaceMuted,
  surfaceBright: AppColors.surface,
  surfaceContainerLowest: AppColors.surface,
  surfaceContainerLow: AppColors.surface,
  surfaceContainer: AppColors.surface,
  surfaceContainerHigh: AppColors.surfaceMuted,
  surfaceContainerHighest: AppColors.surfaceMuted,
  outline: AppColors.iconMuted,
  outlineVariant: AppColors.border,
  shadow: AppColors.ink,
  scrim: AppColors.ink,
  inverseSurface: AppColors.ink,
  onInverseSurface: Colors.white,
  inversePrimary: AppColors.nightBrandText,
  surfaceTint: Colors.transparent,
);

ThemeData buildTheme() {
  const buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.button)));
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.field), borderSide: BorderSide(color: color, width: width));

  final base = ThemeData(useMaterial3: true, fontFamily: AppText.sans, colorScheme: _scheme, scaffoldBackgroundColor: AppColors.background);
  return base.copyWith(
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme.apply(bodyColor: AppColors.text, displayColor: AppColors.text),
    iconTheme: const IconThemeData(color: AppColors.text, size: 24),
    dividerTheme: const DividerThemeData(color: AppColors.border, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.lg),
      border: field(AppColors.iconMuted),
      enabledBorder: field(AppColors.iconMuted),
      disabledBorder: field(AppColors.border),
      focusedBorder: field(AppColors.brand, 2),
      errorBorder: field(AppColors.dangerText),
      focusedErrorBorder: field(AppColors.dangerText, 2),
      labelStyle: AppText.muted,
      floatingLabelStyle: AppText.caption.copyWith(color: AppColors.text, fontWeight: FontWeight.w700),
      hintStyle: AppText.body.copyWith(color: AppColors.textMuted),
      errorStyle: AppText.caption.copyWith(color: AppColors.dangerText),
      helperStyle: AppText.caption,
      counterStyle: AppText.caption,
      prefixIconColor: AppColors.text,
      suffixIconColor: AppColors.textMuted,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: AppColors.brand, foregroundColor: AppColors.onBrand,
      disabledBackgroundColor: AppColors.border, disabledForegroundColor: AppColors.textMuted,
      minimumSize: const Size.fromHeight(56), shape: buttonShape, textStyle: AppText.button, elevation: 0)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.text, disabledForegroundColor: AppColors.textMuted, minimumSize: const Size.fromHeight(56),
      side: const BorderSide(color: AppColors.iconMuted), shape: buttonShape, textStyle: AppText.button)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.brandText,
      disabledForegroundColor: AppColors.textMuted, minimumSize: const Size(48, 44), textStyle: AppText.title)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: AppColors.text, minimumSize: const Size(44, 44))),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surface, selectedColor: AppColors.ink, disabledColor: AppColors.surfaceMuted,
      labelStyle: AppText.caption.copyWith(color: AppColors.text, fontWeight: FontWeight.w700),
      secondaryLabelStyle: AppText.caption.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
      side: const BorderSide(color: AppColors.border), shape: const StadiumBorder(), checkmarkColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? AppColors.surfaceMuted : Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? AppColors.border
          : s.contains(WidgetState.selected) ? AppColors.brand : AppColors.iconMuted),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent)),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brand : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: const BorderSide(color: AppColors.iconMuted, width: 1.5)),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.selected) ? AppColors.brand : AppColors.iconMuted)),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface, surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.poster)),
      titleTextStyle: AppText.section, contentTextStyle: AppText.body.copyWith(color: AppColors.textMuted),
      actionsPadding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl)),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface, surfaceTintColor: Colors.transparent, modalBackgroundColor: AppColors.surface,
      dragHandleColor: AppColors.iconMuted, dragHandleSize: Size(36, 4), showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.poster)))),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.ink, contentTextStyle: AppText.muted.copyWith(color: Colors.white),
      actionTextColor: AppColors.nightBrandText, behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field))),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surface, surfaceTintColor: Colors.transparent, textStyle: AppText.body,
      labelTextStyle: const WidgetStatePropertyAll(AppText.body),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field), side: const BorderSide(color: AppColors.border))),
    menuTheme: const MenuThemeData(style: MenuStyle(backgroundColor: WidgetStatePropertyAll(AppColors.surface),
      surfaceTintColor: WidgetStatePropertyAll(Colors.transparent))),
    appBarTheme: const AppBarThemeData(backgroundColor: AppColors.surface, foregroundColor: AppColors.text,
      surfaceTintColor: Colors.transparent, elevation: 0, titleTextStyle: AppText.section),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.brand, linearTrackColor: AppColors.surfaceMuted,
      circularTrackColor: Colors.transparent),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: AppColors.surface, surfaceTintColor: Colors.transparent, headerBackgroundColor: AppColors.ink,
      headerForegroundColor: Colors.white, todayForegroundColor: const WidgetStatePropertyAll(AppColors.brandText),
      todayBorder: const BorderSide(color: AppColors.brand),
      dayForegroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white
          : s.contains(WidgetState.disabled) ? AppColors.iconMuted : AppColors.text),
      dayBackgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brand : null),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.poster))),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: AppColors.surface, dialBackgroundColor: AppColors.surfaceMuted, dialHandColor: AppColors.brand,
      hourMinuteColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.accentSoft : AppColors.surfaceMuted),
      hourMinuteTextColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.brandText : AppColors.text),
      dayPeriodColor: AppColors.accentSoft, dayPeriodTextColor: AppColors.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.poster))),
    listTileTheme: const ListTileThemeData(iconColor: AppColors.text, textColor: AppColors.text, titleTextStyle: AppText.title,
      subtitleTextStyle: AppText.muted),
    tooltipTheme: TooltipThemeData(decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(Radii.sign)),
      textStyle: AppText.caption.copyWith(color: Colors.white)),
    textSelectionTheme: TextSelectionThemeData(cursorColor: AppColors.brand, selectionColor: AppColors.brand.withValues(alpha: 0.25),
      selectionHandleColor: AppColors.brand),
  );
}
