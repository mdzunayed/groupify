import { useRouter } from "expo-router";
import { Pressable, StyleSheet, Text, View } from "react-native";

import { colors, fonts, spacing } from "../theme/tokens";
import { Icon, type IconName } from "./Icon";

type Tab = "home" | "groups" | "rides" | "profile";
const tabs: { route: Tab; label: string; icon: IconName }[] = [
  { route: "home", label: "Home", icon: "home" },
  { route: "groups", label: "Groups", icon: "groups" },
  { route: "rides", label: "Rides", icon: "rides" },
  { route: "profile", label: "Profile", icon: "profile" },
];

export function BottomTabs({ active, bottomInset }: { active: Tab; bottomInset: number }) {
  const router = useRouter();
  return <View accessibilityRole="tablist" style={[styles.bar, { paddingBottom: Math.max(bottomInset, spacing.md) }]}>
    <View style={styles.inner}>
      {tabs.map(({ route, label, icon }) => {
        const selected = active === route;
        return <Pressable key={route} accessibilityRole="tab" accessibilityLabel={label}
          accessibilityState={{ selected }} onPress={() => { if (!selected) router.replace(`/${route}`); }}
          style={({ pressed }) => [styles.tab, pressed && styles.pressed]}>
          <Icon name={icon} size={26} color={selected ? colors.brand : colors.textMuted} />
          <Text style={[styles.label, selected && styles.labelActive]}>{label}</Text>
        </Pressable>;
      })}
    </View>
  </View>;
}

const styles = StyleSheet.create({
  bar: { backgroundColor: colors.surface, borderTopColor: colors.border, borderTopWidth: 1, paddingTop: spacing.sm, paddingHorizontal: spacing.sm },
  inner: { flexDirection: "row", width: "100%", maxWidth: 560, alignSelf: "center" },
  tab: { flex: 1, minHeight: 56, alignItems: "center", justifyContent: "center", gap: 2 },
  label: { fontFamily: fonts.semiBold, fontSize: 12, lineHeight: 16, color: colors.textMuted },
  labelActive: { fontFamily: fonts.bold, color: colors.brand },
  pressed: { opacity: 0.6 },
});
