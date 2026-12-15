import { useAccountAuth } from "../lib/account-auth";
import Constants from "expo-constants";
import { fetch as expoFetch } from "expo/fetch";
import { randomUUID } from "expo-crypto";
import { useLocalSearchParams, useRouter } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { useEffect, useRef, useState } from "react";
import { ActivityIndicator, AppState, Platform, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { Button } from "../components/Button";
import { BottomTabs } from "../components/BottomTabs";
import { Entrance } from "../components/Entrance";
import { ActiveRideLocations } from "../components/ActiveRideLocations";
import { ActiveRideEmergencyStatus } from "../components/ActiveRideEmergencyStatus";
import { ActiveRideSosControl } from "../components/ActiveRideSosControl";
import { CompletedRideEmergencyHistory } from "../components/CompletedRideEmergencyHistory";
import { ActiveRideChat } from "../components/ActiveRideChat";
import { ForegroundRideSharing } from "../components/ForegroundRideSharing";
import { RideMap } from "../components/RideMap";
import { StateNotice } from "../components/StateNotice";
import { StateScreen } from "../components/StateScreen";
import { TextField } from "../components/TextField";
import { allowLocalDevHttp } from "../lib/api-base-url";
import { loadFailureMessage } from "../lib/failure-message";
import { ProfileApiError } from "../lib/profile-api";
import { createRidesApi, RidesApiError, type Community, type CommunityRole, type Ride, type RideEvent, type RideHistoryEntry, type RideIntent, type RidePoint, type RideStatistics, type RoutePlan } from "../lib/rides-api";
import { colors, radius, spacing, typography } from "../theme/tokens";

type PointDraft = { latitude: string; longitude: string };
type RouteDraft = { destination: PointDraft | null; breakpoints: PointDraft[] };
type Operation = "open" | "communities" | "community-create" | "list" | "history" | "detail" | "create" | "route" | "command";
const blankPoint = (): PointDraft => ({ latitude: "", longitude: "" });
function editPlan(plan: RoutePlan): RouteDraft {
  const edit = (point: RidePoint) => ({ latitude: String(point.latitude), longitude: String(point.longitude) });
  return { destination: plan.destination === null ? null : edit(plan.destination), breakpoints: plan.breakpoints.map(edit) };
}
function coordinates(value: PointDraft): RidePoint {
  const decimal = /^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$/;
  if (!decimal.test(value.latitude.trim()) || !decimal.test(value.longitude.trim())) throw new RidesApiError("invalid");
  const latitude = Number(value.latitude), longitude = Number(value.longitude);
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || Math.abs(latitude) > 90 || Math.abs(longitude) > 180) throw new RidesApiError("invalid");
  return { latitude, longitude };
}
function schedule(date: string, time: string): string {
  if (!/^(?!0000)\d{4}-\d{2}-\d{2}$/.test(date) || !/^\d{2}:\d{2}$/.test(time)) throw new RidesApiError("invalid");
  const value = new Date(`${date}T${time}:00`);
  const expected = date.split("-").map(Number).concat(time.split(":").map(Number));
  const actual = [value.getFullYear(), value.getMonth() + 1, value.getDate(), value.getHours(), value.getMinutes()];
  if (actual.some((part, index) => part !== expected[index]) || value.getTime() <= Date.now()) throw new RidesApiError("invalid");
  return value.toISOString();
}
function rideLabel(ride: Ride) {
  return `${ride.mode === "scheduled" ? "Scheduled ride" : "Immediate ride"} · ${new Date(ride.scheduledFor ?? ride.createdAt).toLocaleString()}`;
}
function rideDuration(seconds: number) {
  const hours = Math.floor(seconds / 3600), minutes = Math.floor((seconds % 3600) / 60);
  return hours ? `${hours}h ${minutes}m` : minutes ? `${minutes}m` : `${seconds}s`;
}

export default function Rides() {
  const { isLoaded, isSignedIn, userId, sessionId, getToken } = useAccountAuth();
  const router = useRouter();
  if (!isLoaded || !isSignedIn || !userId || !sessionId) {
    return <StateScreen title="Rides unavailable" message="Return home and check your sign-in status.">
      <Button label="Back to home" onPress={() => router.replace("/home")} />
    </StateScreen>;
  }
  return <RideWorkspace key={`${userId}:${sessionId}`} identityKey={userId} getToken={getToken} />;
}

function RideWorkspace({ identityKey, getToken }: { identityKey: string; getToken: () => Promise<string | null> }) {
  const insets = useSafeAreaInsets();
  const [opened, setOpened] = useState(false);
  const [communities, setCommunities] = useState<Community[]>([]);
  const [communityCursor, setCommunityCursor] = useState<string | null>(null);
  const [communityName, setCommunityName] = useState("");
  const [communityCreation, setCommunityCreation] = useState<{ name: string; key: string } | null>(null);
  const [community, setCommunity] = useState<Community | null>(null);
  const [role, setRole] = useState<CommunityRole>("Member");
  const [rides, setRides] = useState<Ride[]>([]);
  const [rideCursor, setRideCursor] = useState<string | null>(null);
  const [history, setHistory] = useState<RideHistoryEntry[]>([]);
  const [historyStatistics, setHistoryStatistics] = useState<RideStatistics | null>(null);
  const [historyCursor, setHistoryCursor] = useState<string | null>(null);
  const [historyLoaded, setHistoryLoaded] = useState(false);
  const [selected, setSelected] = useState<Ride | null>(null);
  const [plan, setPlan] = useState<RoutePlan | null>(null);
  const [draft, setDraft] = useState<RouteDraft>({ destination: null, breakpoints: [] });
  const [routeReload, setRouteReload] = useState(false);
  const [commandReload, setCommandReload] = useState(false);
  const [mode, setMode] = useState<"immediate" | "scheduled">("immediate");
  const [date, setDate] = useState("");
  const [time, setTime] = useState("");
  const [creation, setCreation] = useState<{ key: string; intent: RideIntent } | null>(null);
  const [endConfirmation, setEndConfirmation] = useState(false);
  const [notice, setNotice] = useState<{ title: string; message: string; error?: boolean } | null>(null);
  const [eventBaseline, setEventBaseline] = useState<string | null>(null);
  const [eventUpdates, setEventUpdates] = useState<RideEvent[]>([]);
  const [eventWarning, setEventWarning] = useState(false);
  const [mapPick, setMapPick] = useState<"destination" | "breakpoint" | null>(null);
  const [busy, setBusy] = useState<Operation | null>(null);
  const [blocked, setBlocked] = useState(false);
  const pending = useRef(false);
  const initialLoadAttempted = useRef(false);
  const active = useRef(true);
  const controller = useRef<AbortController | null>(null);
  useEffect(() => {
    active.current = true;
    return () => { active.current = false; controller.current?.abort(); pending.current = false; initialLoadAttempted.current = false; };
  }, []);
  const eventCommunityId = community?.id;
  useEffect(() => {
    if (!eventCommunityId || eventBaseline === null || blocked) return;
    const communityId = eventCommunityId;
    const abort = new AbortController();
    let cursor = eventBaseline;
    let checking = false;
    let foreground = AppState.currentState === "active";
    let client: ReturnType<typeof createRidesApi>;
    try { client = createRidesApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
      fetcher: expoFetch, allowLocalHttp: allowLocalDevHttp(Platform.OS) }); }
    catch { return; }
    async function check() {
      if (!foreground || checking || abort.signal.aborted) return;
      checking = true;
      try {
        let hasMore = true;
        for (let page = 0; page < 10 && hasMore; page++) {
          const result = await client.events(communityId, cursor, abort.signal);
          if (abort.signal.aborted) return;
          cursor = result.nextCursor; hasMore = result.hasMore;
          if (result.events.length) setEventUpdates((current) => {
            const unique = new Map([...result.events, ...current].map((event) => [event.sequence, event]));
            return [...unique.values()].sort((left, right) => BigInt(right.sequence) > BigInt(left.sequence) ? 1 : -1).slice(0, 10);
          });
        }
        setEventWarning(false);
      } catch (error) {
        if (abort.signal.aborted) return;
        if (error instanceof RidesApiError && (error.kind === "authentication" || error.kind === "forbidden")) {
          setCommunities([]); setCommunity(null); setRides([]); setHistory([]); setHistoryStatistics(null); setHistoryLoaded(false); setSelected(null); setPlan(null);
          setDraft({ destination: null, breakpoints: [] }); setCreation(null); setCommunityCreation(null);
          setCommunityName(""); setEventUpdates([]); setOpened(false); setBlocked(true);
        } else setEventWarning(true);
      } finally { checking = false; }
    }
    const subscription = AppState.addEventListener("change", (state) => {
      foreground = state === "active";
      if (foreground) void check();
    });
    const timer = setInterval(() => { void check(); }, 15000);
    void check();
    return () => { abort.abort(); clearInterval(timer); subscription?.remove(); };
  }, [eventCommunityId, eventBaseline, blocked, getToken]);
  let api: ReturnType<typeof createRidesApi> | null = null;
  try { api = createRidesApi({ baseUrl: process.env.EXPO_PUBLIC_GROUPIFY_API_URL, getToken,
    fetcher: expoFetch, allowLocalHttp: allowLocalDevHttp(Platform.OS) }); }
  catch { /* The configuration notice provides the next action. */ }

  const canManage = role === "Leader" || role === "Co-leader";
  const editableRoute = canManage && selected?.state === "draft";
  const dirtyRoute = plan !== null && JSON.stringify(draft) !== JSON.stringify(editPlan(plan));
  const unavailable = !!busy || blocked;

  async function run<T>(operation: Operation, work: (client: NonNullable<typeof api>, signal: AbortSignal) => Promise<T>, apply: (value: T) => void) {
    if (!api || pending.current || blocked) return;
    pending.current = true;
    const abort = new AbortController(); controller.current = abort;
    setBusy(operation); setNotice(null);
    try {
      const value = await work(api, abort.signal);
      if (active.current && !abort.signal.aborted) apply(value);
    } catch (error) {
      if (!active.current || abort.signal.aborted) return;
      const kind = error instanceof RidesApiError || error instanceof ProfileApiError ? error.kind : "unavailable";
      if (kind === "authentication" || kind === "forbidden") {
        setCommunities([]); setCommunity(null); setRides([]); setHistory([]); setHistoryStatistics(null); setHistoryLoaded(false); setSelected(null); setPlan(null);
        setDraft({ destination: null, breakpoints: [] }); setCreation(null); setCommunityCreation(null); setCommunityName("");
        setEventBaseline(null); setEventUpdates([]); setMapPick(null); setOpened(false); setBlocked(true);
        setNotice({ title: "Rides unavailable", message: "Your account cannot access these rides. Return home and check your sign-in status.", error: true });
      } else if (operation === "route" && kind !== "invalid") {
        setRouteReload(true);
        setNotice({ title: kind === "conflict" ? "The saved route changed" : "Route save could not be confirmed",
          message: "Your edits are still here. Reload the saved route before saving again. Reload replaces unsaved edits.", error: true });
      } else if (operation === "community-create") {
        if (kind === "invalid") setCommunityCreation(null);
        setNotice({ title: kind === "invalid" ? "Check the community name" : "Community creation could not be confirmed",
          message: kind === "invalid" ? "Use a name of up to 100 characters without control characters." : "Retry the same community request to safely recover its result.", error: true });
      } else if (operation === "create") {
        if (kind === "invalid") setCreation(null);
        setNotice({ title: kind === "invalid" ? "Check the ride time" : "Creation could not be confirmed",
          message: kind === "invalid" ? "Choose a valid future date and time in your device timezone." : "Retry the same creation request to safely recover its result.", error: true });
      } else if (operation === "command") {
        setCommandReload(true);
        setNotice({ title: "Ride update could not be confirmed", message: "Refresh the ride to check its current state before making another change.", error: true });
      } else {
        const loading = operation === "open" || operation === "communities" || operation === "list" || operation === "history";
        setNotice({ title: kind === "invalid" ? "Check the coordinates" : kind === "conflict" ? "The ride changed" : "Rides could not be loaded",
          message: kind === "invalid" ? "Enter decimal latitude from −90 to 90 and longitude from −180 to 180."
            : loading && kind !== "conflict" ? loadFailureMessage(error) : "Refresh to check the latest ride state before trying again.", error: true });
      }
    } finally {
      if (active.current && !abort.signal.aborted) { pending.current = false; setBusy(null); }
    }
  }

  function showDetail(value: { detail: Awaited<ReturnType<NonNullable<typeof api>["get"]>>; route: RoutePlan }) {
    setSelected(value.detail.ride); setRole(value.detail.role); setPlan(value.route); setDraft(editPlan(value.route));
    setRouteReload(false); setCommandReload(false); setEndConfirmation(false); setMapPick(null);
  }
  function open() {
    void run("open", async (client, signal) => { await client.bootstrap(signal); return client.communities(undefined, signal); }, (page) => {
      setCommunities(page.communities); setCommunityCursor(page.nextCursor); setOpened(true);
    });
  }
  useEffect(() => {
    if (!api || initialLoadAttempted.current) return;
    initialLoadAttempted.current = true;
    open();
    // The first load is scoped to this mounted rider session; later renders use explicit refresh.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [api]);
  // Home and Groups link straight to a community (and optionally one ride). Each target is used once,
  // after the previous request settles, through the same guarded request path as a tap.
  const params = useLocalSearchParams<{ community?: string; ride?: string }>();
  const deepLink = useRef({ community: typeof params.community === "string" ? params.community : null,
    ride: typeof params.ride === "string" ? params.ride : null });
  useEffect(() => {
    const target = deepLink.current;
    if (busy || blocked || !opened || pending.current) return;
    if (target.community && !community) {
      const match = communities.find((item) => item.id === target.community);
      target.community = null;
      if (match) openCommunity(match); else target.ride = null;
    } else if (target.ride && community && !selected) {
      const rideId = target.ride;
      target.ride = null;
      openRide(rideId);
    }
  });
  function openCommunity(value: Community, more = false) {
    void run("list", async (client, signal) => ({ baseline: more ? null : await client.events(value.id, undefined, signal),
      page: await client.list(value.id, more ? rideCursor ?? undefined : undefined, signal) }), ({ baseline, page }) => {
      setCommunity(value); setRole(page.role); setSelected(null); setPlan(null); setRouteReload(false); setMapPick(null);
      if (!more) { setHistory([]); setHistoryStatistics(null); setHistoryCursor(null); setHistoryLoaded(false); }
      if (baseline) { setEventBaseline(baseline.nextCursor); setEventUpdates([]); setEventWarning(false); }
      if (page.role === "Member" && creation) {
        setCreation(null);
        setNotice({ title: "Ride management permission changed", message: "Your current community role can view and join active rides." });
      }
      setRides((current) => more ? [...new Map([...current, ...page.rides].map((ride) => [ride.id, ride])).values()] : page.rides);
      setRideCursor(page.nextCursor);
    });
  }
  function loadHistory(more = false) {
    if (!community) return;
    const communityId = community.id;
    void run("history", async (client, signal) => {
      if (more) return { page: await client.history(communityId, historyCursor ?? undefined, signal), statistics: null };
      const [page, statistics] = await Promise.all([client.history(communityId, undefined, signal), client.statistics(communityId, signal)]);
      return { page, statistics };
    }, ({ page, statistics }) => {
      setRole(page.role);
      setHistory((current) => more ? [...new Map([...current, ...page.rides].map((entry) => [entry.ride.id, entry])).values()] : page.rides);
      if (statistics) setHistoryStatistics(statistics);
      setHistoryCursor(page.nextCursor); setHistoryLoaded(true);
    });
  }
  function createCommunity() {
    if (!api || pending.current || blocked) return;
    const normalized = communityName.normalize("NFC").trim();
    if (!communityCreation && (!normalized || Array.from(normalized).length > 100 || /[\p{Cc}\p{Cs}]/u.test(normalized))) {
      setNotice({ title: "Check the community name", message: "Use a name of up to 100 characters without control characters.", error: true }); return;
    }
    let request = communityCreation;
    try { request ??= { name: normalized, key: randomUUID() }; }
    catch { setNotice({ title: "Community creation unavailable", message: "Please try a configured development build.", error: true }); return; }
    const intention = request;
    setCommunityCreation(intention);
    void run("community-create", async (client, signal) => {
      const created = await client.createCommunity(intention.name, intention.key, signal);
      const baseline = await client.events(created.id, undefined, signal);
      return { created, baseline, page: await client.list(created.id, undefined, signal) };
    }, ({ created, baseline, page }) => {
      const selectedCommunity = { ...created, role: page.role };
      setCommunities((current) => [...current.filter((item) => item.id !== created.id), selectedCommunity]);
      setCommunity(selectedCommunity); setRole(page.role); setRides(page.rides); setRideCursor(page.nextCursor);
      setHistory([]); setHistoryStatistics(null); setHistoryCursor(null); setHistoryLoaded(false);
      setEventBaseline(baseline.nextCursor); setEventUpdates([]); setEventWarning(false);
      setCommunityCreation(null); setCommunityName("");
    });
  }
  function openRide(id: string) {
    if (!community) return;
    void run("detail", async (client, signal) => ({ detail: await client.get(community.id, id, signal), route: await client.route(community.id, id, signal) }), showDetail);
  }
  function createRide() {
    if (!community || !api || pending.current || blocked) return;
    let intention = creation;
    if (!intention) {
      try {
        intention = { key: randomUUID(), intent: mode === "immediate" ? { mode } : { mode, scheduledFor: schedule(date, time) } };
      } catch {
        setNotice({ title: "Check the ride time", message: "Choose a valid future date and time in your device timezone.", error: true }); return;
      }
    }
    const request = intention;
    setCreation(request);
    void run("create", async (client, signal) => {
      const id = await client.create(community.id, request.intent, request.key, signal);
      return { detail: await client.get(community.id, id, signal), route: await client.route(community.id, id, signal) };
    }, (value) => { setCreation(null); showDetail(value); });
  }
  function command(action: "start" | "end" | "join" | "leave") {
    if (!community || !selected) return;
    void run("command", async (client, signal) => {
      if (action === "start" || action === "end") await client.transition(community.id, selected.id, action, signal);
      else await client.participate(community.id, selected.id, action === "join", signal);
      return { detail: await client.get(community.id, selected.id, signal), route: await client.route(community.id, selected.id, signal) };
    }, (value) => { showDetail(value); if (action === "end") { setHistory([]); setHistoryStatistics(null); setHistoryCursor(null); setHistoryLoaded(false); } });
  }
  function saveRoute() {
    if (!community || !selected || !plan || routeReload) return;
    let input;
    try { input = { expectedRevision: plan.revision, destination: draft.destination === null ? null : coordinates(draft.destination), breakpoints: draft.breakpoints.map(coordinates) }; }
    catch { setNotice({ title: "Check the coordinates", message: "Enter decimal latitude from −90 to 90 and longitude from −180 to 180.", error: true }); return; }
    void run("route", (client, signal) => client.saveRoute(community.id, selected.id, input, signal), (saved) => {
      setPlan(saved); setDraft(editPlan(saved)); setNotice({ title: "Route saved", message: "The destination and breakpoint order have been saved." });
    });
  }
  function pickPoint(point: RidePoint) {
    if (!mapPick || !editableRoute) return;
    const selectedPoint = { latitude: String(point.latitude), longitude: String(point.longitude) };
    setDraft((current) => mapPick === "destination" ? { ...current, destination: selectedPoint }
      : { ...current, breakpoints: [...current.breakpoints, selectedPoint] });
    setMapPick(null);
    setNotice({ title: "Waypoint selected", message: "Save the route to keep the selected point and update the map preview." });
  }
  function editPoint(index: number | null, field: keyof PointDraft, value: string) {
    setDraft((current) => index === null
      ? { ...current, destination: { ...current.destination!, [field]: value } }
      : { ...current, breakpoints: current.breakpoints.map((point, position) => position === index ? { ...point, [field]: value } : point) });
  }
  function movePoint(index: number, direction: number) {
    setDraft((current) => {
      const points = [...current.breakpoints];
      [points[index], points[index + direction]] = [points[index + direction], points[index]];
      return { ...current, breakpoints: points };
    });
  }
  function pointFields(point: PointDraft, index: number | null) {
    const label = index === null ? "Destination" : `Breakpoint ${index + 1}`;
    return <View style={styles.group} key={label}>
      <Text style={styles.subheading}>{label}</Text>
      <TextField label={`${label} latitude`} value={point.latitude} keyboardType="numbers-and-punctuation" editable={!unavailable} onChangeText={(value) => editPoint(index, "latitude", value)} />
      <TextField label={`${label} longitude`} value={point.longitude} keyboardType="numbers-and-punctuation" editable={!unavailable} onChangeText={(value) => editPoint(index, "longitude", value)} />
      {index === null ? <Button label="Remove destination" variant="text" disabled={unavailable} onPress={() => setDraft((current) => ({ ...current, destination: null }))} /> : <>
        <Button label={`Move breakpoint ${index + 1} up`} variant="text" disabled={unavailable || index === 0} onPress={() => movePoint(index, -1)} />
        <Button label={`Move breakpoint ${index + 1} down`} variant="text" disabled={unavailable || index === draft.breakpoints.length - 1} onPress={() => movePoint(index, 1)} />
        <Button label={`Remove breakpoint ${index + 1}`} variant="text" disabled={unavailable} onPress={() => setDraft((current) => ({ ...current, breakpoints: current.breakpoints.filter((_, position) => position !== index) }))} />
      </>}
    </View>;
  }

  return <View style={styles.screen}><ScrollView style={styles.scroll} keyboardShouldPersistTaps="handled" contentContainerStyle={[
    styles.content, { paddingTop: insets.top + spacing.lg, paddingBottom: insets.bottom + spacing.xl },
  ]}>
    <StatusBar style="dark" />
    <Entrance style={styles.pageHeading}>
      <Text style={styles.eyebrow}>{selected ? "YOUR JOURNEY" : community ? "COMMUNITY RIDES" : "MOVE TOGETHER"}</Text>
      <Text accessibilityRole="header" style={styles.title}>{selected ? "Ride details" : community ? community.name : "Rides"}</Text>
      <Text style={styles.intro}>{selected ? "Your route and ride activity in one place." : community ? "Choose a ride, or plan the next one together." : "Find your community and the rides you share."}</Text>
    </Entrance>
    {!api ? <StateNotice title="Rides unavailable" message="Rides are not available in this build. Please use a configured development build." /> : <>
      {!opened && !blocked ? busy === "open" ? <View style={styles.loadingRow}>
        <ActivityIndicator color={colors.brand} /><Text style={styles.muted}>Finding your communities…</Text>
      </View> : <Button label="Try loading rides again" disabled={unavailable} onPress={open} /> : null}
      {opened && !community ? <>
        {communities.length === 0 ? <StateNotice title="Your first ride starts here" message="Create a community to plan rides with your group." /> : null}
        {communities.map((item, index) => <Entrance key={item.id} delay={Math.min(index, 5) * 60}><Pressable accessibilityRole="button" accessibilityLabel={item.name}
          disabled={unavailable || !!communityCreation} onPress={() => openCommunity(item)}
          style={({ pressed }) => [styles.selectionCard, pressed && styles.pressed]}>
          <View style={styles.communitySymbol}><Text style={styles.communitySymbolText}>{item.name.slice(0, 1).toUpperCase()}</Text></View>
          <View style={styles.selectionCopy}><Text style={styles.cardTitle}>{item.name}</Text><Text style={styles.cardMeta}>{item.role} · Community</Text></View>
          <Text style={styles.chevron}>›</Text>
        </Pressable></Entrance>)}
        {communityCursor ? <Button label="More communities" disabled={unavailable} onPress={() => {
          void run("communities", (client, signal) => client.communities(communityCursor, signal), (page) => {
            setCommunities((current) => [...new Map([...current, ...page.communities].map((item) => [item.id, item])).values()]); setCommunityCursor(page.nextCursor);
          });
        }} /> : null}
        <Button label="Refresh communities" variant="text" disabled={unavailable} onPress={open} />
        <View style={styles.panel}>
          <Text accessibilityRole="header" style={styles.subheading}>Create a community</Text>
          <Text style={styles.muted}>Give your group a name to start planning rides.</Text>
          <TextField label="Community name" value={communityName} editable={!unavailable && !communityCreation} onChangeText={setCommunityName} />
          <Button label={communityCreation ? "Retry community creation" : "Create community"} disabled={unavailable} loading={busy === "community-create"} onPress={createCommunity} />
        </View>
      </> : null}
      {community && !selected ? <>
        {rides.length === 0 ? <StateNotice title="No rides yet" message="Your community has no rides to show." /> : null}
        {rides.map((ride, index) => <Entrance key={ride.id} delay={Math.min(index, 5) * 60}><Pressable accessibilityRole="button" accessibilityLabel={rideLabel(ride)}
          disabled={unavailable} onPress={() => openRide(ride.id)} style={({ pressed }) => [styles.rideCard, pressed && styles.pressed]}>
          <View style={styles.rideCardTop}>
            <Text style={[styles.statusPill, ride.state === "active" && styles.statusActive]}>{ride.state === "draft" ? "Draft" : ride.state === "active" ? "Active" : "Completed"}</Text>
            {ride.joined ? <Text style={styles.joined}>● Joined</Text> : null}
          </View>
          <Text style={styles.cardTitle}>{ride.mode === "scheduled" ? "Scheduled ride" : "Immediate ride"}</Text>
          <View style={styles.rideCardBottom}><Text style={styles.cardMeta}>{new Date(ride.scheduledFor ?? ride.createdAt).toLocaleString()}</Text><Text style={styles.chevron}>›</Text></View>
        </Pressable></Entrance>)}
        {rideCursor ? <Button label="More rides" disabled={unavailable} onPress={() => openCommunity(community, true)} /> : null}
        <Button label="Refresh rides" variant="text" disabled={unavailable} onPress={() => openCommunity(community)} />
        <View style={styles.panel}>
          <Text accessibilityRole="header" style={styles.subheading}>My completed rides</Text>
          <Text style={styles.muted}>Rides you joined, with their saved route and time.</Text>
          {!historyLoaded ? <Button label="Load my history" disabled={unavailable} loading={busy === "history"} onPress={() => loadHistory()} /> : <>
            {historyStatistics ? <View style={styles.group}>
              <Text style={styles.body}>{historyStatistics.completedRides} completed {historyStatistics.completedRides === 1 ? "ride" : "rides"} · {rideDuration(historyStatistics.totalDurationSeconds)} total</Text>
              {historyStatistics.latestRideAt ? <Text style={styles.cardMeta}>Latest · {new Date(historyStatistics.latestRideAt).toLocaleString()}</Text> : null}
            </View> : null}
            {history.length === 0 ? <Text style={styles.body}>No completed rides you joined yet.</Text> : null}
            {history.map(({ ride, durationSeconds, destination, breakpointCount }) => <Pressable key={ride.id} accessibilityRole="button"
              accessibilityLabel={`Completed ${ride.mode} ride, ${rideDuration(durationSeconds)}`} disabled={unavailable}
              onPress={() => openRide(ride.id)} style={({ pressed }) => [styles.rideCard, pressed && styles.pressed]}>
              <Text style={styles.cardTitle}>{ride.mode === "scheduled" ? "Scheduled ride" : "Immediate ride"}</Text>
              <Text style={styles.cardMeta}>{new Date(ride.endedAt!).toLocaleString()} · {rideDuration(durationSeconds)}</Text>
              <Text style={styles.cardMeta}>{destination ? `Destination ${destination.latitude}, ${destination.longitude}` : "No destination set"} · {breakpointCount} {breakpointCount === 1 ? "breakpoint" : "breakpoints"}</Text>
            </Pressable>)}
            {historyCursor ? <Button label="More history" disabled={unavailable} loading={busy === "history"} onPress={() => loadHistory(true)} /> : null}
            <Button label="Refresh my history" variant="text" disabled={unavailable} onPress={() => loadHistory()} />
          </>}
        </View>
        {canManage ? <View style={styles.panel}>
          <Text accessibilityRole="header" style={styles.subheading}>Create a ride</Text>
          <View accessibilityRole="radiogroup" style={styles.row}>
            {(["immediate", "scheduled"] as const).map((value) => <Pressable key={value} accessibilityRole="radio" accessibilityState={{ checked: mode === value, disabled: unavailable || !!creation }} disabled={unavailable || !!creation} onPress={() => setMode(value)} style={[styles.choice, mode === value && styles.choiceSelected]}>
              <Text style={[styles.body, mode === value && styles.chosen]}>{value === "immediate" ? "Immediate" : "Scheduled"}</Text>
            </Pressable>)}
          </View>
          {mode === "scheduled" ? <>
            <Text style={styles.body}>Use your device timezone, {Intl.DateTimeFormat().resolvedOptions().timeZone}.</Text>
            <TextField label="Scheduled date" placeholder="YYYY-MM-DD" value={date} editable={!unavailable && !creation} onChangeText={setDate} />
            <TextField label="Scheduled time" placeholder="HH:mm" value={time} editable={!unavailable && !creation} onChangeText={setTime} />
          </> : null}
          <Button label={creation ? "Retry creation" : "Create ride"} loading={busy === "create"} disabled={unavailable} onPress={createRide} />
        </View> : null}
        <Button label="Back to communities" variant="text" disabled={unavailable || !!creation} onPress={() => {
          setCommunity(null); setRides([]); setHistory([]); setHistoryStatistics(null); setHistoryCursor(null); setHistoryLoaded(false); setEventBaseline(null); setEventUpdates([]); setNotice(null);
        }} />
      </> : null}
      {selected && plan ? <>
        <Entrance style={styles.detailSummary}>
          <Text style={styles.cardMeta}>{rideLabel(selected)}</Text>
          <Text style={styles.subheading}>{selected.state === "draft" ? "Draft" : selected.state === "active" ? "Active" : "Completed"}{selected.joined ? " · Joined" : ""}</Text>
        </Entrance>
        <Entrance delay={90} style={styles.routePanel}>
          <Text accessibilityRole="header" style={styles.subheading}>Route</Text>
          <RideMap plan={plan} onPick={mapPick ? pickPoint : undefined} />
        </Entrance>
        {editableRoute && Platform.OS === "android" && Constants.appOwnership !== "expo" ? <>
          <Text style={styles.body}>The map shows saved waypoints. Select a point on the map, then save the route to keep it.</Text>
          <Button label={mapPick === "destination" ? "Cancel map selection" : "Choose destination on map"} variant="text"
            disabled={unavailable} onPress={() => setMapPick((current) => current === "destination" ? null : "destination")} />
          <Button label={mapPick === "breakpoint" ? "Cancel breakpoint selection" : "Add breakpoint from map"} variant="text"
            disabled={unavailable} onPress={() => setMapPick((current) => current === "breakpoint" ? null : "breakpoint")} />
        </> : null}
        {editableRoute ? <>
          {draft.destination ? pointFields(draft.destination, null) : <Button label="Add destination" variant="text" disabled={unavailable} onPress={() => setDraft((current) => ({ ...current, destination: blankPoint() }))} />}
          {draft.breakpoints.map((point, index) => pointFields(point, index))}
          <Button label="Add breakpoint" variant="text" disabled={unavailable} onPress={() => setDraft((current) => ({ ...current, breakpoints: [...current.breakpoints, blankPoint()] }))} />
          <Button label="Save route" loading={busy === "route"} disabled={unavailable || routeReload || !dirtyRoute} onPress={saveRoute} />
        </> : Platform.OS === "android" ? <>
          {plan.destination ? <Text style={styles.body}>Destination · {plan.destination.latitude}, {plan.destination.longitude}</Text> : null}
          {plan.breakpoints.map((point, index) => <Text key={index} style={styles.body}>Breakpoint {index + 1} · {point.latitude}, {point.longitude}</Text>)}
          {!plan.destination && plan.breakpoints.length === 0 ? <Text style={styles.body}>No route has been set.</Text> : null}
        </> : null}
        <Button label={dirtyRoute || routeReload ? "Reload saved route" : "Refresh ride"} variant="text" disabled={unavailable} onPress={() => openRide(selected.id)} />
        {canManage && selected.state === "draft" ? <Button label="Start ride" disabled={unavailable || dirtyRoute || routeReload || commandReload} loading={busy === "command"} onPress={() => command("start")} /> : null}
        {selected.state === "active" ? <>
          <Button label={selected.joined ? "Leave ride" : "Join ride"} disabled={unavailable || commandReload} loading={busy === "command"} onPress={() => command(selected.joined ? "leave" : "join")} />
          {selected.joined && busy !== "command" ? <ActiveRideSosControl key={`sos:${community?.id}:${selected.id}`}
            api={api} identityKey={identityKey} communityId={community!.id} rideId={selected.id} /> : null}
          {selected.joined && busy !== "command" ? <ActiveRideEmergencyStatus key={`emergencies:${community?.id}:${selected.id}`}
            api={api} communityId={community!.id} rideId={selected.id} role={role} /> : null}
          {selected.joined && Platform.OS === "android" && Constants.appOwnership !== "expo" ?
            (busy !== "command" ? <ForegroundRideSharing key={`${community?.id}:${selected.id}`} api={api} identityKey={identityKey} communityId={community!.id} rideId={selected.id} /> : null) :
            <StateNotice title="Location sharing" message={selected.joined
              ? "Sharing is unavailable on this device. You can still check recent rider positions below."
              : "Join this ride to become eligible for a separate location-sharing choice. Joining alone does not collect or share your position."} />}
          {selected.joined && busy !== "command" ? <ActiveRideLocations key={`locations:${community?.id}:${selected.id}`}
            api={api} communityId={community!.id} rideId={selected.id} /> : null}
          {selected.joined && busy !== "command" ? <ActiveRideChat key={`chat:${community?.id}:${selected.id}`}
            api={api} identityKey={identityKey} communityId={community!.id} rideId={selected.id} role={role} /> : null}
          {canManage ? <>
            {endConfirmation ? <>
              <StateNotice title="End this ride?" message="Ending the ride closes active participation and adds it to completed ride history." />
              <Button label="Confirm end ride" disabled={unavailable || commandReload} onPress={() => command("end")} />
              <Button label="Keep ride active" variant="text" disabled={unavailable} onPress={() => setEndConfirmation(false)} />
            </> : <Button label="End ride" variant="text" disabled={unavailable || commandReload} onPress={() => setEndConfirmation(true)} />}
          </> : null}
        </> : null}
        {selected.state === "completed" ? <CompletedRideEmergencyHistory key={`sos-history:${community?.id}:${selected.id}`}
          api={api} communityId={community!.id} rideId={selected.id} /> : null}
        <Button label={dirtyRoute ? "Discard edits and return to rides" : "Back to rides"} variant="text" disabled={unavailable} onPress={() => { if (community) openCommunity(community); }} />
      </> : null}
      {community && eventUpdates.length > 0 ? <View style={styles.group}>
        <Text accessibilityRole="header" style={styles.subheading}>Ride updates</Text>
        {eventUpdates.map((event) => <View key={event.sequence} style={styles.group}>
          <Text style={styles.body}>Ride {event.kind} · {new Date(event.occurredAt).toLocaleString()}</Text>
          <Button label={`View ${event.kind} ride`} variant="text" disabled={unavailable} onPress={() => openRide(event.rideId)} />
        </View>)}
      </View> : null}
      {community && eventWarning ? <StateNotice title="Ride updates unavailable" message="Refresh rides to check for recent changes." /> : null}
    </>}
    {notice ? <StateNotice kind={notice.error ? "error" : "info"} title={notice.title} message={notice.message} /> : null}
  </ScrollView>{!selected ? <BottomTabs active="rides" bottomInset={insets.bottom} /> : null}</View>;
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  scroll: { flex: 1 },
  content: { width: "100%", maxWidth: 520, alignSelf: "center", paddingHorizontal: spacing.xl, gap: spacing.lg },
  pageHeading: { gap: spacing.sm, marginBottom: spacing.sm },
  eyebrow: { ...typography.caption, color: colors.brand, letterSpacing: 1.3 },
  title: { ...typography.display, color: colors.text },
  intro: { ...typography.bodySmall, color: colors.textMuted },
  subheading: { ...typography.heading3, color: colors.text },
  body: { ...typography.body, color: colors.text },
  muted: { ...typography.bodySmall, color: colors.textMuted },
  loadingRow: { flexDirection: "row", alignItems: "center", gap: spacing.md, padding: spacing.lg },
  group: { gap: spacing.md, paddingVertical: spacing.md },
  panel: { gap: spacing.md, padding: spacing.lg, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xxl },
  selectionCard: { flexDirection: "row", alignItems: "center", gap: spacing.md, minHeight: 86, padding: spacing.lg, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xl },
  communitySymbol: { width: 48, height: 48, backgroundColor: colors.accentSoft, borderRadius: radius.lg, alignItems: "center", justifyContent: "center" },
  communitySymbolText: { ...typography.heading2, color: colors.brand },
  selectionCopy: { flex: 1, gap: spacing.xs },
  cardTitle: { ...typography.body, color: colors.text, fontFamily: "Inter_700Bold" },
  cardMeta: { ...typography.bodySmall, color: colors.textMuted },
  chevron: { fontSize: 28, lineHeight: 30, color: colors.brand },
  rideCard: { padding: spacing.lg, gap: spacing.md, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, borderRadius: radius.xl },
  rideCardTop: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  statusPill: { ...typography.caption, color: colors.textMuted, backgroundColor: colors.surfaceMuted, overflow: "hidden", borderRadius: radius.pill, paddingHorizontal: spacing.md, paddingVertical: spacing.sm },
  statusActive: { color: colors.successText, backgroundColor: colors.successBackground },
  joined: { ...typography.caption, color: colors.successText },
  rideCardBottom: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  detailSummary: { padding: spacing.lg, gap: spacing.sm, backgroundColor: colors.surface, borderRadius: radius.xl },
  routePanel: { gap: spacing.md, padding: spacing.lg, backgroundColor: colors.surface, borderRadius: radius.xl },
  row: { flexDirection: "row", flexWrap: "wrap", gap: spacing.md },
  choice: { minHeight: 48, paddingHorizontal: spacing.lg, paddingVertical: spacing.md, justifyContent: "center", borderRadius: radius.pill, backgroundColor: colors.surfaceMuted },
  choiceSelected: { backgroundColor: colors.accentSoft },
  chosen: { color: colors.brand, fontFamily: "Inter_700Bold" },
  pressed: { opacity: 0.75 },
});
