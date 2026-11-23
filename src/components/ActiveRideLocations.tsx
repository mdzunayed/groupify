import Constants from "expo-constants";
import { useEffect, useRef, useState } from "react";
import { AppState, Platform, StyleSheet, Text, View } from "react-native";

import { createRidesApi, type RideLiveLocation } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";
import { Button } from "./Button";
import { LiveRideMap } from "./LiveRideMap";
import { StateNotice } from "./StateNotice";

type Client = ReturnType<typeof createRidesApi>;
type Status = "idle" | "loading" | "ready" | "error";

export function ActiveRideLocations({ api, communityId, rideId }: { api: Client; communityId: string; rideId: string }) {
  const currentApi = useRef(api);
  const [visible, setVisible] = useState(false);
  const [status, setStatus] = useState<Status>("idle");
  const [locations, setLocations] = useState<readonly RideLiveLocation[]>([]);
  const [updatedAt, setUpdatedAt] = useState<number | null>(null);
  const [refresh, setRefresh] = useState(0);
  useEffect(() => { currentApi.current = api; }, [api]);

  useEffect(() => {
    if (!visible) return;
    let enabled = true;
    let loading = false;
    let foreground = AppState.currentState === "active";
    let controller: AbortController | null = null;
    async function load() {
      if (!enabled || !foreground || loading) return;
      loading = true;
      controller = new AbortController();
      const signal = controller.signal;
      setStatus((current) => current === "idle" || current === "error" ? "loading" : current);
      try {
        const points: RideLiveLocation[] = [];
        let after: string | undefined;
        for (let count = 0; count < 20; count++) {
          const page = await currentApi.current.locations(communityId, rideId, after, signal);
          points.push(...page.locations);
          if (!page.nextCursor) {
            if (enabled && !signal.aborted) { setLocations(points); setUpdatedAt(Date.now()); setStatus("ready"); }
            return;
          }
          after = page.nextCursor;
        }
        throw new Error("Location page limit reached");
      } catch {
        if (enabled && !signal.aborted) { setLocations([]); setUpdatedAt(null); setStatus("error"); }
      } finally { loading = false; controller = null; }
    }
    const listener = AppState.addEventListener("change", (state) => {
      foreground = state === "active";
      if (!foreground) { controller?.abort(); setLocations([]); setUpdatedAt(null); setVisible(false); setStatus("idle"); }
    });
    const timer = setInterval(() => { void load(); }, 15000);
    void load();
    return () => { enabled = false; controller?.abort(); clearInterval(timer); listener?.remove(); };
    // The ride and explicit visibility own this polling lifecycle; currentApi follows rerenders.
  }, [visible, communityId, rideId, refresh]);

  if (!visible) return <Button label="Show current rider locations" variant="text" onPress={() => { setStatus("idle"); setVisible(true); }} />;
  return <View style={styles.group}>
    <Text accessibilityRole="header" style={styles.heading}>Recent rider locations</Text>
    <Text style={styles.body}>Only current, consenting participants with a point from the last 15 minutes appear. This view refreshes while the app is open.</Text>
    {status === "loading" ? <StateNotice title="Loading locations" message="Checking the current ride and consent states." kind="loading" /> : null}
    {status === "error" ? <StateNotice title="Locations unavailable" message="Current ride locations could not be confirmed. No older points are displayed; refresh to try again." kind="error" /> : null}
    {status === "ready" && locations.length === 0 ? <StateNotice title="No recent locations" message="No current, consenting rider has a recent acknowledged point." /> : null}
    {status === "ready" && locations.length > 0 ? <>
      {Platform.OS === "android" && Constants.appOwnership !== "expo" ? <LiveRideMap locations={locations} /> :
        <StateNotice title="Location map" message="Map markers are available in the Android development build. Current points are listed below." />}
      {locations.map((location, index) => {
        const age = Math.max(0, Math.floor(((updatedAt ?? Date.parse(location.receivedAt)) - Date.parse(location.capturedAt)) / 1000));
        return <Text key={location.accountId} style={styles.body}>Rider {index + 1} · {location.latitude}, {location.longitude} · ±{location.accuracyM} m · {age < 60 ? `${age} seconds` : `${Math.floor(age / 60)} minutes`} old</Text>;
      })}
      <Text style={styles.note}>These are server-reported last points, not proof that another rider viewed them. Map imagery is unavailable until a provider is configured.</Text>
    </> : null}
    {updatedAt ? <Text style={styles.note}>Checked at {new Date(updatedAt).toLocaleTimeString()}.</Text> : null}
    <Button label="Refresh rider locations" variant="text" onPress={() => { setLocations([]); setUpdatedAt(null); setStatus("loading"); setRefresh((current) => current + 1); }} />
    <Button label="Hide rider locations" variant="text" onPress={() => { setVisible(false); setLocations([]); setUpdatedAt(null); setStatus("idle"); }} />
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.md, paddingVertical: spacing.md },
  heading: { ...typography.heading3, color: colors.text },
  body: { ...typography.body, color: colors.text },
  note: { ...typography.caption, color: colors.textMuted },
});
