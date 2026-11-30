import Constants from "expo-constants";
import { randomUUID } from "expo-crypto";
import { useCallback, useEffect, useRef, useState } from "react";
import { AppState, Platform, StyleSheet, Text, View } from "react-native";

import { openSosQueue } from "../lib/sos-queue";
import type { PendingSos, SosQueue } from "../lib/sos-queue-types";
import { createRidesApi, RidesApiError, type EmergencyActivationReceipt } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";
import { Button } from "./Button";
import { StateNotice } from "./StateNotice";

type Client = ReturnType<typeof createRidesApi>;
type Result = "idle" | "queued" | "accepted" | "blocked";

export function ActiveRideSosControl({ api, identityKey, communityId, rideId }: {
  api: Client; identityKey: string; communityId: string; rideId: string }) {
  const supported = Platform.OS === "android" && Constants.appOwnership !== "expo";
  const currentApi = useRef(api);
  const queue = useRef<SosQueue | null>(null);
  const pendingRef = useRef<PendingSos | null>(null);
  const mounted = useRef(true);
  const sending = useRef(false);
  const preparing = useRef(false);
  const replayAllowed = useRef(true);
  const abort = useRef<AbortController | null>(null);
  const [ready, setReady] = useState(false);
  const [storageError, setStorageError] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [preparingView, setPreparingView] = useState(false);
  const [pending, setPending] = useState<PendingSos | null>(null);
  const [result, setResult] = useState<Result>("idle");
  const [receipt, setReceipt] = useState<EmergencyActivationReceipt | null>(null);
  const [cleanupError, setCleanupError] = useState(false);
  useEffect(() => { currentApi.current = api; }, [api]);
  useEffect(() => { mounted.current = true; return () => { mounted.current = false; abort.current?.abort(); }; }, []);

  const transmit = useCallback(async () => {
    const request = pendingRef.current;
    if (!request || !queue.current || sending.current || !replayAllowed.current || AppState.currentState !== "active") return;
    sending.current = true;
    const controller = new AbortController(); abort.current = controller;
    try {
      const accepted = await currentApi.current.activateEmergency(communityId, rideId, request.requestKey, controller.signal);
      if (controller.signal.aborted || !mounted.current) return;
      replayAllowed.current = false;
      setReceipt(accepted); setResult("accepted");
      try {
        await queue.current.remove(request.requestKey);
        if (controller.signal.aborted || !mounted.current) return;
        pendingRef.current = null; setPending(null); setCleanupError(false);
      } catch { if (mounted.current) setCleanupError(true); }
    } catch (error) {
      if (controller.signal.aborted || !mounted.current) return;
      if (error instanceof RidesApiError && ["authentication", "forbidden", "not-found", "conflict", "invalid"].includes(error.kind)) {
        replayAllowed.current = false; setResult("blocked");
      } else if (!(error instanceof RidesApiError && error.kind === "cancelled")) setResult("queued");
    } finally { sending.current = false; if (abort.current === controller) abort.current = null; }
  }, [communityId, rideId]);

  useEffect(() => {
    if (!supported) return;
    let enabled = true;
    void openSosQueue(identityKey, communityId, rideId).then(async (opened) => {
      const restored = await opened.pending();
      if (!enabled) return;
      queue.current = opened; pendingRef.current = restored;
      setPending(restored); setResult(restored ? "queued" : "idle");
      setReady(true); setStorageError(false);
    }).catch(() => { if (enabled) { queue.current = null; setStorageError(true); setReady(false); } });
    return () => { enabled = false; };
  }, [supported, identityKey, communityId, rideId]);

  useEffect(() => {
    if (!ready || !pending) return;
    const listener = AppState.addEventListener("change", (state) => {
      if (state === "active") void transmit();
      else abort.current?.abort();
    });
    const timer = setInterval(() => { void transmit(); }, 10000);
    void transmit();
    return () => { clearInterval(timer); listener?.remove(); };
  }, [ready, pending, transmit]);

  async function activate() {
    if (!confirm || !ready || !queue.current || pendingRef.current || preparing.current || sending.current || AppState.currentState !== "active") return;
    preparing.current = true; setPreparingView(true);
    let request: PendingSos;
    try {
      request = { requestKey: randomUUID(), createdAt: new Date().toISOString() };
      await queue.current.add(request);
      if (!mounted.current) return;
      pendingRef.current = request; replayAllowed.current = true;
      setPending(request); setResult("queued"); setConfirm(false);
    } catch { if (mounted.current) setStorageError(true); }
    finally { preparing.current = false; if (mounted.current) setPreparingView(false); }
  }

  if (!supported) return <StateNotice title="SOS needs an Android development build"
    message="This build cannot keep an encrypted pending SOS. Contact local emergency services directly if you need immediate help." />;
  if (storageError) return <StateNotice kind="error" title="SOS storage unavailable"
    message="This app cannot safely queue an SOS in this build. Contact local emergency services directly if you need help." />;
  if (!ready) return <StateNotice kind="loading" title="Preparing SOS"
    message="Checking encrypted emergency storage." />;
  return <View style={styles.group}>
    <Text accessibilityRole="header" style={styles.heading}>SOS</Text>
    {result === "idle" && !confirm ? <Button label="Activate SOS" onPress={() => setConfirm(true)} /> : null}
    {result === "idle" && confirm ? <>
      <StateNotice kind="error" title="Activate SOS for this ride?"
        message="The app will save a pending alert before sending it. Other riders may not receive it immediately. Location will be marked unavailable if no eligible point exists. Contact local emergency services directly for urgent help." />
      <Button label="Confirm activate SOS" loading={preparingView} disabled={preparingView} onPress={() => void activate()} />
      <Button label="Keep SOS off" variant="text" disabled={preparingView} onPress={() => setConfirm(false)} />
    </> : null}
    {result === "queued" ? <StateNotice kind="error" title="SOS pending — delivery unconfirmed"
      message={`Queued ${pending ? new Date(pending.createdAt).toLocaleString() : "now"}. The app retries automatically while this ride screen is open and connected, including after reopening. Contact local emergency services directly for urgent help.`} /> : null}
    {result === "blocked" ? <>
      <StateNotice kind="error" title="SOS could not be accepted"
        message="The ride or account is no longer eligible, or the server rejected the request. Automatic retry is paused; the pending request remains encrypted. Contact local emergency services directly." />
      <Button label="Retry pending SOS" variant="text" onPress={() => { replayAllowed.current = true; setResult("queued"); void transmit(); }} />
    </> : null}
    {result === "accepted" ? <StateNotice kind="error" title="SOS recorded — delivery unconfirmed"
      message={`The server recorded SOS ${receipt?.emergency.state === "resolved" ? "and it has since been resolved" : "for this ride"}. This does not confirm that other riders received an alert. Contact local emergency services directly for urgent help.`} /> : null}
    {cleanupError ? <Text style={styles.note}>Local cleanup could not be confirmed. The saved request key will safely reconcile on reopening.</Text> : null}
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.md, paddingVertical: spacing.md },
  heading: { ...typography.heading3, color: colors.text },
  note: { ...typography.caption, color: colors.textMuted },
});
