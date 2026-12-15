import { useRef, useState, type ComponentRef } from "react";
import { Pressable, StyleSheet, Text, TextInput, View } from "react-native";

import { colors, fonts, radius, spacing } from "../theme/tokens";

const LENGTH = 6;

/**
 * Six code boxes backed by one native input, so paste, autofill (one-time-code) and screen readers
 * all work on a single labelled field.
 */
export function OtpField({ label, value, onChangeText, editable = true }:
  { label: string; value: string; onChangeText: (value: string) => void; editable?: boolean }) {
  const input = useRef<ComponentRef<typeof TextInput>>(null);
  const [focused, setFocused] = useState(false);
  return <Pressable accessible={false} onPress={() => input.current?.focus()} style={styles.row}>
    {Array.from({ length: LENGTH }, (_, index) => {
      const active = focused && editable && (index === value.length || (index === LENGTH - 1 && value.length === LENGTH));
      return <View key={index} style={[styles.box, active && styles.active, !editable && styles.disabled]}>
        <Text style={styles.digit}>{value[index] ?? ""}</Text>
      </View>;
    })}
    <TextInput ref={input} accessibilityLabel={label} value={value} editable={editable} maxLength={LENGTH}
      keyboardType="number-pad" autoComplete="one-time-code" textContentType="oneTimeCode" caretHidden
      onChangeText={(next) => onChangeText(next.replace(/\D/g, "").slice(0, LENGTH))}
      onFocus={() => setFocused(true)} onBlur={() => setFocused(false)} style={styles.input} />
  </Pressable>;
}

const styles = StyleSheet.create({
  row: { flexDirection: "row", gap: spacing.sm, justifyContent: "space-between" },
  box: { flex: 1, maxWidth: 56, aspectRatio: 0.9, borderRadius: radius.md, borderWidth: 1, borderColor: colors.iconMuted,
    backgroundColor: colors.surface, alignItems: "center", justifyContent: "center" },
  active: { borderColor: colors.brand, borderWidth: 2 },
  disabled: { backgroundColor: colors.canvas },
  digit: { fontFamily: fonts.bold, fontSize: 24, lineHeight: 30, color: colors.text },
  // The real input covers the boxes but stays invisible; its digits are drawn in the boxes above.
  input: { ...StyleSheet.absoluteFill, color: "transparent", opacity: 0.02, fontSize: 1 },
});
