import type { ReactNode } from "react";
import { StyleSheet, Text, View } from "react-native";

import { colors, spacing, typography } from "../theme/tokens";
import { IconButton } from "./IconButton";

/** Large tab title with optional back action and trailing actions, as on the Rides/Groups/Profile designs. */
export function ScreenHeader({ title, subtitle, onBack, backLabel = "Back", actions }:
  { title: string; subtitle?: string; onBack?: () => void; backLabel?: string; actions?: ReactNode }) {
  return <View style={styles.row}>
    {onBack ? <IconButton icon="back" label={backLabel} onPress={onBack} style={styles.back} /> : null}
    <View style={styles.copy}>
      <Text accessibilityRole="header" style={[styles.title, onBack && styles.compactTitle]}>{title}</Text>
      {subtitle ? <Text style={styles.subtitle}>{subtitle}</Text> : null}
    </View>
    {actions ? <View style={styles.actions}>{actions}</View> : null}
  </View>;
}

const styles = StyleSheet.create({
  row: { flexDirection: "row", alignItems: "center", gap: spacing.sm, minHeight: 56 },
  back: { marginLeft: -spacing.md },
  copy: { flex: 1, gap: spacing.xs },
  title: { ...typography.display, color: colors.text },
  compactTitle: { fontSize: 26, lineHeight: 34 },
  subtitle: { ...typography.bodySmall, color: colors.textMuted },
  actions: { flexDirection: "row", alignItems: "center", gap: spacing.xs, marginRight: -spacing.sm },
});
