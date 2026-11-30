import { randomUUID } from "expo-crypto";
import Constants from "expo-constants";
import { useCallback, useEffect, useRef, useState } from "react";
import { AppState, Platform, StyleSheet, Text, View } from "react-native";

import { openChatQueue } from "../lib/chat-queue";
import type { ChatQueue } from "../lib/chat-queue-types";
import { createRidesApi, RidesApiError, type CommunityRole, type RideChatMessage, type RideChatReceiptSummary } from "../lib/rides-api";
import { colors, spacing, typography } from "../theme/tokens";
import { Button } from "./Button";
import { StateNotice } from "./StateNotice";
import { TextField } from "./TextField";

type Client = ReturnType<typeof createRidesApi>;
type Phase = "idle" | "loading" | "ready" | "error";

export function ActiveRideChat({ api, identityKey, communityId, rideId, role }: {
  api: Client; identityKey: string; communityId: string; rideId: string; role: CommunityRole }) {
  const durable = Platform.OS === "android" && Constants.appOwnership !== "expo";
  const currentApi = useRef(api);
  const queue = useRef<ChatQueue | null>(null);
  const mounted = useRef(true);
  const messagesRef = useRef<readonly RideChatMessage[]>([]);
  const lastSequence = useRef<string | null>(null);
  const sending = useRef(false);
  const sendAbort = useRef<AbortController | null>(null);
  const receiptRequests = useRef(new Set<AbortController>());
  const delivered = useRef(new Set<string>());
  const deliveryBusy = useRef(false);
  const replayAllowed = useRef(true);
  const replayFailures = useRef(0);
  const replayAfter = useRef(0);
  const [opened, setOpened] = useState(false);
  const [phase, setPhase] = useState<Phase>("idle");
  const [messages, setMessages] = useState<readonly RideChatMessage[]>([]);
  const [draft, setDraft] = useState("");
  const [pending, setPending] = useState<{ key: string; text: string; kind: RideChatMessage["kind"] } | null>(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [reload, setReload] = useState(0);
  const [readIds, setReadIds] = useState<ReadonlySet<string>>(new Set());
  const [summaries, setSummaries] = useState<Record<string, RideChatReceiptSummary>>({});
  const [receiptBusy, setReceiptBusy] = useState<string | null>(null);
  const [receiptNotice, setReceiptNotice] = useState<string | null>(null);
  const [storageReady, setStorageReady] = useState(!durable);
  const [storageError, setStorageError] = useState(false);
  const [queuedCount, setQueuedCount] = useState(0);
  useEffect(() => { currentApi.current = api; }, [api]);
  useEffect(() => { mounted.current = true; const requests = receiptRequests.current;
    return () => { mounted.current = false; sendAbort.current?.abort(); requests.forEach((request) => request.abort()); }; }, []);

  function abortReceipts() { receiptRequests.current.forEach((request) => request.abort()); }

  const clearView = useCallback(() => {
    messagesRef.current = []; lastSequence.current = null; setMessages([]); setPhase("idle");
  }, []);

  useEffect(() => {
    if (!opened || !durable) return;
    let enabled = true;
    void openChatQueue(identityKey, communityId, rideId).then(async (openedQueue) => {
      const first = await openedQueue.first();
      const count = await openedQueue.count();
      if (!enabled) return;
      queue.current = openedQueue;
      replayAllowed.current = true; replayFailures.current = 0; replayAfter.current = 0;
      setPending(first ? { key: first.requestKey, text: first.text, kind: first.kind } : null);
      setQueuedCount(count);
      if (first) setNotice("An encrypted pending message was restored. Retry its exact content or discard it.");
      setStorageReady(true);
    }).catch(() => { if (enabled) { queue.current = null; setStorageError(true); setStorageReady(false); } });
    return () => { enabled = false; };
  }, [opened, durable, identityKey, communityId, rideId]);

  useEffect(() => {
    if (!opened) return;
    let enabled = true;
    let loading = false;
    let foreground = AppState.currentState === "active";
    let abort: AbortController | null = null;
    async function load() {
      if (!enabled || !foreground || loading) return;
      loading = true;
      abort = new AbortController();
      const signal = abort.signal;
      if (lastSequence.current === null) setPhase("loading");
      try {
        let combined: RideChatMessage[];
        if (lastSequence.current === null) {
          const page = await currentApi.current.recentMessages(communityId, rideId, signal);
          combined = [...page.messages];
        } else {
          const added: RideChatMessage[] = [];
          let after = lastSequence.current;
          let finished = false;
          for (let count = 0; count < 20; count++) {
            const page = await currentApi.current.messages(communityId, rideId, after, signal);
            added.push(...page.messages);
            if (!page.nextCursor) { finished = true; break; }
            after = page.nextCursor;
          }
          if (!finished) throw new Error("Chat page limit reached");
          combined = [...messagesRef.current, ...added].slice(-50);
        }
        if (enabled && !signal.aborted) {
          messagesRef.current = combined;
          lastSequence.current = combined.at(-1)?.sequence ?? null;
          setMessages(combined); setPhase("ready");
        }
      } catch {
        if (enabled && !signal.aborted) { clearView(); setPhase("error"); setNotice("Ride messages could not be confirmed. Refresh to check current access and latest messages."); }
      } finally { loading = false; abort = null; }
    }
    const listener = AppState.addEventListener("change", (state) => {
      foreground = state === "active";
      if (!foreground) { abort?.abort(); sendAbort.current?.abort(); abortReceipts(); clearView(); setOpened(false); }
    });
    const timer = setInterval(() => { void load(); }, 15000);
    void load();
    return () => { enabled = false; abort?.abort(); clearInterval(timer); listener?.remove(); };
  }, [opened, communityId, rideId, reload, clearView]);

  useEffect(() => {
    if (!opened || phase !== "ready" || AppState.currentState !== "active" || deliveryBusy.current) return;
    const ids = messages.filter((item) => item.viewerRelation === "recipient" && !delivered.current.has(item.id))
      .map((item) => item.id);
    if (!ids.length) return;
    const control = new AbortController(); receiptRequests.current.add(control); deliveryBusy.current = true;
    void currentApi.current.acknowledgeMessages(communityId, rideId, ids, "delivered", control.signal)
      .then(() => { if (!control.signal.aborted) { ids.forEach((id) => delivered.current.add(id)); setReceiptNotice(null); } })
      .catch(() => { if (!control.signal.aborted && mounted.current) setReceiptNotice("Delivery acknowledgement could not be confirmed. Refresh chat to retry."); })
      .finally(() => { receiptRequests.current.delete(control); deliveryBusy.current = false; });
  }, [opened, phase, messages, communityId, rideId]);

  async function markRead() {
    if (!opened || phase !== "ready" || AppState.currentState !== "active" || receiptBusy) return;
    const ids = messages.filter((item) => item.viewerRelation === "recipient" && !readIds.has(item.id)).map((item) => item.id);
    if (!ids.length) return;
    const control = new AbortController(); receiptRequests.current.add(control); setReceiptBusy("read"); setReceiptNotice(null);
    try {
      await currentApi.current.acknowledgeMessages(communityId, rideId, ids, "read", control.signal);
      if (!control.signal.aborted && mounted.current) {
        ids.forEach((id) => delivered.current.add(id));
        setReadIds((previous) => new Set([...previous, ...ids]));
        setReceiptNotice("Read acknowledgement saved for the displayed messages.");
      }
    } catch { if (!control.signal.aborted && mounted.current) setReceiptNotice("Read acknowledgement could not be confirmed. Try again while chat is open."); }
    finally { receiptRequests.current.delete(control); if (mounted.current) setReceiptBusy(null); }
  }

  async function checkReceipt(messageId: string) {
    if (!opened || phase !== "ready" || AppState.currentState !== "active" || receiptBusy) return;
    const control = new AbortController(); receiptRequests.current.add(control); setReceiptBusy(messageId); setReceiptNotice(null);
    try {
      const summary = await currentApi.current.messageReceiptSummary(communityId, rideId, messageId, control.signal);
      if (!control.signal.aborted && mounted.current) setSummaries((previous) => ({ ...previous, [messageId]: summary }));
    } catch {
      if (!control.signal.aborted && mounted.current) {
        setSummaries((previous) => { const next = { ...previous }; delete next[messageId]; return next; });
        setReceiptNotice("Message status could not be confirmed. Refresh the ride and try again.");
      }
    } finally { receiptRequests.current.delete(control); if (mounted.current) setReceiptBusy(null); }
  }

  const send = useCallback(async (kind: RideChatMessage["kind"], retry = false) => {
    if (!opened || !storageReady || sending.current || AppState.currentState !== "active" ||
        (retry ? !pending : phase !== "ready")) return;
    const attempt = retry && pending ? pending : { key: randomUUID(), text: draft, kind };
    if (!attempt.text.trim()) { setNotice("Write a message before sending."); return; }
    sending.current = true; setBusy(true); setNotice(null);
    const control = new AbortController(); sendAbort.current = control;
    let stored = retry && !!pending;
    let accepted = false;
    try {
      if (!retry) {
        if (durable) {
          if (!queue.current) throw new Error("Encrypted chat queue is unavailable");
          const count = await queue.current.add({ requestKey: attempt.key, kind: attempt.kind, text: attempt.text,
            createdAt: new Date().toISOString() });
          stored = true; if (mounted.current) { setQueuedCount(count); setDraft(""); }
          if (pending) {
            setNotice("Message saved in the encrypted queue behind the earlier pending message. Retry the oldest message first.");
            return;
          }
        }
        setPending(attempt);
      }
      if (control.signal.aborted) throw new RidesApiError("cancelled");
      if (attempt.kind === "announcement") await currentApi.current.announce(communityId, rideId, attempt.key, attempt.text, control.signal);
      else await currentApi.current.sendMessage(communityId, rideId, attempt.key, attempt.text, control.signal);
      accepted = true;
      let next = null;
      if (durable && queue.current) {
        const count = await queue.current.remove(attempt.key);
        next = await queue.current.first();
        if (mounted.current) setQueuedCount(count);
      }
      replayAllowed.current = true; replayFailures.current = 0; replayAfter.current = 0;
      if (mounted.current) { setPending(next ? { key: next.requestKey, kind: next.kind, text: next.text } : null);
        if (!durable || !retry) setDraft(""); clearView(); setReload((value) => value + 1); }
    } catch (error) {
      if (mounted.current) {
        if (!stored && durable) {
          setNotice("Encrypted message storage is unavailable. This message was not sent; your text remains in the editor.");
        } else if (accepted) {
          replayAllowed.current = true;
          replayFailures.current = Math.min(replayFailures.current + 1, 4);
          replayAfter.current = Date.now() + Math.min(15000 * 2 ** (replayFailures.current - 1), 120000);
          setNotice("The server accepted this message, but encrypted local cleanup could not be confirmed. Retry its exact content to reconcile the receipt.");
        } else if (error instanceof RidesApiError && (error.kind === "network" || error.kind === "unavailable" || error.kind === "cancelled")) {
          if (durable) {
            replayAllowed.current = true;
            replayFailures.current = Math.min(replayFailures.current + 1, 4);
            replayAfter.current = Date.now() + Math.min(15000 * 2 ** (replayFailures.current - 1), 120000);
          }
          setNotice(durable ? "Send is unconfirmed. The exact message is encrypted locally; retry it when connected."
            : "Send is unconfirmed. Retry the same message to get its server receipt, or discard the local draft and refresh.");
        } else {
          if (durable) replayAllowed.current = false;
          if (!durable) setPending(null);
          setNotice(durable ? "Message was rejected. The encrypted draft remains until you retry or discard it. Refresh the ride before retrying."
            : "Message was not confirmed. Refresh the ride and review your text before trying again.");
          clearView(); setPhase("error");
        }
      }
    } finally { if (sendAbort.current === control) sendAbort.current = null; sending.current = false; if (mounted.current) setBusy(false); }
  }, [opened, storageReady, phase, pending, draft, durable, communityId, rideId, clearView]);

  useEffect(() => {
    if (!opened || !durable || !storageReady || phase !== "ready" || !pending) return;
    function replay() {
      if (AppState.currentState === "active" && !sending.current && replayAllowed.current && Date.now() >= replayAfter.current) {
        void send(pending!.kind, true);
      }
    }
    const timer = setInterval(replay, 5000);
    replay();
    return () => clearInterval(timer);
  }, [opened, durable, storageReady, phase, pending, send]);

  async function discardPending() {
    if (!pending || busy) return;
    setBusy(true);
    try {
      let next = null;
      if (durable && queue.current) {
        const count = await queue.current.remove(pending.key);
        next = await queue.current.first();
        if (mounted.current) setQueuedCount(count);
      }
      replayAllowed.current = true; replayFailures.current = 0; replayAfter.current = 0;
      if (mounted.current) { setPending(next ? { key: next.requestKey, kind: next.kind, text: next.text } : null);
        setDraft(""); setNotice("The earlier request may already be on the server. Refresh messages to check."); }
    } catch { if (mounted.current) setNotice("Encrypted local draft could not be removed. Retry cleanup before sending another message."); }
    finally { if (mounted.current) setBusy(false); }
  }

  if (!opened) return <Button label="Open ride chat" variant="text" onPress={() => {
    clearView(); setNotice(null); if (durable) { setStorageReady(false); setStorageError(false); } setOpened(true);
  }} />;
  return <View style={styles.group}>
    <Text accessibilityRole="header" style={styles.heading}>Ride chat</Text>
    <Text style={styles.note}>Showing up to 50 recent server messages. This view refreshes while the ride screen is open. Server acceptance does not prove another rider received or read a message.</Text>
    {storageError ? <StateNotice title="Encrypted chat storage unavailable" message="This Android build cannot safely save pending chat drafts. Check the development build before sending." kind="error" /> : null}
    {phase === "loading" ? <StateNotice title="Loading ride chat" message="Checking current ride participation and recent messages." kind="loading" /> : null}
    {phase === "error" ? <StateNotice title="Ride chat unavailable" message="Current access or messages could not be confirmed. Refresh before relying on this conversation." kind="error" /> : null}
    {phase === "ready" && messages.length === 0 ? <StateNotice title="No messages yet" message="Current ride participants can start the conversation." /> : null}
    {messages.map((item) => <View key={item.id} style={styles.message}>
      <Text style={styles.meta}>{item.kind === "announcement" ? "Leader announcement" : `Rider ${item.senderAccountId.slice(0, 8)}`} · {new Date(item.createdAt).toLocaleTimeString()} · server #{item.sequence}</Text>
      <Text style={styles.body}>{item.body}</Text>
      {item.viewerRelation === "sender" ? <>
        {summaries[item.id] ? <Text style={styles.meta}>{summaries[item.id].deliveredRecipients} of {summaries[item.id].intendedRecipients} recipients acknowledged delivery · {summaries[item.id].readRecipients} acknowledged read</Text> : null}
        <Button label={`Check message ${item.sequence} delivery status`} variant="text" disabled={!!receiptBusy || phase !== "ready"}
          onPress={() => { void checkReceipt(item.id); }} />
      </> : null}
    </View>)}
    {messages.some((item) => item.viewerRelation === "recipient" && !readIds.has(item.id)) ?
      <Button label="Mark displayed messages as read" disabled={!!receiptBusy || phase !== "ready"}
        onPress={() => { void markRead(); }} /> : null}
    {receiptNotice ? <StateNotice title="Message receipt status" message={receiptNotice} /> : null}
    {durable && queuedCount > 0 ? <Text style={styles.meta}>{queuedCount} encrypted pending message{queuedCount === 1 ? "" : "s"} in this ride.</Text> : null}
    {durable && pending ? <Text style={styles.body}>Oldest pending {pending.kind}: {pending.text}</Text> : null}
    <TextField label="Ride message" value={durable ? draft : pending?.text ?? draft} onChangeText={setDraft}
      editable={!busy && (durable || !pending) && phase === "ready" && storageReady}
      multiline maxLength={2000} placeholder="Message current ride participants" />
    {notice ? <StateNotice title="Message status" message={notice} kind={pending ? "info" : "error"} /> : null}
    {pending ? <Button label={pending.kind === "announcement" ? "Retry unconfirmed announcement" : "Retry unconfirmed message"}
      loading={busy} disabled={busy || !storageReady} onPress={() => { void send(pending.kind, true); }} /> : null}
    {(!pending || durable) ? <>
      <Button label="Send ride message" loading={busy} disabled={busy || phase !== "ready" || !storageReady} onPress={() => { void send("text"); }} />
      {role === "Leader" ? <Button label="Post Leader announcement" disabled={busy || phase !== "ready" || !storageReady}
        onPress={() => { void send("announcement"); }} /> : null}
    </> : null}
    {pending ? <Button label="Discard unconfirmed local draft" variant="text" disabled={busy || !storageReady}
      onPress={() => { void discardPending(); }} /> : null}
    <Button label="Refresh ride chat" variant="text" disabled={busy} onPress={() => { clearView(); setReload((value) => value + 1); }} />
    <Button label="Close ride chat" variant="text" onPress={() => { sendAbort.current?.abort(); abortReceipts(); clearView(); setOpened(false); }} />
  </View>;
}

const styles = StyleSheet.create({
  group: { gap: spacing.md, paddingVertical: spacing.md },
  heading: { ...typography.heading3, color: colors.text },
  note: { ...typography.caption, color: colors.textMuted },
  message: { gap: spacing.xs, padding: spacing.md, backgroundColor: colors.surface },
  meta: { ...typography.caption, color: colors.textMuted },
  body: { ...typography.body, color: colors.text },
});
