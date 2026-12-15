import { ActivityIndicator, Pressable, StyleSheet, Text, View, type StyleProp, type ViewStyle } from "react-native";

import { colors, fonts, radius, spacing } from "../theme/tokens";
import { Icon, type IconName } from "./Icon";

type Variant = "primary" | "secondary" | "text" | "danger" | "dark";
type ButtonProps = {
  label: string;
  loadingLabel?: string;
  onPress: () => void;
  disabled?: boolean;
  loading?: boolean;
  /** primary: filled accent · secondary: outlined · text: soft accent · danger: filled red · dark: for ink screens */
  variant?: Variant;
  icon?: IconName;
  /** Places the icon after the label, as on "Get Started →". */
  trailingIcon?: IconName;
  compact?: boolean;
  style?: StyleProp<ViewStyle>;
};

const palette: Record<Variant, { background: string; foreground: string; border?: string }> = {
  primary: { background: colors.brand, foreground: colors.onBrand },
  secondary: { background: colors.surface, foreground: colors.text, border: colors.border },
  text: { background: colors.accentSoft, foreground: colors.brand },
  danger: { background: colors.danger, foreground: colors.onBrand },
  dark: { background: colors.inkRaised, foreground: colors.onInk, border: colors.inkBorder },
};

/** Loading also disables interaction. Request deduplication belongs to the caller. */
export function Button({ label, loadingLabel, onPress, disabled = false, loading = false, variant = "primary", icon, trailingIcon, compact = false, style }: ButtonProps) {
  const unavailable = disabled || loading;
  const tone = palette[variant];

  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={loading ? loadingLabel ?? label : label}
      aria-disabled={unavailable}
      aria-busy={loading}
      disabled={unavailable}
      onPress={onPress}
      style={({ pressed }) => [styles.button, compact && styles.compact,
        { backgroundColor: tone.background, borderColor: tone.border ?? tone.background },
        style, unavailable && styles.disabled, pressed && styles.pressed]}
    >
      {loading ? <ActivityIndicator accessible={false} color={tone.foreground} /> : icon ? <Icon name={icon} size={20} color={tone.foreground} /> : null}
      <Text style={[styles.label, compact && styles.compactLabel, { color: tone.foreground }]}>{loading ? loadingLabel ?? label : label}</Text>
      {trailingIcon && !loading ? <View style={styles.trailing}><Icon name={trailingIcon} size={22} color={tone.foreground} /></View> : null}
    </Pressable>
  );
}

const styles = StyleSheet.create({
  button: { minHeight: 56, paddingVertical: spacing.md, paddingHorizontal: spacing.xl, borderRadius: radius.lg, borderWidth: 1,
    alignItems: "center", justifyContent: "center", flexDirection: "row", gap: spacing.sm },
  compact: { minHeight: 48, paddingHorizontal: spacing.lg, borderRadius: radius.md },
  label: { fontFamily: fonts.bold, fontSize: 17, lineHeight: 24, textAlign: "center", flexShrink: 1 },
  compactLabel: { fontSize: 15, lineHeight: 20 },
  trailing: { position: "absolute", right: spacing.xl },
  disabled: { opacity: 0.5 },
  pressed: { opacity: 0.85, transform: [{ scale: 0.99 }] },
});
