import { useAccountAuth } from "../lib/account-auth";
import { Image } from "expo-image";
import { useRouter } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { BottomTabs } from "../components/BottomTabs";
import { BrandMark } from "../components/BrandMark";
import { Button } from "../components/Button";
import { Entrance } from "../components/Entrance";
import { SignOutButton } from "../components/SignOutButton";
import { StateNotice } from "../components/StateNotice";
import { colors, radius, spacing, typography } from "../theme/tokens";

export default function Home() {
  const insets = useSafeAreaInsets();
  const { displayName } = useAccountAuth();
  const router = useRouter();
  const firstName = displayName?.trim().split(/\s+/)[0] || "Rider";

  return <View style={styles.screen}>
    <StatusBar style="dark" />
    <ScrollView style={styles.scroll} contentContainerStyle={[styles.content, { paddingTop: insets.top + spacing.md }]}>
      <Entrance style={styles.header}>
        <BrandMark size={32} showName />
        <Pressable accessibilityRole="button" accessibilityLabel="Rider details" onPress={() => router.push("/profile")}
          style={({ pressed }) => [styles.avatar, pressed && styles.pressed]}>
          <Text style={styles.avatarText}>{firstName.slice(0, 1).toUpperCase()}</Text>
        </Pressable>
      </Entrance>
      <Entrance delay={90}>
        <Text style={styles.eyebrow}>GOOD TO SEE YOU, {firstName.toUpperCase()}</Text>
        <Text accessibilityRole="header" style={styles.display}>Where to{"\n"}next?</Text>
      </Entrance>
      <Entrance delay={170} style={styles.hero}>
        <Image source={require("../../assets/images/ride-panorama.png")} contentFit="cover" accessible={false} style={styles.heroImage} />
        <View style={styles.heroBody}>
          <View style={styles.heroCopy}>
            <Text style={styles.heroKicker}>MOVE TOGETHER</Text>
            <Text style={styles.heroTitle}>The best rides are shared.</Text>
            <Text style={styles.heroSubtitle}>Open your communities to plan a ride or join one already underway.</Text>
          </View>
          <Button label="Rides" onPress={() => router.push("/rides")} />
        </View>
      </Entrance>
      <Entrance delay={250}>
        <Text style={styles.sectionTitle}>Your space</Text>
        <View style={styles.actionRow}>
          <Pressable accessibilityRole="button" accessibilityLabel="Edit profile" onPress={() => router.push("/profile")}
            style={({ pressed }) => [styles.actionCard, pressed && styles.pressed]}>
            <Text style={styles.actionGlyph}>01</Text>
            <Text style={styles.actionTitle}>Rider details</Text>
            <Text style={styles.actionHint}>Your riding profile</Text>
          </Pressable>
          <Pressable accessibilityRole="button" accessibilityLabel="Open rides" onPress={() => router.push("/rides")}
            style={({ pressed }) => [styles.actionCard, pressed && styles.pressed]}>
            <Text style={styles.actionGlyph}>02</Text>
            <Text style={styles.actionTitle}>Group rides</Text>
            <Text style={styles.actionHint}>Communities & routes</Text>
          </Pressable>
        </View>
      </Entrance>
      <Entrance delay={330}>
        <StateNotice title="Location sharing" message="This screen does not track or share your location. Sharing requires joining an active ride and enabling tracking." />
      </Entrance>
      <SignOutButton />
    </ScrollView>
    <BottomTabs active="home" bottomInset={insets.bottom} />
  </View>;
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  scroll: { flex: 1 },
  content: { width: "100%", maxWidth: 520, alignSelf: "center", paddingHorizontal: spacing.xl, paddingBottom: spacing.xl, gap: spacing.xl },
  header: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  avatar: { width: 44, height: 44, backgroundColor: colors.accentSoft, borderRadius: radius.pill, alignItems: "center", justifyContent: "center" },
  avatarText: { ...typography.heading3, color: colors.brand },
  eyebrow: { ...typography.caption, color: colors.textMuted, letterSpacing: 1.3, marginBottom: spacing.sm },
  display: { ...typography.display, color: colors.text },
  hero: { backgroundColor: colors.surface, borderRadius: radius.xxl, overflow: "hidden", borderWidth: 1, borderColor: colors.border },
  heroImage: { height: 176, width: "100%" },
  heroBody: { padding: spacing.xl, gap: spacing.lg },
  heroCopy: { gap: spacing.sm },
  heroKicker: { ...typography.caption, color: colors.brand, letterSpacing: 1.3 },
  heroTitle: { ...typography.heading2, color: colors.text },
  heroSubtitle: { ...typography.bodySmall, color: colors.textMuted },
  sectionTitle: { ...typography.heading3, color: colors.text, marginBottom: spacing.md },
  actionRow: { flexDirection: "row", gap: spacing.md },
  actionCard: { flex: 1, backgroundColor: colors.surface, borderColor: colors.border, borderWidth: 1, borderRadius: radius.xl, padding: spacing.lg, minHeight: 132, justifyContent: "space-between" },
  actionGlyph: { ...typography.body, fontFamily: "Inter_700Bold", color: colors.brand },
  actionTitle: { ...typography.bodySmall, fontFamily: "Inter_700Bold", color: colors.text },
  actionHint: { ...typography.caption, color: colors.textMuted },
  pressed: { opacity: 0.75 },
});
