import { useRouter } from "expo-router";
import { Pressable, StyleSheet, Text, View } from "react-native";

import { colors, radius, spacing, typography } from "../theme/tokens";

type Tab = "home" | "rides" | "profile";
const tabs: { route: Tab; label: string }[] = [
  { route: "home", label: "Home" },
  { route: "rides", label: "Rides" },
  { route: "profile", label: "Profile" },
];

export function BottomTabs({ active, bottomInset }: { active: Tab; bottomInset: number }) {
  const router = useRouter();
  return <View accessibilityRole="tablist" style={[styles.bar, { paddingBottom: Math.max(bottomInset, spacing.md) }]}>
    <View style={styles.inner}>
    {tabs.map(({ route, label }) => <Pressable key={route} accessibilityRole="tab" accessibilityLabel={label}
      accessibilityState={{ selected: active === route }} onPress={() => { if (active !== route) router.replace(`/${route}`); }}
      style={({ pressed }) => [styles.tab, pressed && styles.pressed]}>
      <View style={[styles.mark, active === route && styles.markActive]} />
      <Text style={[styles.label, active === route && styles.labelActive]}>{label}</Text>
    </Pressable>)}
    </View>
  </View>;
}

const styles = StyleSheet.create({
  bar: { flexDirection: "row", justifyContent: "center", backgroundColor: colors.surface, borderTopColor: colors.border, borderTopWidth: 1, paddingTop: spacing.sm, paddingHorizontal: spacing.md },
  inner: { flexDirection: "row", width: "100%", maxWidth: 520, alignSelf: "center" },
  tab: { flex: 1, minHeight: 50, alignItems: "center", justifyContent: "center", gap: spacing.xs, borderRadius: radius.lg },
  mark: { width: 18, height: 3, borderRadius: radius.pill, backgroundColor: "transparent" },
  markActive: { backgroundColor: colors.brand },
  label: { ...typography.caption, color: colors.textMuted },
  labelActive: { color: colors.brand, fontFamily: "Inter_700Bold" },
  pressed: { backgroundColor: colors.accentSoft },
});
