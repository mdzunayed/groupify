import { randomUUID } from "expo-crypto";
import * as Location from "expo-location";
import { useEffect, useRef, useState } from "react";
import { AppState, Platform, View } from "react-native";
import type { LocationObject, LocationSubscription } from "expo-location";

import { createRidesApi, type RideLocationSample } from "../lib/rides-api";
import { Button } from "./Button";
import { StateNotice } from "./StateNotice";

type Client = ReturnType<typeof createRidesApi>;
type Phase = "idle" | "requesting" | "waiting" | "captured" | "uploaded" | "stopping" | "stopped" | "denied" | "error";

export function ForegroundRideSharing({ api, communityId, rideId }: { api: Client; communityId: string; rideId: string }) {
  const currentApi = useRef(api);
  const [phase, setPhase] = useState<Phase>("idle");
  const [needsRevocation, setNeedsRevocation] = useState(false);
  const [lastReceipt, setLastReceipt] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const subscription = useRef<LocationSubscription | null>(null);
  const uploadAbort = useRef<AbortController | null>(null);
  const grant = useRef<Promise<unknown> | null>(null);
  const grantAttempted = useRef(false);
  const uploading = useRef(false);
  const epoch = useRef(0);
  const mounted = useRef(true);
  useEffect(() => { currentApi.current = api; }, [api]);

  async function stop(update: boolean) {
    ++epoch.current;
    subscription.current?.remove(); subscription.current = null;
    uploadAbort.current?.abort(); uploadAbort.current = null;
    uploading.current = false;
    if (update && mounted.current) { setPhase("stopping"); setMessage(null); }
    if (!grantAttempted.current) {
      if (mounted.current) setNeedsRevocation(false);
      if (update && mounted.current) { setPhase("stopped"); setMessage("Location collection stopped. No ride consent was granted."); }
      return true;
    }
    await grant.current?.catch(() => undefined);
    try {
      await currentApi.current.setLocationConsent(communityId, rideId, false);
      grantAttempted.current = false;
      if (mounted.current) setNeedsRevocation(false);
      if (update && mounted.current) { setPhase("stopped"); setMessage("Location sharing stopped. The server confirmed consent was revoked."); }
      return true;
    } catch {
      if (mounted.current) setNeedsRevocation(true);
      if (update && mounted.current) { setPhase("error"); setMessage("Location collection stopped, but server revocation could not be confirmed. Leave the ride or retry stopping when online."); }
      return false;
    }
  }

  useEffect(() => {
    mounted.current = true;
    const listener = AppState.addEventListener("change", (state) => { if (state !== "active") void stop(true); });
    return () => { mounted.current = false; listener?.remove(); void stop(false); };
    // A new component mounts for each ride; currentApi tracks refreshed client functions.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [communityId, rideId]);

  async function onPosition(position: LocationObject, run: number) {
    if (run !== epoch.current || uploading.current || AppState.currentState !== "active") return;
    const { latitude, longitude, accuracy } = position.coords;
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || accuracy === null || !Number.isFinite(accuracy) ||
        accuracy < 0 || accuracy > 10000 || !Number.isFinite(position.timestamp) ||
        position.timestamp > Date.now() + 60000 || position.timestamp < Date.now() - 30000) return;
    const sample: RideLocationSample = { sampleId: randomUUID(), capturedAt: new Date(position.timestamp).toISOString(),
      latitude: Number(latitude.toFixed(6)), longitude: Number(longitude.toFixed(6)), accuracyM: Number(accuracy.toFixed(2)) };
    uploading.current = true;
    const abort = new AbortController(); uploadAbort.current = abort;
    if (mounted.current) { setPhase("captured"); setMessage(null); }
    try {
      const receipt = await currentApi.current.uploadLocationSample(communityId, rideId, sample, abort.signal);
      if (run === epoch.current && mounted.current) { setLastReceipt(receipt.receivedAt); setPhase("uploaded"); }
    } catch {
      if (run === epoch.current && !abort.signal.aborted) {
        const revoked = await stop(true);
        if (mounted.current) { setPhase("error"); setMessage(revoked
          ? "Location upload was not confirmed. Collection stopped; restart sharing after checking this ride and your connection."
          : "Location upload and consent revocation could not be confirmed. Collection stopped; retry consent revocation when online or leave the ride."); }
      }
    } finally {
      if (uploadAbort.current === abort) uploadAbort.current = null;
      if (uploadAbort.current === null || uploadAbort.current === abort) uploading.current = false;
    }
  }

  async function start() {
    if (Platform.OS !== "android" || AppState.currentState !== "active" ||
        !["idle", "stopped", "denied", "error"].includes(phase)) return;
    const run = ++epoch.current;
    setPhase("requesting"); setMessage(null); setLastReceipt(null);
    try {
      const permission = await Location.requestForegroundPermissionsAsync();
      if (run !== epoch.current) return;
      if (permission.status !== "granted") {
        setPhase("denied"); setMessage("Location permission was denied. No location collection started."); return;
      }
      if (AppState.currentState !== "active") return;
      grantAttempted.current = true;
      setNeedsRevocation(true);
      grant.current = currentApi.current.setLocationConsent(communityId, rideId, true);
      await grant.current;
      grant.current = null;
      if (run !== epoch.current) return;
      if (AppState.currentState !== "active") { await stop(false); return; }
      const watching = await Location.watchPositionAsync({ accuracy: Location.Accuracy.High, timeInterval: 10000, distanceInterval: 10 },
        (position) => { void onPosition(position, run); }, () => { if (run === epoch.current) void stop(true); });
      if (run !== epoch.current || AppState.currentState !== "active") {
        watching.remove();
        if (run === epoch.current) await stop(false);
      } else {
        subscription.current = watching;
        if (mounted.current) setPhase((current) => current === "requesting" ? "waiting" : current);
      }
    } catch {
      if (run === epoch.current) {
        const revoked = await stop(true);
        if (mounted.current) { setPhase("error"); setMessage(revoked
          ? "Location sharing could not start. No location is being collected; check permission and connection, then retry."
          : "Location collection did not start, but consent revocation could not be confirmed. Retry revocation when online or leave the ride."); }
      }
    }
  }

  const active = ["requesting", "waiting", "captured", "uploaded"].includes(phase);
  const description = message ?? (phase === "requesting" ? "Checking Android permission and ride consent. No GPS collection has started yet."
    : phase === "waiting" ? "Foreground location collection is on. Waiting for a usable point; none has reached the server yet."
      : phase === "captured" ? "A point was captured locally. Waiting for server acknowledgement."
        : phase === "uploaded" && lastReceipt ? `The server acknowledged the last point at ${new Date(lastReceipt).toLocaleTimeString()}. This does not confirm another rider has seen it.`
          : phase === "stopping" ? "Stopping collection and revoking ride consent."
            : "Location is off. Sharing works only while this ride screen stays open in an Android development build.");
  return <View>
    <StateNotice title="Foreground location sharing" message={description} kind={phase === "error" || phase === "denied" ? "error" : "info"} />
    <Button label={active || phase === "stopping" ? "Stop location sharing" : needsRevocation ? "Retry consent revocation" : "Start foreground location sharing"}
      disabled={phase === "stopping" || phase === "requesting"} onPress={() => { if (active || grantAttempted.current) void stop(true); else void start(); }} />
  </View>;
}
