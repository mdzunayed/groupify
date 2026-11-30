import { useEffect, useRef, useState } from "react";
import { AppState, StyleSheet, Text, View } from "react-native";

import { createRidesApi, type ActiveRideEmergency } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";
import { StateNotice } from "./StateNotice";

type Client = ReturnType<typeof createRidesApi>;

export function ActiveRideEmergencyStatus({ api, communityId, rideId }: { api: Client; communityId: string; rideId: string }) {
  const currentApi = useRef(api);
  const [emergencies, setEmergencies] = useState<readonly ActiveRideEmergency[]>([]);
  const [status, setStatus] = useState<"checking" | "ready" | "error">("checking");
  useEffect(() => { currentApi.current = api; }, [api]);

  useEffect(() => {
    let enabled = true;
    let foreground = AppState.currentState === "active";
    let loading = false;
    let controller: AbortController | null = null;
    async function load() {
      if (!enabled || !foreground || loading) return;
      loading = true;
      controller = new AbortController();
      const signal = controller.signal;
      try {
        const found: ActiveRideEmergency[] = [];
        let after: string | undefined;
        for (let pageIndex = 0; pageIndex < 20; pageIndex++) {
          const page = await currentApi.current.activeEmergencies(communityId, rideId, after, signal);
          found.push(...page.emergencies);
          if (!page.nextCursor) {
            if (enabled && !signal.aborted) { setEmergencies(found); setStatus("ready"); }
            return;
          }
          after = page.nextCursor;
        }
        throw new Error("Emergency page limit reached");
      } catch {
        if (enabled && !signal.aborted) { setEmergencies([]); setStatus("error"); }
      } finally { loading = false; controller = null; }
    }
    const listener = AppState.addEventListener("change", (state) => {
      foreground = state === "active";
      if (!foreground) { controller?.abort(); setEmergencies([]); setStatus("checking"); }
      else void load();
    });
    const timer = setInterval(() => { void load(); }, 10000);
    void load();
    return () => { enabled = false; controller?.abort(); clearInterval(timer); listener?.remove(); };
  }, [communityId, rideId]);

  if (status === "checking") return <StateNotice kind="loading" title="Checking emergency status"
    message="Checking for active SOS in this ride." />;
  if (status === "error") return <StateNotice kind="error" title="Emergency status unavailable"
    message="Current ride emergency status could not be confirmed. Try again when connected." />;
  if (emergencies.length === 0) return null;
  return <View style={styles.group}>
    <Text accessibilityRole="header" style={styles.heading}>Active SOS</Text>
    {emergencies.map((emergency) => <StateNotice key={emergency.id} kind="error" title="A rider activated SOS"
      message={`Activated ${new Date(emergency.triggeredAt).toLocaleString()}. ${emergency.location
        ? `Last-known point: ${emergency.location.latitude}, ${emergency.location.longitude} · ±${emergency.location.accuracyM} m · captured ${new Date(emergency.location.capturedAt).toLocaleString()}. This is not a live position.`
        : "Location unavailable."} Check on the rider directly and contact local emergency services if needed.`} />)}
    <Text style={styles.note}>This status refreshes while the app is open. Seeing it does not confirm that anyone received an alert.</Text>
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.md, paddingVertical: spacing.md },
  heading: { ...typography.heading3, color: colors.text },
  note: { ...typography.caption, color: colors.textMuted },
});
