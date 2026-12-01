import { useEffect, useRef, useState } from "react";
import { AppState, StyleSheet, Text, View } from "react-native";

import { createRidesApi, type ActiveRideEmergency, type CommunityRole, type EmergencyForegroundReceiptSummary } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";
import { Button } from "./Button";
import { StateNotice } from "./StateNotice";

type Client = ReturnType<typeof createRidesApi>;

export function ActiveRideEmergencyStatus({ api, communityId, rideId, role }: { api: Client; communityId: string; rideId: string; role: CommunityRole }) {
  const currentApi = useRef(api);
  const resolutionAbort = useRef<AbortController | null>(null);
  const receiptAbort = useRef<AbortController | null>(null);
  const summaryAbort = useRef<AbortController | null>(null);
  const receiptBusy = useRef(false);
  const acknowledged = useRef(new Set<string>());
  const [emergencies, setEmergencies] = useState<readonly ActiveRideEmergency[]>([]);
  const [status, setStatus] = useState<"checking" | "ready" | "error">("checking");
  const [confirmId, setConfirmId] = useState<string | null>(null);
  const [resolving, setResolving] = useState<string | null>(null);
  const [resolutionError, setResolutionError] = useState(false);
  const [receiptError, setReceiptError] = useState(false);
  const [summaries, setSummaries] = useState<Record<string, EmergencyForegroundReceiptSummary & { checkedAt: string }>>({});
  const [summaryBusy, setSummaryBusy] = useState<string | null>(null);
  const [summaryError, setSummaryError] = useState<string | null>(null);
  const [receiptTick, setReceiptTick] = useState(0);
  const [refresh, setRefresh] = useState(0);
  useEffect(() => { currentApi.current = api; }, [api]);
  useEffect(() => () => { resolutionAbort.current?.abort(); receiptAbort.current?.abort(); summaryAbort.current?.abort(); }, []);

  async function checkSummary(emergencyId: string) {
    if (summaryBusy || AppState.currentState !== "active") return;
    const controller = new AbortController(); summaryAbort.current = controller;
    setSummaryBusy(emergencyId); setSummaryError(null);
    try {
      const value = await currentApi.current.emergencyReceiptSummary(communityId, rideId, emergencyId, controller.signal);
      if (controller.signal.aborted) return;
      setSummaries((current) => ({ ...current, [emergencyId]: { ...value, checkedAt: new Date().toISOString() } }));
    } catch {
      if (!controller.signal.aborted) { setSummaries((current) => { const next = { ...current }; delete next[emergencyId]; return next; }); setSummaryError(emergencyId); }
    } finally { if (!controller.signal.aborted) { setSummaryBusy(null); summaryAbort.current = null; } }
  }

  async function resolve(emergencyId: string) {
    if (resolving || (role !== "Leader" && role !== "Co-leader")) return;
    const controller = new AbortController(); resolutionAbort.current = controller;
    setResolving(emergencyId); setResolutionError(false);
    try {
      await currentApi.current.resolveEmergency(communityId, rideId, emergencyId, controller.signal);
      if (controller.signal.aborted) return;
      setConfirmId(null); setRefresh((current) => current + 1);
    } catch {
      if (!controller.signal.aborted) setResolutionError(true);
    } finally {
      if (!controller.signal.aborted) { setResolving(null); resolutionAbort.current = null; }
    }
  }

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
        if (enabled && !signal.aborted) { setEmergencies([]); setSummaries({}); setStatus("error"); }
      } finally { loading = false; controller = null; }
    }
    const listener = AppState.addEventListener("change", (state) => {
      foreground = state === "active";
      if (!foreground) { controller?.abort(); receiptAbort.current?.abort(); summaryAbort.current?.abort();
        setEmergencies([]); setSummaries({}); setSummaryBusy(null); setSummaryError(null); setStatus("checking"); }
      else void load();
    });
    const timer = setInterval(() => { void load(); }, 10000);
    void load();
    return () => { enabled = false; controller?.abort(); clearInterval(timer); listener?.remove(); };
  }, [communityId, rideId, refresh]);

  useEffect(() => {
    if (status !== "ready" || AppState.currentState !== "active" || receiptBusy.current) return;
    const ids = emergencies.filter((emergency) => emergency.viewerRelation === "recipient" && !acknowledged.current.has(emergency.id))
      .slice(0, 50).map((emergency) => emergency.id);
    if (!ids.length) return;
    const controller = new AbortController(); receiptAbort.current = controller; receiptBusy.current = true;
    void currentApi.current.acknowledgeEmergencies(communityId, rideId, ids, controller.signal)
      .then(() => { if (!controller.signal.aborted) { ids.forEach((id) => acknowledged.current.add(id)); setReceiptError(false); setReceiptTick((value) => value + 1); } })
      .catch(() => { if (!controller.signal.aborted) setReceiptError(true); })
      .finally(() => { receiptBusy.current = false; receiptAbort.current = null; });
  }, [communityId, rideId, emergencies, status, receiptTick]);

  if (status === "checking") return <StateNotice kind="loading" title="Checking emergency status"
    message="Checking for active SOS in this ride." />;
  if (status === "error") return <View style={styles.group}>
    <StateNotice kind="error" title="Emergency status unavailable"
      message="Current ride emergency status could not be confirmed. Try again when connected." />
    <Button label="Retry emergency status" variant="text" onPress={() => { setStatus("checking"); setRefresh((current) => current + 1); }} />
  </View>;
  if (emergencies.length === 0) return null;
  return <View style={styles.group}>
    <Text accessibilityRole="header" style={styles.heading}>Active SOS</Text>
    {emergencies.map((emergency) => <View key={emergency.id} style={styles.group}>
      <StateNotice kind="error" title="A rider activated SOS"
        message={`Activated ${new Date(emergency.triggeredAt).toLocaleString()}. ${emergency.location
          ? `Last-known point: ${emergency.location.latitude}, ${emergency.location.longitude} · ±${emergency.location.accuracyM} m · captured ${new Date(emergency.location.capturedAt).toLocaleString()}. This is not a live position.`
          : "Location unavailable."} Check on the rider directly and contact local emergency services if needed.`} />
      {emergency.viewerRelation === "trigger" ? <>
        {summaries[emergency.id] ? <Text style={styles.note}>{summaries[emergency.id].foregroundAcknowledgedRecipients} of {summaries[emergency.id].intendedRecipients} intended rider apps acknowledged this SOS in the foreground as of {new Date(summaries[emergency.id].checkedAt).toLocaleString()}. This does not confirm human attention or push delivery.</Text> : null}
        {summaryError === emergency.id ? <StateNotice kind="error" title="SOS app acknowledgements unavailable"
          message="The latest app acknowledgement count could not be confirmed. Try again when connected." /> : null}
        <Button label={summaries[emergency.id] ? "Refresh SOS app acknowledgements" : "Check SOS app acknowledgements"}
          variant="text" disabled={!!summaryBusy} loading={summaryBusy === emergency.id}
          onPress={() => void checkSummary(emergency.id)} />
      </> : null}
      {role === "Leader" || role === "Co-leader" ? confirmId === emergency.id ? <>
        <StateNotice title="Resolve this SOS?" message="The active status will close for riders. Emergency history remains recorded." />
        {resolutionError ? <StateNotice kind="error" title="Resolution unconfirmed" message="Refresh emergency status before deciding whether to retry." /> : null}
        <Button label="Confirm SOS resolved" disabled={!!resolving} loading={resolving === emergency.id} onPress={() => void resolve(emergency.id)} />
        <Button label="Keep SOS active" variant="text" disabled={!!resolving} onPress={() => { setConfirmId(null); setResolutionError(false); }} />
      </> : <Button label="Resolve SOS" variant="text" disabled={!!resolving} onPress={() => { setConfirmId(emergency.id); setResolutionError(false); }} /> : null}
    </View>)}
    <Text style={styles.note}>This status refreshes while the app is open. This view does not confirm that other riders received an alert.</Text>
    {receiptError ? <StateNotice kind="error" title="SOS receipt unconfirmed"
      message="This app could not confirm it received the SOS. It will retry while the ride is open." /> : null}
    <Button label="Refresh emergency status" variant="text" onPress={() => { setResolutionError(false); setRefresh((current) => current + 1); }} />
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.md, paddingVertical: spacing.md },
  heading: { ...typography.heading3, color: colors.text },
  note: { ...typography.caption, color: colors.textMuted },
});
