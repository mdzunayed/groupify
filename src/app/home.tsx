import { useAccountAuth } from "../lib/account-auth";
import { fetch as expoFetch } from "expo/fetch";
import { Image } from "expo-image";
import { useRouter } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { useEffect, useState } from "react";
import { ActivityIndicator, Platform, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { Artwork, sceneArt } from "../components/Artwork";
import { BottomTabs } from "../components/BottomTabs";
import { Button } from "../components/Button";
import { Entrance } from "../components/Entrance";
import { Icon, type IconName } from "../components/Icon";
import { StateNotice } from "../components/StateNotice";
import { allowLocalDevHttp } from "../lib/api-base-url";
import { loadFailureMessage } from "../lib/failure-message";
import { greeting, rideInstant, rideStatus, rideTitle, rideWhen } from "../lib/ride-format";
import { createRidesApi, type Community, type Ride } from "../lib/rides-api";
import { colors, fonts, radius, spacing, typography } from "../theme/tokens";

type Upcoming = { ride: Ride; community: Community } | null;
type Overview = { status: "loading" } | { status: "error"; message: string }
  | { status: "ready"; communities: Community[]; hasMore: boolean; upcoming: Upcoming };

/** Live rides first, then the soonest planned ride that has not started. */
function nextRide(entries: { ride: Ride; community: Community }[]): Upcoming {
  const live = entries.filter(({ ride }) => ride.state === "active");
  if (live.length) return live.sort((a, b) => Date.parse(rideInstant(b.ride)) - Date.parse(rideInstant(a.ride)))[0];
  const planned = entries.filter(({ ride }) => ride.state === "draft");
  return planned.sort((a, b) => Date.parse(rideInstant(a.ride)) - Date.parse(rideInstant(b.ride)))[0] ?? null;
}

export default function Home() {
  const { displayName, userId, sessionId, getToken } = useAccountAuth();
  return <HomeDashboard key={`${userId}:${sessionId}`} displayName={displayName} getToken={getToken} />;
}

function HomeDashboard({ displayName, getToken }: { displayName: string | null; getToken: () => Promise<string | null> }) {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const firstName = displayName?.trim().split(/\s+/)[0] || "Rider";
  const [overview, setOverview] = useState<Overview>({ status: "loading" });
  const [reload, setReload] = useState(0);

  useEffect(() => {
    const abort = new AbortController();
    async function load() {
      try {
        const api = createRidesApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
          fetcher: expoFetch, allowLocalHttp: allowLocalDevHttp(Platform.OS) });
        await api.bootstrap(abort.signal);
        const page = await api.communities(undefined, abort.signal);
        // The next ride is a convenience: a community that cannot be read is skipped, not treated as an outage.
        const lists = await Promise.allSettled(page.communities.slice(0, 5).map(async (community) =>
          ({ community, rides: (await api.list(community.id, undefined, abort.signal)).rides })));
        const entries = lists.flatMap((result) => result.status === "fulfilled"
          ? result.value.rides.map((ride) => ({ ride, community: result.value.community })) : []);
        if (!abort.signal.aborted) setOverview({ status: "ready", communities: page.communities, hasMore: page.nextCursor !== null, upcoming: nextRide(entries) });
      } catch (error) {
        if (!abort.signal.aborted) setOverview({ status: "error", message: loadFailureMessage(error) });
      }
    }
    void load();
    return () => abort.abort();
  }, [getToken, reload]);

  const openRides = (params?: { community: string; ride?: string }) => router.push(params ? { pathname: "/rides", params } : "/rides");

  return <View style={styles.screen}>
    <StatusBar style="dark" />
    <ScrollView style={styles.scroll} contentContainerStyle={[styles.content, { paddingTop: insets.top + spacing.lg }]}>
      <Entrance style={styles.header}>
        <View style={styles.greeting}>
          <Text style={styles.hello}>{greeting()}</Text>
          <Text accessibilityRole="header" style={styles.name} numberOfLines={1}>{firstName} <Text accessible={false}>👋</Text></Text>
        </View>
        <Pressable accessibilityRole="button" accessibilityLabel="Rider details" onPress={() => router.push("/profile")}
          style={({ pressed }) => [styles.avatar, pressed && styles.pressed]}>
          <Text style={styles.avatarText}>{firstName.slice(0, 1).toUpperCase()}</Text>
        </Pressable>
      </Entrance>

      <Entrance delay={80} style={styles.actions}>
        <QuickAction icon="motorcycle" label="Create Ride" onPress={() => openRides()} />
        <QuickAction icon="rides" label="Join Ride" onPress={() => openRides()} />
        <QuickAction icon="groups" label="Groups" onPress={() => router.push("/groups")} />
      </Entrance>

      <Entrance delay={140}>
        <Pressable accessibilityRole="button" accessibilityLabel="Plan a ride together" onPress={() => openRides()}
          style={({ pressed }) => [styles.hero, pressed && styles.pressed]}>
          <Image source={sceneArt} contentFit="cover" contentPosition="top" accessible={false} style={StyleSheet.absoluteFill} />
          <View style={styles.heroShade} />
          <View style={styles.heroCopy}>
            <Text style={styles.heroTitle}>Ride together.</Text>
            <Text style={styles.heroBody}>Plan the route, gather your group and stay connected on the road.</Text>
          </View>
        </Pressable>
      </Entrance>

      <Entrance delay={200} style={styles.section}>
        <Text accessibilityRole="header" style={styles.sectionTitle}>Upcoming Ride</Text>
        {overview.status === "loading" ? <View style={styles.loadingRow}>
          <ActivityIndicator color={colors.brand} /><Text style={styles.muted}>Loading your communities…</Text>
        </View> : null}
        {overview.status === "error" ? <StateNotice kind="error" title="Communities unavailable" message={overview.message}>
          <Button label="Try again" variant="secondary" compact onPress={() => { setOverview({ status: "loading" }); setReload((value) => value + 1); }} />
        </StateNotice> : null}
        {overview.status === "ready" && overview.upcoming ? <UpcomingCard {...overview.upcoming}
          onPress={() => openRides({ community: overview.upcoming!.community.id, ride: overview.upcoming!.ride.id })} /> : null}
        {overview.status === "ready" && !overview.upcoming ? <View style={styles.card}>
          <Text style={styles.cardTitle}>{overview.communities.length ? "No rides planned yet" : "Make room for your next ride"}</Text>
          <Text style={styles.muted}>{overview.communities.length ? "Plan a ride in one of your communities and it will show up here."
            : "Create a community to plan rides and bring your group together."}</Text>
          <Button label={overview.communities.length ? "Plan a ride" : "Create a community"} compact
            onPress={() => overview.communities.length ? openRides() : router.push("/groups")} />
        </View> : null}
      </Entrance>

      {overview.status === "ready" && overview.communities.length > 0 ? <Entrance delay={260} style={styles.section}>
        <View style={styles.sectionHeading}>
          <Text accessibilityRole="header" style={styles.sectionTitle}>Your communities</Text>
          <Pressable accessibilityRole="button" accessibilityLabel="See all groups" onPress={() => router.push("/groups")} hitSlop={8}>
            <Text style={styles.link}>See all</Text>
          </Pressable>
        </View>
        {overview.communities.slice(0, 3).map((community) => <Pressable key={community.id} accessibilityRole="button"
          accessibilityLabel={`${community.name}, ${community.role}`} onPress={() => openRides({ community: community.id })}
          style={({ pressed }) => [styles.card, styles.row, pressed && styles.pressed]}>
          <Artwork seed={community.id} kind="community" size={56} />
          <View style={styles.rowCopy}>
            <Text style={styles.cardTitle} numberOfLines={1}>{community.name}</Text>
            <Text style={styles.muted}>{community.role}</Text>
          </View>
          <Icon name="chevronRight" size={22} color={colors.iconMuted} />
        </Pressable>)}
        {overview.hasMore || overview.communities.length > 3 ? <Text style={styles.muted}>More communities are in Groups.</Text> : null}
      </Entrance> : null}
    </ScrollView>
    <BottomTabs active="home" bottomInset={insets.bottom} />
  </View>;
}

function QuickAction({ icon, label, onPress }: { icon: IconName; label: string; onPress: () => void }) {
  return <Pressable accessibilityRole="button" accessibilityLabel={label} onPress={onPress}
    style={({ pressed }) => [styles.action, pressed && styles.pressed]}>
    <Icon name={icon} size={28} color={colors.text} />
    <Text style={styles.actionLabel} numberOfLines={1}>{label}</Text>
  </Pressable>;
}

function UpcomingCard({ ride, community, onPress }: { ride: Ride; community: Community; onPress: () => void }) {
  const status = rideStatus(ride);
  return <Pressable accessibilityRole="button" accessibilityLabel={`${rideTitle(ride)} in ${community.name}, ${rideWhen(rideInstant(ride))}`}
    onPress={onPress} style={({ pressed }) => [styles.card, styles.row, pressed && styles.pressed]}>
    <Artwork seed={ride.id} kind="ride" size={80} />
    <View style={styles.rowCopy}>
      <Text style={styles.cardTitle} numberOfLines={1}>{rideTitle(ride)}</Text>
      <Text style={styles.muted} numberOfLines={1}>{rideWhen(rideInstant(ride))}</Text>
      <View style={styles.meta}>
        <View style={[styles.dot, status.tone === "live" && styles.dotLive]} />
        <Text style={styles.muted} numberOfLines={1}>{status.label} · {community.name}</Text>
      </View>
    </View>
    <View style={styles.go}><Icon name="forward" size={22} color={colors.onBrand} /></View>
  </Pressable>;
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  scroll: { flex: 1 },
  content: { width: "100%", maxWidth: 560, alignSelf: "center", paddingHorizontal: spacing.xl, paddingBottom: spacing.xxl, gap: spacing.xl },
  header: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: spacing.md },
  greeting: { flex: 1 },
  hello: { fontFamily: fonts.regular, fontSize: 20, lineHeight: 28, color: colors.textMuted },
  name: { fontFamily: fonts.extraBold, fontSize: 32, lineHeight: 40, color: colors.text },
  avatar: { width: 48, height: 48, backgroundColor: colors.accentSoft, borderRadius: radius.pill, alignItems: "center", justifyContent: "center" },
  avatarText: { fontFamily: fonts.bold, fontSize: 20, lineHeight: 26, color: colors.brand },
  actions: { flexDirection: "row", gap: spacing.md },
  action: { flex: 1, minHeight: 96, borderRadius: radius.xl, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface,
    alignItems: "center", justifyContent: "center", gap: spacing.sm, paddingHorizontal: spacing.xs },
  actionLabel: { fontFamily: fonts.semiBold, fontSize: 14, lineHeight: 18, color: colors.text },
  hero: { height: 168, borderRadius: radius.xxl, overflow: "hidden", backgroundColor: colors.inkSurface, justifyContent: "flex-end" },
  heroShade: { ...StyleSheet.absoluteFill, backgroundColor: "rgba(11, 11, 13, 0.35)" },
  heroCopy: { padding: spacing.lg, gap: spacing.xs },
  heroTitle: { fontFamily: fonts.bold, fontSize: 22, lineHeight: 28, color: colors.onInk },
  heroBody: { fontFamily: fonts.medium, fontSize: 14, lineHeight: 20, color: colors.onInk },
  section: { gap: spacing.md },
  sectionHeading: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  sectionTitle: { fontFamily: fonts.bold, fontSize: 22, lineHeight: 28, color: colors.text },
  link: { fontFamily: fonts.bold, fontSize: 15, lineHeight: 20, color: colors.brand },
  loadingRow: { flexDirection: "row", alignItems: "center", gap: spacing.md, paddingVertical: spacing.lg },
  card: { gap: spacing.sm, padding: spacing.lg, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xl },
  row: { flexDirection: "row", alignItems: "center", gap: spacing.lg },
  rowCopy: { flex: 1, gap: 2 },
  cardTitle: { ...typography.title, color: colors.text },
  muted: { ...typography.bodySmall, color: colors.textMuted },
  meta: { flexDirection: "row", alignItems: "center", gap: spacing.sm },
  dot: { width: 8, height: 8, borderRadius: 4, backgroundColor: colors.iconMuted },
  dotLive: { backgroundColor: colors.successDot },
  go: { width: 52, height: 44, borderRadius: radius.md, backgroundColor: colors.brand, alignItems: "center", justifyContent: "center" },
  pressed: { opacity: 0.75 },
});
