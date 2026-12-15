/**
 * Groupify design system (see design/Groupify app screens-page by page/14. Design System Groupify.png).
 * Palette: Primary #0B0B0D, Surface #1F2329, Muted #8A8F98, Border #E5E7EB, Background #F8FAFC, Accent #2563FF.
 * Text colors are kept at WCAG AA (4.5:1) against their surfaces; the design's Muted swatch is used
 * for icons, inactive marks and decoration, never for running text on white.
 */
export const colors = {
  brand: "#2563FF",
  brandPressed: "#1D4FD8",
  onBrand: "#FFFFFF",
  text: "#0B0B0D",
  textMuted: "#5B6069",
  iconMuted: "#8A8F98",
  background: "#FFFFFF",
  surface: "#FFFFFF",
  surfaceMuted: "#F1F3F6",
  canvas: "#F8FAFC",
  accentSoft: "#EEF3FF",
  border: "#E5E7EB",
  successText: "#15803D",
  successBackground: "#E8F7EE",
  successDot: "#22C55E",
  warningText: "#92400E",
  warningBackground: "#FEF3C7",
  dangerText: "#B91C1C",
  danger: "#DC2626",
  dangerBackground: "#FEF2F2",
  dangerBorder: "#FCA5A5",
  infoText: "#075985",
  infoBackground: "#E0F2FE",
  // Dark surfaces used by the splash, onboarding, live ride, push-to-talk and SOS screens.
  ink: "#0B0B0D",
  inkSurface: "#1F2329",
  inkRaised: "#2A2F37",
  inkBorder: "#353B45",
  onInk: "#FFFFFF",
  onInkMuted: "#C4C8CF",
  /** Accent for links and small text on ink; #2563FF itself is below 4.5:1 there. */
  brandOnInk: "#7EA2FF",
  splash: "#111317",
} as const;

export const spacing = {
  xs: 4,
  sm: 8,
  md: 12,
  lg: 16,
  xl: 24,
  xxl: 32,
  xxxl: 40,
} as const;

export const radius = {
  sm: 8,
  md: 12,
  lg: 16,
  xl: 20,
  xxl: 24,
  pill: 999,
} as const;

/** Montserrat weights loaded by the root layout. */
export const fonts = {
  regular: "Montserrat_400Regular",
  medium: "Montserrat_500Medium",
  semiBold: "Montserrat_600SemiBold",
  bold: "Montserrat_700Bold",
  extraBold: "Montserrat_800ExtraBold",
  italic: "Montserrat_500Medium_Italic",
} as const;

export const typography = {
  family: fonts.regular,
  /** Screen titles such as "Rides", "Groups" and "Profile". */
  display: { fontSize: 34, lineHeight: 42, fontFamily: fonts.extraBold },
  heading1: { fontSize: 32, lineHeight: 40, fontFamily: fonts.bold },
  heading2: { fontSize: 24, lineHeight: 32, fontFamily: fonts.semiBold },
  heading3: { fontSize: 20, lineHeight: 28, fontFamily: fonts.semiBold },
  title: { fontSize: 17, lineHeight: 24, fontFamily: fonts.bold },
  body: { fontSize: 16, lineHeight: 24, fontFamily: fonts.regular },
  bodySmall: { fontSize: 14, lineHeight: 20, fontFamily: fonts.regular },
  caption: { fontSize: 12, lineHeight: 16, fontFamily: fonts.medium },
  label: { fontSize: 15, lineHeight: 20, fontFamily: fonts.bold },
} as const;

export const iconSize = { sm: 20, md: 24, lg: 28 } as const;
