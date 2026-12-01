import { useAccountAuth } from "../lib/account-auth";
import { fetch as expoFetch } from "expo/fetch";
import { Image } from "expo-image";
import { useRouter } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { useEffect, useState } from "react";
import { ActivityIndicator, Platform, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { BottomTabs } from "../components/BottomTabs";
import { BrandMark } from "../components/BrandMark";
import { Button } from "../components/Button";
import { Entrance } from "../components/Entrance";
import { SignOutButton } from "../components/SignOutButton";
import { StateNotice } from "../components/StateNotice";
import { allowLocalWebHttp } from "../lib/api-base-url";
import { createRidesApi, type Community } from "../lib/rides-api";
import { colors, radius, spacing, typography } from "../theme/tokens";

type Overview = { status: "loading" | "ready" | "error"; communities: Community[]; hasMore: boolean };

export default function Home() {
  const { displayName, userId, sessionId, getToken } = useAccountAuth();
  return <HomeDashboard key={`${userId}:${sessionId}`} displayName={displayName} getToken={getToken} />;
}

function HomeDashboard({ displayName, getToken }: { displayName: string | null; getToken: () => Promise<string | null> }) {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const firstName = displayName?.trim().split(/\s+/)[0] || "Rider";
  const [overview, setOverview] = useState<Overview>({ status: "loading", communities: [], hasMore: false });
  const [reload, setReload] = useState(0);

  useEffect(() => {
    const abort = new AbortController();
    async function load() {
      try {
        const api = createRidesApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
          fetcher: expoFetch, allowLocalHttp: allowLocalWebHttp(Platform.OS) });
        await api.bootstrap(abort.signal);
        const page = await api.communities(undefined, abort.signal);
        if (!abort.signal.aborted) setOverview({ status: "ready", communities: page.communities, hasMore: page.nextCursor !== null });
      } catch {
        if (!abort.signal.aborted) setOverview({ status: "error", communities: [], hasMore: false });
      }
    }
    void load();
    return () => abort.abort();
  }, [getToken, reload]);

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
      <Entrance delay={90} style={styles.greeting}>
        <Text style={styles.eyebrow}>GOOD TO SEE YOU, {firstName.toUpperCase()}</Text>
        <Text accessibilityRole="header" style={styles.display}>Where to next?</Text>
        <Text style={styles.intro}>Find your people. Make the next ride yours.</Text>
      </Entrance>
      <Entrance delay={170}>
        <Pressable accessibilityRole="button" accessibilityLabel="Rides" onPress={() => router.push("/rides")}
          style={({ pressed }) => [styles.hero, pressed && styles.pressed]}>
          <Image source={require("../../assets/images/ride-panorama.png")} contentFit="cover" accessible={false} style={styles.heroImage} />
          <View style={styles.heroShade} />
          <View style={styles.heroCopy}>
            <Text style={styles.heroKicker}>THE ROAD IS BETTER TOGETHER</Text>
            <Text style={styles.heroTitle}>Your next ride starts here.</Text>
            <Text style={styles.heroAction}>Explore rides  →</Text>
          </View>
        </Pressable>
      </Entrance>
      <Entrance delay={240} style={styles.communitySection}>
        <View style={styles.sectionHeading}>
          <Text accessibilityRole="header" style={styles.sectionTitle}>Your communities</Text>
          {overview.status === "ready" && overview.communities.length > 0 ?
            <Text style={styles.count}>{overview.communities.length}{overview.hasMore ? "+" : ""}{overview.communities.length === 1 && !overview.hasMore ? " group" : " groups"}</Text> : null}
        </View>
        {overview.status === "loading" ? <View style={styles.loadingRow}>
          <ActivityIndicator color={colors.brand} /><Text style={styles.bodyMuted}>Loading your communities…</Text>
        </View> : null}
        {overview.status === "error" ? <View style={styles.emptyCard}>
          <StateNotice title="Communities unavailable" message="Check your connection and try again." />
          <Button label="Try again" variant="text" onPress={() => { setOverview({ status: "loading", communities: [], hasMore: false }); setReload((value) => value + 1); }} />
        </View> : null}
        {overview.status === "ready" && overview.communities.length === 0 ? <View style={styles.emptyCard}>
          <Text style={styles.emptyTitle}>Make room for your next ride.</Text>
          <Text style={styles.bodyMuted}>Create a community to plan rides and bring your group together.</Text>
          <Button label="Create a community" onPress={() => router.push("/rides")} />
        </View> : null}
        {overview.status === "ready" && overview.communities.length > 0 ? <>
          {overview.communities.slice(0, 3).map((community) => <View key={community.id} style={styles.communityCard}>
            <View style={styles.communitySymbol}><Text style={styles.communitySymbolText}>{community.name.slice(0, 1).toUpperCase()}</Text></View>
            <View style={styles.communityCopy}><Text style={styles.communityName}>{community.name}</Text><Text style={styles.communityRole}>{community.role}</Text></View>
          </View>)}
          <Button label="Browse all rides" onPress={() => router.push("/rides")} />
        </> : null}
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
  greeting: { gap: spacing.sm },
  eyebrow: { ...typography.caption, color: colors.textMuted, letterSpacing: 1.3 },
  display: { ...typography.display, fontSize: 36, lineHeight: 42, color: colors.text },
  intro: { ...typography.bodySmall, color: colors.textMuted },
  hero: { height: 180, borderRadius: radius.xxl, overflow: "hidden", backgroundColor: colors.text },
  heroImage: { width: "100%", height: "100%" },
  heroShade: { position: "absolute", left: 0, right: 0, top: 0, bottom: 0, backgroundColor: "rgba(12, 23, 40, 0.32)" },
  heroCopy: { position: "absolute", left: spacing.lg, right: spacing.lg, bottom: spacing.lg, gap: spacing.xs },
  heroKicker: { ...typography.caption, color: colors.onBrand, letterSpacing: 1.1 },
  heroTitle: { ...typography.heading2, color: colors.onBrand },
  heroAction: { ...typography.bodySmall, fontFamily: "Inter_700Bold", color: colors.onBrand, marginTop: spacing.xs },
  communitySection: { gap: spacing.md },
  sectionHeading: { flexDirection: "row", alignItems: "baseline", justifyContent: "space-between" },
  sectionTitle: { ...typography.heading3, color: colors.text },
  count: { ...typography.caption, color: colors.textMuted },
  loadingRow: { flexDirection: "row", alignItems: "center", gap: spacing.md, padding: spacing.lg },
  emptyCard: { gap: spacing.md, padding: spacing.lg, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xl },
  emptyTitle: { ...typography.heading3, color: colors.text },
  bodyMuted: { ...typography.bodySmall, color: colors.textMuted },
  communityCard: { flexDirection: "row", alignItems: "center", gap: spacing.md, padding: spacing.md, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xl },
  communitySymbol: { width: 44, height: 44, backgroundColor: colors.accentSoft, borderRadius: radius.lg, alignItems: "center", justifyContent: "center" },
  communitySymbolText: { ...typography.heading3, color: colors.brand },
  communityCopy: { flex: 1, gap: spacing.xs },
  communityName: { ...typography.body, fontFamily: "Inter_700Bold", color: colors.text },
  communityRole: { ...typography.caption, color: colors.textMuted },
  pressed: { opacity: 0.75 },
});
