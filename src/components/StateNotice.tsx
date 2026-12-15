import type { ReactNode } from "react";
import { ActivityIndicator, StyleSheet, Text, View } from "react-native";

import { colors, fonts, radius, spacing, typography } from "../theme/tokens";
import { Icon } from "./Icon";

type StateNoticeProps = {
  title: string;
  message: string;
  kind?: "info" | "loading" | "error";
  fontsReady?: boolean;
  children?: ReactNode;
};

/** Present evidence supplied by the caller; never infer connectivity or data state. */
export function StateNotice({ title, message, kind = "info", fontsReady = true, children }: StateNoticeProps) {
  return (
    <View style={[styles.card, kind === "error" && styles.errorCard]}>
      <View style={styles.heading}>
        {kind === "loading" ? <ActivityIndicator accessible={false} color={colors.brand} /> : null}
        {kind === "error" && fontsReady ? <Icon name="warning" size={22} color={colors.danger} /> : null}
        <Text accessibilityRole="header" style={[styles.title, fontsReady && styles.titleFont]}>{title}</Text>
      </View>
      <Text
        accessibilityRole={kind === "error" ? "alert" : undefined}
        aria-busy={kind === "loading"}
        style={[styles.message, fontsReady && styles.bodyFont, kind === "error" && styles.error]}
      >{message}</Text>
      {children}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderColor: colors.border, borderWidth: 1, borderRadius: radius.xl, padding: spacing.xl, gap: spacing.sm },
  errorCard: { borderColor: colors.dangerBorder, backgroundColor: colors.dangerBackground },
  heading: { flexDirection: "row", alignItems: "center", gap: spacing.sm },
  title: { flex: 1, fontSize: 18, lineHeight: 24, color: colors.text, fontWeight: "700" },
  message: { fontSize: typography.bodySmall.fontSize, lineHeight: 22, color: colors.textMuted },
  titleFont: { fontFamily: fonts.bold, fontWeight: "normal" },
  bodyFont: { fontFamily: fonts.regular },
  error: { color: colors.dangerText },
});
