import { Image } from "expo-image";
import { StatusBar } from "expo-status-bar";
import type { ReactNode } from "react";
import { ActivityIndicator, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { colors, fonts, spacing } from "../theme/tokens";

/**
 * The design's dark launch screen. It continues the native splash (same background and lockup)
 * while fonts and the session load, and states what the app is doing.
 * Requires SafeAreaProvider; `fontsReady` is false before Montserrat has loaded.
 */
export function Splash({ title, message, kind = "loading", fontsReady = true, children }:
  { title: string; message: string; kind?: "loading" | "error"; fontsReady?: boolean; children?: ReactNode }) {
  const insets = useSafeAreaInsets();
  return <View style={styles.screen}>
    <StatusBar style="light" />
    <Image source={require("../../assets/images/design/splash-mountains.jpg")} contentFit="cover" accessible={false} style={styles.mountains} />
    <View style={[styles.center, { paddingTop: insets.top, paddingBottom: insets.bottom }]}>
      <Image source={require("../../assets/images/design/splash-lockup.png")} contentFit="contain"
        accessibilityLabel="Groupify" style={styles.lockup} />
      <Text style={[styles.tagline, fontsReady && styles.taglineFont]}>Move Together.</Text>
      <View style={styles.status}>
        {kind === "loading" ? <ActivityIndicator accessible={false} color={colors.onInkMuted} /> : null}
        <Text accessibilityRole="header" style={[styles.title, fontsReady && styles.titleFont]}>{title}</Text>
        <Text accessibilityRole={kind === "error" ? "alert" : undefined} aria-busy={kind === "loading"} style={[styles.message, fontsReady && styles.messageFont]}>{message}</Text>
        {children}
      </View>
    </View>
  </View>;
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.splash },
  mountains: { position: "absolute", left: 0, right: 0, bottom: 0, aspectRatio: 1170 / 752 },
  center: { flex: 1, alignItems: "center", justifyContent: "center", paddingHorizontal: spacing.xl },
  lockup: { width: 200, height: 158 },
  tagline: { marginTop: spacing.lg, fontSize: 18, lineHeight: 24, fontStyle: "italic", color: colors.onInkMuted },
  taglineFont: { fontFamily: fonts.italic, fontStyle: "normal" },
  status: { marginTop: spacing.xxxl, alignItems: "center", gap: spacing.sm, width: "100%", maxWidth: 360 },
  title: { fontSize: 16, lineHeight: 22, color: colors.onInk, fontWeight: "600", textAlign: "center" },
  titleFont: { fontFamily: fonts.semiBold, fontWeight: "normal" },
  message: { fontSize: 14, lineHeight: 20, color: colors.onInkMuted, textAlign: "center" },
  messageFont: { fontFamily: fonts.regular },
});
