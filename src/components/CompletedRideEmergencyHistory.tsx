import { useEffect, useRef, useState } from "react";
import { AppState, StyleSheet, Text, View } from "react-native";

import { createRidesApi, RidesApiError, type RideEmergencyRecord } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";
import { Button } from "./Button";
import { StateNotice } from "./StateNotice";

type Client = ReturnType<typeof createRidesApi>;

export function CompletedRideEmergencyHistory({ api, communityId, rideId }: { api: Client; communityId: string; rideId: string }) {
  const currentApi = useRef(api);
  const abort = useRef<AbortController | null>(null);
  const loading = useRef(false);
  const [opened, setOpened] = useState(false);
  const [status, setStatus] = useState<"idle" | "loading" | "ready" | "error" | "unavailable">("idle");
  const [emergencies, setEmergencies] = useState<readonly RideEmergencyRecord[]>([]);
  const [cursor, setCursor] = useState<string | null>(null);
  useEffect(() => { currentApi.current = api; }, [api]);
  useEffect(() => {
    const listener = AppState.addEventListener("change", (state) => {
      if (state !== "active") {
        abort.current?.abort(); setOpened(false); setStatus("idle"); setEmergencies([]); setCursor(null);
      }
    });
    return () => { abort.current?.abort(); listener?.remove(); };
  }, []);

  async function load(more: boolean) {
    if (loading.current || AppState.currentState !== "active" || (more && !cursor)) return;
    loading.current = true; setOpened(true); setStatus("loading");
    const controller = new AbortController(); abort.current = controller;
    try {
      const page = await currentApi.current.emergencyHistory(communityId, rideId, more ? cursor! : undefined, controller.signal);
      if (controller.signal.aborted) return;
      setEmergencies((previous) => more ? [...previous, ...page.emergencies] : page.emergencies);
      setCursor(page.nextCursor); setStatus("ready");
    } catch (error) {
      if (controller.signal.aborted) return;
      setEmergencies([]); setCursor(null);
      setStatus(error instanceof RidesApiError && (error.kind === "not-found" || error.kind === "forbidden") ? "unavailable" : "error");
    } finally { loading.current = false; if (abort.current === controller) abort.current = null; }
  }

  if (!opened) return <Button label="View SOS history" variant="text" onPress={() => void load(false)} />;
  return <View style={styles.group}>
    <Text accessibilityRole="header" style={styles.heading}>SOS history</Text>
    {status === "loading" ? <StateNotice kind="loading" title="Loading SOS history" message="Checking the recorded emergencies for this ride." /> : null}
    {status === "unavailable" ? <StateNotice kind="error" title="SOS history unavailable"
      message="Only a current community member who joined this completed ride can view its emergency history." /> : null}
    {status === "error" ? <StateNotice kind="error" title="SOS history could not be confirmed"
      message="Try again when connected. Previously shown emergency details have been cleared." /> : null}
    {status === "ready" && emergencies.length === 0 ? <Text style={styles.note}>No SOS was recorded for this ride.</Text> : null}
    {status === "ready" ? emergencies.map((emergency) => <View key={emergency.id} style={styles.item}>
      <Text style={styles.label}>SOS activated · {new Date(emergency.triggeredAt).toLocaleString()}</Text>
      <Text style={styles.note}>Rider account · {emergency.triggeredBy}</Text>
      <Text style={styles.note}>{emergency.state === "resolved"
        ? `Resolved ${new Date(emergency.resolvedAt!).toLocaleString()} by account ${emergency.resolvedBy}.`
        : "Still recorded as active."} Location and delivery details are not included in history.</Text>
    </View>) : null}
    {status === "ready" && cursor ? <Button label="More SOS history" variant="text" onPress={() => void load(true)} /> : null}
    <Button label="Refresh SOS history" variant="text" disabled={status === "loading"} onPress={() => void load(false)} />
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.md, paddingVertical: spacing.md },
  heading: { ...typography.heading3, color: colors.text },
  item: { gap: spacing.xs },
  label: { ...typography.body, color: colors.text },
  note: { ...typography.caption, color: colors.textMuted },
});
