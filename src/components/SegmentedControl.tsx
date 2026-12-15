import { Pressable, StyleSheet, Text, View } from "react-native";

import { colors, fonts, radius, spacing } from "../theme/tokens";

type Option<T extends string> = { value: T; label: string };

/** The design's pill-in-track switcher ("Upcoming · Past", "Ride Details · Route"). */
export function SegmentedControl<T extends string>({ options, value, onChange, disabled = false, accessibilityLabel }:
  { options: readonly Option<T>[]; value: T; onChange: (value: T) => void; disabled?: boolean; accessibilityLabel: string }) {
  return <View accessibilityRole="tablist" accessibilityLabel={accessibilityLabel} style={styles.track}>
    {options.map((option) => {
      const selected = option.value === value;
      return <Pressable key={option.value} accessibilityRole="tab" accessibilityLabel={option.label}
        accessibilityState={{ selected, disabled }} disabled={disabled}
        onPress={() => { if (!selected) onChange(option.value); }}
        style={({ pressed }) => [styles.segment, selected && styles.selected, pressed && !selected && styles.pressed]}>
        <Text numberOfLines={1} style={[styles.label, selected && styles.selectedLabel]}>{option.label}</Text>
      </Pressable>;
    })}
  </View>;
}

const styles = StyleSheet.create({
  track: { flexDirection: "row", backgroundColor: colors.surfaceMuted, borderRadius: radius.lg, padding: spacing.xs, gap: spacing.xs },
  segment: { flex: 1, minHeight: 40, borderRadius: radius.md, alignItems: "center", justifyContent: "center", paddingHorizontal: spacing.sm },
  selected: { backgroundColor: colors.brand },
  pressed: { backgroundColor: colors.border },
  label: { fontFamily: fonts.semiBold, fontSize: 15, lineHeight: 20, color: colors.textMuted },
  selectedLabel: { fontFamily: fonts.bold, color: colors.onBrand },
});
