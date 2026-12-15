import { useAccountAuth } from "../lib/account-auth";
import { fetch as expoFetch } from "expo/fetch";
import { randomUUID } from "expo-crypto";
import { useRouter } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { useEffect, useRef, useState } from "react";
import { ActivityIndicator, Platform, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { Artwork } from "../components/Artwork";
import { BottomTabs } from "../components/BottomTabs";
import { Button } from "../components/Button";
import { Entrance } from "../components/Entrance";
import { Icon } from "../components/Icon";
import { IconButton } from "../components/IconButton";
import { ScreenHeader } from "../components/ScreenHeader";
import { StateNotice } from "../components/StateNotice";
import { StateScreen } from "../components/StateScreen";
import { TextField } from "../components/TextField";
import { allowLocalDevHttp } from "../lib/api-base-url";
import { loadFailureMessage } from "../lib/failure-message";
import { ProfileApiError } from "../lib/profile-api";
import { createRidesApi, RidesApiError, type Community } from "../lib/rides-api";
import { colors, radius, spacing, typography } from "../theme/tokens";

export default function Groups() {
  const { isLoaded, isSignedIn, userId, sessionId, getToken } = useAccountAuth();
  const router = useRouter();
  if (!isLoaded || !isSignedIn || !userId || !sessionId) {
    return <StateScreen title="Groups unavailable" message="Return home and check your sign-in status.">
      <Button label="Back to home" onPress={() => router.replace("/home")} />
    </StateScreen>;
  }
  return <GroupList key={`${userId}:${sessionId}`} getToken={getToken} />;
}

type Notice = { title: string; message: string; error?: boolean };

function GroupList({ getToken }: { getToken: () => Promise<string | null> }) {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const [communities, setCommunities] = useState<Community[]>([]);
  const [cursor, setCursor] = useState<string | null>(null);
  const [status, setStatus] = useState<"loading" | "ready" | "error" | "blocked">("loading");
  const [busy, setBusy] = useState<"more" | "create" | null>(null);
  const [notice, setNotice] = useState<Notice | null>(null);
  const [creating, setCreating] = useState(false);
  const [name, setName] = useState("");
  // A failed creation keeps its idempotency key so a retry recovers the same community instead of duplicating it.
  const [creation, setCreation] = useState<{ name: string; key: string } | null>(null);
  const [searching, setSearching] = useState(false);
  const [query, setQuery] = useState("");
  const [reload, setReload] = useState(0);
  const pending = useRef(false);
  const active = useRef(true);
  useEffect(() => { active.current = true; return () => { active.current = false; }; }, []);

  let api: ReturnType<typeof createRidesApi> | null = null;
  try { api = createRidesApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
    fetcher: expoFetch, allowLocalHttp: allowLocalDevHttp(Platform.OS) }); }
  catch { /* The configuration notice provides the next action. */ }
  const configured = api !== null;

  useEffect(() => {
    if (!configured) return;
    const abort = new AbortController();
    const client = createRidesApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
      fetcher: expoFetch, allowLocalHttp: allowLocalDevHttp(Platform.OS) });
    void (async () => {
      try {
        await client.bootstrap(abort.signal);
        const page = await client.communities(undefined, abort.signal);
        if (abort.signal.aborted) return;
        setCommunities(page.communities); setCursor(page.nextCursor); setStatus("ready");
      } catch (error) {
        if (abort.signal.aborted) return;
        if (isAccessFailure(error)) { setStatus("blocked"); return; }
        setNotice({ title: "Groups could not be loaded", message: loadFailureMessage(error), error: true }); setStatus("error");
      }
    })();
    return () => abort.abort();
  }, [configured, getToken, reload]);

  async function loadMore() {
    if (!api || !cursor || pending.current) return;
    pending.current = true; setBusy("more"); setNotice(null);
    try {
      const page = await api.communities(cursor);
      if (!active.current) return;
      setCommunities((current) => [...new Map([...current, ...page.communities].map((item) => [item.id, item])).values()]);
      setCursor(page.nextCursor);
    } catch (error) {
      if (active.current) setNotice({ title: "More groups could not be loaded", message: loadFailureMessage(error), error: true });
    } finally { pending.current = false; if (active.current) setBusy(null); }
  }

  async function create() {
    if (!api || pending.current) return;
    const normalized = name.normalize("NFC").trim();
    if (!creation && (!normalized || Array.from(normalized).length > 100 || /[\p{Cc}\p{Cs}]/u.test(normalized))) {
      setNotice({ title: "Check the community name", message: "Use a name of up to 100 characters without control characters.", error: true }); return;
    }
    let request = creation;
    try { request ??= { name: normalized, key: randomUUID() }; }
    catch { setNotice({ title: "Community creation unavailable", message: "Please try a configured development build.", error: true }); return; }
    setCreation(request);
    pending.current = true; setBusy("create"); setNotice(null);
    try {
      const created = await api.createCommunity(request.name, request.key);
      if (!active.current) return;
      setCreation(null); setName(""); setCreating(false);
      setCommunities((current) => [...current.filter((item) => item.id !== created.id), { ...created, role: "Leader" }]);
      router.push({ pathname: "/rides", params: { community: created.id } });
    } catch (error) {
      if (!active.current) return;
      if (isAccessFailure(error)) { setStatus("blocked"); return; }
      const invalid = error instanceof RidesApiError && error.kind === "invalid";
      if (invalid) setCreation(null);
      setNotice({ title: invalid ? "Check the community name" : "Community creation could not be confirmed",
        message: invalid ? "Use a name of up to 100 characters without control characters." : "Retry the same community request to safely recover its result.", error: true });
    } finally { pending.current = false; if (active.current) setBusy(null); }
  }

  const filter = query.trim().toLocaleLowerCase();
  const visible = filter ? communities.filter((item) => item.name.toLocaleLowerCase().includes(filter)) : communities;

  return <View style={styles.screen}>
    <StatusBar style="dark" />
    <ScrollView style={styles.scroll} keyboardShouldPersistTaps="handled"
      contentContainerStyle={[styles.content, { paddingTop: insets.top + spacing.lg }]}>
      <Entrance>
        <ScreenHeader title="Groups" actions={configured && status === "ready" ? <>
          <IconButton icon={searching ? "close" : "search"} label={searching ? "Close search" : "Search groups"}
            onPress={() => { setSearching((value) => !value); setQuery(""); }} />
          <IconButton icon={creating ? "close" : "add"} label={creating ? "Close new community" : "Create a community"}
            onPress={() => { setCreating((value) => !value); setNotice(null); }} />
        </> : null} />
      </Entrance>

      {!configured ? <StateNotice title="Groups unavailable" message="Groups are not available in this build. Please use a configured development build." /> : null}
      {status === "blocked" ? <StateNotice kind="error" title="Groups unavailable" message="Your account cannot access these groups. Return home and check your sign-in status." /> : null}
      {configured && status === "loading" ? <View style={styles.loadingRow}>
        <ActivityIndicator color={colors.brand} /><Text style={styles.muted}>Finding your communities…</Text>
      </View> : null}
      {notice ? <StateNotice kind={notice.error ? "error" : "info"} title={notice.title} message={notice.message}>
        {status === "error" ? <Button label="Try again" variant="secondary" compact onPress={() => { setNotice(null); setStatus("loading"); setReload((value) => value + 1); }} /> : null}
      </StateNotice> : null}

      {status === "ready" ? <>
        {searching ? <TextField label="Search your groups" hideLabel placeholder="Search your groups" value={query} onChangeText={setQuery}
          autoFocus autoCapitalize="none" autoCorrect={false} returnKeyType="search" /> : null}
        {creating || communities.length === 0 ? <Entrance style={styles.panel}>
          <Text accessibilityRole="header" style={styles.panelTitle}>{communities.length ? "New community" : "Start your first community"}</Text>
          <Text style={styles.muted}>Give your group a name to start planning rides together. You will lead it.</Text>
          <TextField label="Community name" value={name} onChangeText={setName} editable={busy !== "create" && !creation} maxLength={100}
            placeholder="e.g. Weekend Riders" />
          <Button label={creation ? "Retry community creation" : "Create community"} loading={busy === "create"} loadingLabel="Creating community…"
            disabled={!!busy} onPress={() => void create()} />
        </Entrance> : null}

        {visible.length ? <View accessibilityRole="list">
          {visible.map((community, index) => <Entrance key={community.id} delay={Math.min(index, 6) * 50}>
            <Pressable accessibilityRole="button" accessibilityLabel={`${community.name}, ${community.role}`}
              onPress={() => router.push({ pathname: "/rides", params: { community: community.id } })}
              style={({ pressed }) => [styles.row, pressed && styles.pressed]}>
              <Artwork seed={community.id} kind="community" size={64} />
              <View style={styles.rowCopy}>
                <Text style={styles.rowTitle} numberOfLines={1}>{community.name}</Text>
                <Text style={styles.muted}>{community.role === "Member" ? "Member" : `${community.role} · you can plan rides`}</Text>
              </View>
              <Icon name="chevronRight" size={22} color={colors.iconMuted} />
            </Pressable>
          </Entrance>)}
        </View> : null}
        {filter && !visible.length ? <Text style={styles.muted}>No groups match “{query.trim()}”.</Text> : null}
        {cursor && !filter ? <Button label="More groups" variant="secondary" loading={busy === "more"} disabled={!!busy} onPress={() => void loadMore()} /> : null}
      </> : null}
    </ScrollView>
    <BottomTabs active="groups" bottomInset={insets.bottom} />
  </View>;
}

function isAccessFailure(error: unknown) {
  return (error instanceof RidesApiError || error instanceof ProfileApiError) && (error.kind === "authentication" || error.kind === "forbidden");
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  scroll: { flex: 1 },
  content: { width: "100%", maxWidth: 560, alignSelf: "center", paddingHorizontal: spacing.xl, paddingBottom: spacing.xxl, gap: spacing.lg },
  loadingRow: { flexDirection: "row", alignItems: "center", gap: spacing.md, paddingVertical: spacing.lg },
  panel: { gap: spacing.md, padding: spacing.lg, borderRadius: radius.xl, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.canvas },
  panelTitle: { ...typography.title, color: colors.text },
  row: { flexDirection: "row", alignItems: "center", gap: spacing.lg, paddingVertical: spacing.lg, borderBottomWidth: 1, borderBottomColor: colors.border },
  rowCopy: { flex: 1, gap: spacing.xs },
  rowTitle: { ...typography.title, fontSize: 18, color: colors.text },
  muted: { ...typography.bodySmall, color: colors.textMuted },
  pressed: { opacity: 0.7 },
});
