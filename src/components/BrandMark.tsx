import { Image } from "expo-image";
import { StyleSheet, Text, View } from "react-native";

import { colors, fonts, spacing } from "../theme/tokens";

type BrandMarkProps = {
  size?: number;
  showName?: boolean;
  showTagline?: boolean;
  /** Use on dark surfaces (splash, onboarding). */
  light?: boolean;
};

export function BrandMark({ size = 40, showName = false, showTagline = false, light = false }: BrandMarkProps) {
  return (
    <View style={styles.wrapper}>
      <Image
        source={light ? require("../../assets/images/design/mark-on-dark.png") : require("../../assets/images/design/mark-on-light.png")}
        style={{ width: size, height: size }}
        contentFit="contain"
        accessible={!showName}
        accessibilityLabel="Groupify"
      />
      {showName ? (
        <View>
          <Text style={[styles.name, { fontSize: Math.round(size * 0.72), lineHeight: Math.round(size * 0.9), color: light ? colors.onInk : colors.text }]}>Groupify</Text>
          {showTagline ? <Text style={[styles.tagline, { color: light ? colors.onInkMuted : colors.brand }]}>Move Together.</Text> : null}
        </View>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  wrapper: { alignItems: "center", flexDirection: "row", gap: spacing.md },
  name: { fontFamily: fonts.bold },
  tagline: { fontFamily: fonts.italic, fontSize: 14, lineHeight: 20 },
});
