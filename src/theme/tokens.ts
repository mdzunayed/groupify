/** Groupify's light theme: calm surfaces with the existing blue brand accent. */
export const colors = {
  brand: "#2563FF",
  onBrand: "#FFFFFF",
  text: "#18212F",
  textMuted: "#526071",
  background: "#F7F6F2",
  surface: "#FFFFFF",
  surfaceMuted: "#EEF1F4",
  accentSoft: "#E8EEFF",
  border: "#DCE1E7",
  successText: "#166534",
  successBackground: "#DCFCE7",
  warningText: "#92400E",
  warningBackground: "#FEF3C7",
  dangerText: "#B91C1C",
  dangerBackground: "#FEE2E2",
  infoText: "#075985",
  infoBackground: "#E0F2FE",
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
  sm: 4,
  md: 8,
  lg: 12,
  xl: 16,
  xxl: 24,
  pill: 999,
} as const;

export const typography = {
  family: "Inter_400Regular",
  display: { fontSize: 40, lineHeight: 44, fontFamily: "serif", fontWeight: "700" as const },
  heading1: { fontSize: 32, lineHeight: 40, fontFamily: "Inter_700Bold" },
  heading2: { fontSize: 24, lineHeight: 32, fontFamily: "Inter_600SemiBold" },
  heading3: { fontSize: 20, lineHeight: 28, fontFamily: "Inter_600SemiBold" },
  body: { fontSize: 16, lineHeight: 24, fontFamily: "Inter_400Regular" },
  bodySmall: { fontSize: 14, lineHeight: 20, fontFamily: "Inter_400Regular" },
  caption: { fontSize: 12, lineHeight: 16, fontFamily: "Inter_500Medium" },
} as const;
