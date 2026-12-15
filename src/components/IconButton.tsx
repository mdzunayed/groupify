import { Pressable, StyleSheet, type ColorValue, type StyleProp, type ViewStyle } from "react-native";

import { colors, radius } from "../theme/tokens";
import { Icon, type IconName } from "./Icon";

/** A 48×48 touch target around a line icon; the label is the accessible name. */
export function IconButton({ icon, label, onPress, color = colors.text, tone = "plain", disabled = false, style }: {
  icon: IconName; label: string; onPress: () => void; color?: ColorValue;
  tone?: "plain" | "outlined" | "ink"; disabled?: boolean; style?: StyleProp<ViewStyle>;
}) {
  return <Pressable accessibilityRole="button" accessibilityLabel={label} accessibilityState={{ disabled }} disabled={disabled}
    hitSlop={4} onPress={onPress}
    style={({ pressed }) => [styles.button, tone === "outlined" && styles.outlined, tone === "ink" && styles.ink,
      disabled && styles.disabled, pressed && styles.pressed, style]}>
    <Icon name={icon} size={26} color={tone === "ink" ? colors.onInk : color} />
  </Pressable>;
}

const styles = StyleSheet.create({
  button: { width: 48, height: 48, borderRadius: radius.pill, alignItems: "center", justifyContent: "center" },
  outlined: { borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  ink: { backgroundColor: colors.inkRaised },
  disabled: { opacity: 0.4 },
  pressed: { opacity: 0.6 },
});
