import { randomUUID } from "expo-crypto";
import * as Location from "expo-location";
import { useEffect, useRef, useState } from "react";
import { AppState, Platform, View } from "react-native";
import type { LocationObject, LocationSubscription } from "expo-location";

import { initialLocationState, nextLocationState, shouldProbeMoving, type LocationMode } from "../lib/adaptive-location-policy";
import { openLocationQueue } from "../lib/location-queue";
import type { LocationQueue } from "../lib/location-queue-types";
import { createRidesApi, RidesApiError, type RideLocationSample } from "../lib/rides-api";
import { Button } from "./Button";
import { StateNotice } from "./StateNotice";

type Client = ReturnType<typeof createRidesApi>;
type Phase = "idle" | "requesting" | "waiting" | "captured" | "uploaded" | "queued" | "stopping" | "stopped" | "denied" | "error";
const maxOfflinePauseMs = 5 * 60 * 1000;
function watchOptions(mode: LocationMode) {
  return mode === "moving"
    ? { accuracy: Location.Accuracy.High, timeInterval: 10000, distanceInterval: 10 }
    : { accuracy: Location.Accuracy.Balanced, timeInterval: 60000, distanceInterval: 0 };
}

export function ForegroundRideSharing({ api, identityKey, communityId, rideId }: { api: Client; identityKey: string; communityId: string; rideId: string }) {
  const currentApi = useRef(api);
  const [phase, setPhase] = useState<Phase>("idle");
  const [needsCleanup, setNeedsCleanup] = useState(false);
  const [queuedCount, setQueuedCount] = useState(0);
  const [lastReceipt, setLastReceipt] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const subscription = useRef<LocationSubscription | null>(null);
  const queue = useRef<LocationQueue | null>(null);
  const pendingAdd = useRef<Promise<number> | null>(null);
  const uploadAbort = useRef<AbortController | null>(null);
  const grant = useRef<Promise<unknown> | null>(null);
  const grantAttempted = useRef(false);
  const flushing = useRef(false);
  const queuedSince = useRef<number | null>(null);
  const adaptive = useRef(initialLocationState());
  const switching = useRef(false);
  const epoch = useRef(0);
  const mounted = useRef(true);
  useEffect(() => { currentApi.current = api; }, [api]);

  async function stop(update: boolean) {
    ++epoch.current;
    subscription.current?.remove(); subscription.current = null;
    uploadAbort.current?.abort(); uploadAbort.current = null;
    queuedSince.current = null;
    if (update && mounted.current) { setPhase("stopping"); setMessage(null); }
    await pendingAdd.current?.catch(() => undefined);
    let localCleared = true;
    try { await queue.current?.clear(); if (mounted.current) setQueuedCount(0); }
    catch { localCleared = false; }
    if (!grantAttempted.current) {
      if (mounted.current) setNeedsCleanup(!localCleared);
      if (update && mounted.current) { setPhase(localCleared ? "stopped" : "error");
        setMessage(localCleared ? "Location collection stopped. No ride consent was granted." : "Collection stopped, but local queued points could not be deleted. Retry cleanup."); }
      return localCleared;
    }
    await grant.current?.catch(() => undefined);
    let remoteRevoked = false;
    try { await currentApi.current.setLocationConsent(communityId, rideId, false); remoteRevoked = true; grantAttempted.current = false; }
    catch { /* The UI keeps revocation uncertain and offers a retry. */ }
    const clean = localCleared && remoteRevoked;
    if (mounted.current) setNeedsCleanup(!clean);
    if (update && mounted.current) { setPhase(clean ? "stopped" : "error");
      setMessage(clean ? "Location sharing stopped. The server confirmed consent was revoked and local points were cleared."
        : "Collection stopped, but local deletion or server revocation could not be confirmed. Retry cleanup when online or leave the ride."); }
    return clean;
  }

  useEffect(() => {
    mounted.current = true;
    const listener = AppState.addEventListener("change", (state) => { if (state !== "active") void stop(true); });
    const retry = setInterval(() => {
      if (AppState.currentState !== "active") return;
      const now = Date.now();
      if (!switching.current && subscription.current && shouldProbeMoving(adaptive.current, now)) {
        adaptive.current = { ...initialLocationState(), lastChangeAt: now };
        void switchMode("moving", epoch.current);
      }
      if (queuedSince.current === null || !queue.current) return;
      if (now - queuedSince.current > maxOfflinePauseMs) {
        void stop(true).then((clean) => { if (clean && mounted.current) { setPhase("error"); setMessage("Offline retry time expired. Collection stopped and pending points were discarded."); } });
      } else void flush(epoch.current);
    }, 15000);
    return () => { mounted.current = false; listener?.remove(); clearInterval(retry); void stop(false); };
    // A new component mounts for each ride; currentApi follows refreshed client functions.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [identityKey, communityId, rideId]);

  async function flush(run: number) {
    if (run !== epoch.current || flushing.current || !queue.current) return;
    flushing.current = true;
    try {
      while (run === epoch.current) {
        const sample = await queue.current.first();
        if (!sample) {
          if (!subscription.current && queuedSince.current !== null) await stop(true);
          return;
        }
        const abort = new AbortController(); uploadAbort.current = abort;
        try {
          const receipt = await currentApi.current.uploadLocationSample(communityId, rideId, sample, abort.signal);
          const count = await queue.current.remove(sample.sampleId);
          if (run === epoch.current && mounted.current) {
            setQueuedCount(count); setLastReceipt(receipt.receivedAt);
            setPhase(subscription.current ? "uploaded" : "queued"); setMessage(null);
          }
        } catch (error) {
          if (run !== epoch.current || abort.signal.aborted) return;
          if (error instanceof RidesApiError && (error.kind === "network" || error.kind === "unavailable")) {
            subscription.current?.remove(); subscription.current = null;
            ++epoch.current;
            queuedSince.current ??= Date.now();
            if (mounted.current) { setPhase("queued"); setMessage("Upload is unconfirmed. GPS collection is paused; encrypted pending points will retry while this screen stays open."); }
            return;
          }
          const clean = await stop(true);
          if (mounted.current) { setPhase("error"); setMessage(clean
            ? "Ride access or upload validation changed. Collection stopped and pending points were discarded. Refresh the ride before sharing again."
            : "Collection stopped, but cleanup could not be confirmed. Retry cleanup or leave the ride."); }
          return;
        } finally { if (uploadAbort.current === abort) uploadAbort.current = null; }
      }
    } catch {
      const clean = await stop(true);
      if (mounted.current) { setPhase("error"); setMessage(clean
        ? "Encrypted location storage failed. Collection stopped and local points were cleared."
        : "Encrypted location storage failed and cleanup could not be confirmed. Retry cleanup."); }
    } finally { flushing.current = false; }
  }

  async function onPosition(position: LocationObject, run: number) {
    if (run !== epoch.current || pendingAdd.current || !queue.current || AppState.currentState !== "active") return;
    const { latitude, longitude, accuracy } = position.coords;
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude) || accuracy === null || !Number.isFinite(accuracy) ||
        accuracy < 0 || accuracy > 10000 || !Number.isFinite(position.timestamp) ||
        position.timestamp > Date.now() + 60000 || position.timestamp < Date.now() - 30000) return;
    let sample: RideLocationSample;
    try { sample = { sampleId: randomUUID(), capturedAt: new Date(position.timestamp).toISOString(),
      latitude: Number(latitude.toFixed(6)), longitude: Number(longitude.toFixed(6)), accuracyM: Number(accuracy.toFixed(2)) }; }
    catch { await stop(true); return; }
    const pending = queue.current.add(sample); pendingAdd.current = pending;
    if (mounted.current) { setPhase("captured"); setMessage(null); }
    try {
      const count = await pending;
      if (run === epoch.current && mounted.current) {
        setQueuedCount(count);
        if (!switching.current) {
          const next = nextLocationState(adaptive.current, position.coords.speed, accuracy, Date.now());
          const changed = next.mode !== adaptive.current.mode;
          adaptive.current = next;
          if (changed) void switchMode(next.mode, run);
        }
        void flush(run);
      }
    } catch {
      if (run === epoch.current) { const clean = await stop(true); if (mounted.current) { setPhase("error");
        setMessage(clean ? "Encrypted location storage failed. Collection stopped." : "Encrypted location storage and cleanup failed. Retry cleanup."); } }
    } finally { if (pendingAdd.current === pending) pendingAdd.current = null; }
  }

  async function switchMode(mode: LocationMode, run: number) {
    if (switching.current || run !== epoch.current || !subscription.current) return;
    switching.current = true;
    subscription.current.remove(); subscription.current = null;
    try {
      const watching = await Location.watchPositionAsync(watchOptions(mode),
        (position) => { void onPosition(position, run); }, () => { if (run === epoch.current) void stop(true); });
      if (run !== epoch.current || AppState.currentState !== "active") {
        watching.remove(); if (run === epoch.current) await stop(false);
      } else subscription.current = watching;
    } catch {
      if (run === epoch.current) { const clean = await stop(true); if (mounted.current) { setPhase("error");
        setMessage(clean ? "GPS update settings failed. Collection stopped." : "GPS settings failed and cleanup could not be confirmed. Retry cleanup."); } }
    } finally { switching.current = false; }
  }

  async function start() {
    if (Platform.OS !== "android" || AppState.currentState !== "active" ||
        !["idle", "stopped", "denied", "error"].includes(phase) || needsCleanup) return;
    const run = ++epoch.current;
    setPhase("requesting"); setMessage(null); setLastReceipt(null);
    try {
      queue.current = await openLocationQueue(identityKey, communityId, rideId);
      if (run !== epoch.current) return;
      const permission = await Location.requestForegroundPermissionsAsync();
      if (run !== epoch.current) return;
      if (permission.status !== "granted") {
        await queue.current.clear(); setQueuedCount(0);
        setPhase("denied"); setMessage("Location permission was denied. No location collection started."); return;
      }
      if (AppState.currentState !== "active") return;
      const prior = await currentApi.current.locationConsent(communityId, rideId);
      if (!prior.consented) await queue.current.clear();
      setQueuedCount(await queue.current.count());
      grantAttempted.current = true;
      setNeedsCleanup(true);
      grant.current = currentApi.current.setLocationConsent(communityId, rideId, true);
      await grant.current;
      grant.current = null;
      if (run !== epoch.current) return;
      if (AppState.currentState !== "active") { await stop(false); return; }
      adaptive.current = initialLocationState();
      const watching = await Location.watchPositionAsync(watchOptions(adaptive.current.mode),
        (position) => { void onPosition(position, run); }, () => { if (run === epoch.current) void stop(true); });
      if (run !== epoch.current || AppState.currentState !== "active") {
        watching.remove(); if (run === epoch.current) await stop(false);
      } else {
        subscription.current = watching;
        if (mounted.current) setPhase((current) => current === "requesting" ? "waiting" : current);
        void flush(run);
      }
    } catch {
      if (run === epoch.current) { const clean = await stop(true); if (mounted.current) { setPhase("error");
        setMessage(clean ? "Location sharing could not start. No location is being collected; check permission and connection, then retry."
          : "Location collection did not start, but cleanup could not be confirmed. Retry cleanup when online or leave the ride."); } }
    }
  }

  const active = ["requesting", "waiting", "captured", "uploaded"].includes(phase);
  const description = message ?? (phase === "requesting" ? "Checking encrypted storage, Android permission and ride consent. No GPS collection has started yet."
    : phase === "waiting" ? "Foreground collection is on. Waiting for a usable GPS point; none has reached the server yet."
      : phase === "captured" ? "A point was saved to the encrypted local queue. Waiting for server acknowledgement."
        : phase === "queued" ? `${queuedCount} encrypted point${queuedCount === 1 ? "" : "s"} pending. Collection is paused while upload retries.`
          : phase === "uploaded" && lastReceipt ? `The server acknowledged the last point at ${new Date(lastReceipt).toLocaleTimeString()}. This does not confirm another rider has seen it.`
            : phase === "stopping" ? "Stopping collection, clearing local points and revoking ride consent."
              : "Location is off. Sharing works only while this ride screen stays open in an Android development build.");
  return <View>
    <StateNotice title="Foreground location sharing" message={description} kind={phase === "error" || phase === "denied" ? "error" : "info"} />
    {phase === "queued" ? <>
      <Button label="Retry queued location upload" onPress={() => { void flush(epoch.current); }} />
      <Button label="Stop and discard pending locations" variant="text" onPress={() => { void stop(true); }} />
    </> : <Button label={active || phase === "stopping" ? "Stop location sharing" : needsCleanup ? "Retry stopping and cleanup" : "Start foreground location sharing"}
      disabled={phase === "stopping" || phase === "requesting"} onPress={() => { if (active || needsCleanup) void stop(true); else void start(); }} />}
  </View>;
}
