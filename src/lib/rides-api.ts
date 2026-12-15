import { createProfileApi, type ProfileFailure, type ProfileTransport } from "./profile-api";

export type CommunityRole = "Leader" | "Co-leader" | "Member";
export type Community = Readonly<{ id: string; name: string; role: CommunityRole }>;
export type RideVehicleType = "motorcycle" | "bicycle";
export type Ride = Readonly<{ id: string; communityId: string; mode: "immediate" | "scheduled"; scheduledFor: string | null;
  title: string | null; vehicleType: RideVehicleType | null; state: "draft" | "active" | "completed"; createdAt: string; startedAt: string | null; endedAt: string | null; joined: boolean }>;
export type RidePoint = Readonly<{ latitude: number; longitude: number }>;
export type RideHistoryEntry = Readonly<{ ride: Ride; durationSeconds: number; destination: RidePoint | null; breakpointCount: number }>;
export type RideStatistics = Readonly<{ completedRides: number; totalDurationSeconds: number; latestRideAt: string | null }>;
export type ActiveRideEmergency = Readonly<{ id: string; rideId: string; triggeredBy: string; triggeredAt: string;
  state: "active"; resolvedBy: null; resolvedAt: null; viewerRelation: "trigger" | "recipient" | "other";
  location: Readonly<RidePoint & { accuracyM: number; capturedAt: string }> | null }>;
export type ActiveRideEmergencyPage = Readonly<{ rideId: string; emergencies: readonly ActiveRideEmergency[]; nextCursor: string | null }>;
export type ResolvedRideEmergency = Readonly<{ id: string; rideId: string; triggeredBy: string; triggeredAt: string;
  state: "resolved"; resolvedBy: string; resolvedAt: string }>;
export type RideEmergencyRecord = Readonly<{ id: string; rideId: string; triggeredBy: string;
  triggeredAt: string; state: "active" | "resolved"; resolvedBy: string | null; resolvedAt: string | null }>;
export type EmergencyActivationReceipt = Readonly<{ emergency: RideEmergencyRecord; deliveryStatus: "unconfirmed" }>;
export type EmergencyHistoryPage = Readonly<{ rideId: string; emergencies: readonly RideEmergencyRecord[]; nextCursor: string | null }>;
export type EmergencyForegroundReceiptSummary = Readonly<{ emergencyId: string; intendedRecipients: number;
  foregroundAcknowledgedRecipients: number }>;
export type RoutePlan = Readonly<{ id: string; communityId: string; revision: number; destination: RidePoint | null; breakpoints: readonly RidePoint[] }>;
export type RideIntent = { mode: "immediate" } | { mode: "scheduled"; scheduledFor: string };
export type RouteInput = { expectedRevision: number; destination: RidePoint | null; breakpoints: readonly RidePoint[] };
export type RideEvent = Readonly<{ sequence: string; rideId: string; kind: "created" | "started" | "ended"; occurredAt: string }>;
export type RideLocationConsent = Readonly<{ rideId: string; communityId: string; consented: boolean }>;
export type RideLocationSample = Readonly<{ sampleId: string; capturedAt: string; latitude: number; longitude: number; accuracyM: number }>;
export type RideLocationReceipt = Readonly<{ sampleId: string; receivedAt: string }>;
export type RideLiveLocation = Readonly<{ accountId: string; latitude: number; longitude: number; accuracyM: number;
  capturedAt: string; receivedAt: string }>;
export type RideLocationPage = Readonly<{ rideId: string; communityId: string; locations: readonly RideLiveLocation[]; nextCursor: string | null }>;
export type RideChatMessage = Readonly<{ id: string; sequence: string; senderAccountId: string; kind: "text" | "announcement";
  viewerRelation: "sender" | "recipient" | "other"; body: string; createdAt: string }>;
export type RideChatPage = Readonly<{ rideId: string; communityId: string; messages: readonly RideChatMessage[]; nextCursor: string | null }>;
export type RideChatReceiptSummary = Readonly<{ messageId: string; intendedRecipients: number;
  deliveredRecipients: number; readRecipients: number }>;
type Options = { baseUrl: string | undefined; getToken: () => Promise<string | null>; fetcher?: ProfileTransport; allowLocalHttp?: boolean };
type Response = Awaited<ReturnType<ProfileTransport>>;
export class RidesApiError extends Error {
  constructor(readonly kind: ProfileFailure | "not-found") { super("Ride request failed."); this.name = "RidesApiError"; }
}
function fail(kind: RidesApiError["kind"]): never { throw new RidesApiError(kind); }
/** Development builds only: name the real cause in Metro/logcat. Never pass tokens or response bodies. */
function developmentWarning(message: string, detail: unknown) {
  if (process.env.NODE_ENV === "development") console.warn(`[groupify] ${message}`, detail);
}
function object(value: unknown): value is Record<string, unknown> { return !!value && typeof value === "object" && !Array.isArray(value); }
function exact(value: unknown, names: string): value is Record<string, unknown> {
  return object(value) && Object.keys(value).sort().join(",") === names;
}
function uuid(value: unknown): value is string { return typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(value); }
function identifier(value: string) { if (!uuid(value)) fail("invalid"); return value; }
function eventCursor(value: unknown): value is string {
  return typeof value === "string" && /^(0|[1-9][0-9]*)$/.test(value) && BigInt(value) <= BigInt("9223372036854775807");
}
function chatCursor(value: unknown): value is string {
  return typeof value === "string" && value.length <= 19 && /^(0|[1-9][0-9]*)$/.test(value) && BigInt(value) <= 9223372036854775807n;
}
function chatText(value: unknown): value is string {
  if (typeof value !== "string" || !value.trim() || [...value].length > 2000) return false;
  return [...value].every((part) => { const point = part.codePointAt(0)!;
    return !((point < 32 && point !== 9 && point !== 10) || point === 127 || (point >= 0xd800 && point <= 0xdfff)); });
}
function chatMessage(value: unknown): RideChatMessage {
  if (!exact(value, "body,createdAt,id,kind,senderAccountId,sequence,viewerRelation") || !uuid(value.id) || !chatCursor(value.sequence) ||
      value.sequence === "0" || !uuid(value.senderAccountId) || !["text", "announcement"].includes(value.kind as string) ||
      !["sender", "recipient", "other"].includes(value.viewerRelation as string) || !chatText(value.body) || !instant(value.createdAt)) fail("protocol");
  return Object.freeze({ id: value.id, sequence: value.sequence, senderAccountId: value.senderAccountId,
    kind: value.kind as RideChatMessage["kind"], viewerRelation: value.viewerRelation as RideChatMessage["viewerRelation"],
    body: value.body, createdAt: value.createdAt });
}
function role(value: unknown): value is CommunityRole { return value === "Leader" || value === "Co-leader" || value === "Member"; }
function instant(value: unknown): value is string {
  return typeof value === "string" && /^(?!0000)\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(value) &&
    Number.isFinite(Date.parse(value)) && new Date(value).toISOString() === value;
}
function point(value: unknown): RidePoint {
  if (!exact(value, "latitude,longitude") || typeof value.latitude !== "number" || !Number.isFinite(value.latitude) || Math.abs(value.latitude) > 90 ||
      typeof value.longitude !== "number" || !Number.isFinite(value.longitude) || Math.abs(value.longitude) > 180) fail("protocol");
  return Object.freeze({ latitude: value.latitude, longitude: value.longitude });
}
function rideTitle(value: unknown) { return value === null || (typeof value === "string" && value.length > 0 && Array.from(value).length <= 80); }
function vehicleType(value: unknown) { return value === null || value === "motorcycle" || value === "bicycle"; }
function ride(value: unknown, communityId: string): Ride {
  if (!exact(value, "communityId,createdAt,endedAt,id,joined,mode,scheduledFor,startedAt,state,title,vehicleType") || !uuid(value.id) || value.communityId !== communityId ||
      !rideTitle(value.title) || !vehicleType(value.vehicleType) ||
      !["immediate", "scheduled"].includes(value.mode as string) || !["draft", "active", "completed"].includes(value.state as string) ||
      !instant(value.createdAt) || !(value.scheduledFor === null || instant(value.scheduledFor)) ||
      !(value.startedAt === null || instant(value.startedAt)) || !(value.endedAt === null || instant(value.endedAt)) || typeof value.joined !== "boolean" ||
      (value.mode === "immediate" ? value.scheduledFor !== null : value.scheduledFor === null) ||
      (value.state === "draft" ? value.startedAt !== null || value.endedAt !== null : value.startedAt === null) ||
      (value.state === "completed" ? value.endedAt === null : value.endedAt !== null) || (value.state !== "active" && value.joined)) fail("protocol");
  return Object.freeze(value as unknown as Ride);
}
function historyEntry(value: unknown, communityId: string): RideHistoryEntry {
  if (!exact(value, "breakpointCount,destination,durationSeconds,ride") ||
      typeof value.durationSeconds !== "number" || !Number.isSafeInteger(value.durationSeconds) || value.durationSeconds < 0 ||
      typeof value.breakpointCount !== "number" || !Number.isSafeInteger(value.breakpointCount) || value.breakpointCount < 0) fail("protocol");
  const completed = ride(value.ride, communityId);
  if (completed.state !== "completed" || completed.startedAt === null || completed.endedAt === null ||
      value.durationSeconds !== Math.max(0, Math.floor((Date.parse(completed.endedAt) - Date.parse(completed.startedAt)) / 1000))) fail("protocol");
  return Object.freeze({ ride: completed, durationSeconds: value.durationSeconds, breakpointCount: value.breakpointCount,
    destination: value.destination === null ? null : point(value.destination) });
}
function activeEmergency(value: unknown, rideId: string): ActiveRideEmergency {
  if (!exact(value, "id,location,resolvedAt,resolvedBy,rideId,state,triggeredAt,triggeredBy,viewerRelation") || !uuid(value.id) ||
      value.rideId !== rideId || !uuid(value.triggeredBy) || !instant(value.triggeredAt) ||
      value.state !== "active" || value.resolvedBy !== null || value.resolvedAt !== null ||
      !["trigger", "recipient", "other"].includes(value.viewerRelation as string)) fail("protocol");
  let location: ActiveRideEmergency["location"] = null;
  if (value.location !== null) {
    if (!exact(value.location, "accuracyM,capturedAt,latitude,longitude") ||
        typeof value.location.accuracyM !== "number" || !Number.isFinite(value.location.accuracyM) ||
        value.location.accuracyM < 0 || value.location.accuracyM > 10000 || !instant(value.location.capturedAt) ||
        Date.parse(value.location.capturedAt) > Date.parse(value.triggeredAt)) fail("protocol");
    location = Object.freeze({ ...point({ latitude: value.location.latitude, longitude: value.location.longitude }),
      accuracyM: value.location.accuracyM, capturedAt: value.location.capturedAt });
  }
  return Object.freeze({ id: value.id, rideId, triggeredBy: value.triggeredBy, triggeredAt: value.triggeredAt,
    state: "active", resolvedBy: null, resolvedAt: null, viewerRelation: value.viewerRelation as ActiveRideEmergency["viewerRelation"], location });
}
function emergencyRecord(value: unknown, rideId: string): RideEmergencyRecord {
  if (!exact(value, "id,resolvedAt,resolvedBy,rideId,state,triggeredAt,triggeredBy") ||
      !uuid(value.id) || value.rideId !== rideId || !uuid(value.triggeredBy) || !instant(value.triggeredAt) ||
      !(value.state === "active" && value.resolvedBy === null && value.resolvedAt === null ||
        value.state === "resolved" && uuid(value.resolvedBy) && instant(value.resolvedAt) &&
        Date.parse(value.resolvedAt) >= Date.parse(value.triggeredAt))) fail("protocol");
  return Object.freeze(value as RideEmergencyRecord);
}
function route(value: unknown, communityId: string, id: string): RoutePlan {
  if (!exact(value, "breakpoints,communityId,destination,id,revision") || value.id !== id || value.communityId !== communityId ||
      typeof value.revision !== "number" || !Number.isInteger(value.revision) || value.revision < 0 || value.revision > 2147483647 || !Array.isArray(value.breakpoints)) fail("protocol");
  return Object.freeze({ id, communityId, revision: value.revision, destination: value.destination === null ? null : point(value.destination),
    breakpoints: Object.freeze(Array.from(value.breakpoints, point)) });
}

export function createRidesApi(options: Options) {
  // Reuse bootstrap and its HTTPS configuration checks from the existing account client.
  const accounts = createProfileApi(options);
  const base = new URL(options.baseUrl!.trim()).toString().replace(/\/+$/, "");
  const fetcher = options.fetcher ?? globalThis.fetch;
  async function request(path: string, method: string, body?: unknown, key?: string, signal?: AbortSignal) {
    if (signal?.aborted) return fail("cancelled");
    let token: string | null;
    try { token = await options.getToken(); } catch { return fail("authentication"); }
    if (signal?.aborted) return fail("cancelled");
    if (!token || /[^\x21-\x7e]/.test(token)) return fail("authentication");
    let response: Response;
    try {
      response = await fetcher(base + path, { method, credentials: "omit", redirect: "error", signal,
        headers: { Authorization: `Bearer ${token}`, Accept: "application/json", "Cache-Control": "no-store",
          ...(body === undefined ? {} : { "Content-Type": "application/json" }), ...(key ? { "Idempotency-Key": key } : {}) },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
    } catch (cause) {
      if (!signal?.aborted) developmentWarning(`${method} ${path} failed before a response`, cause);
      return fail(signal?.aborted ? "cancelled" : "network");
    }
    if (signal?.aborted) return fail("cancelled");
    if (response.redirected || response.headers.get("cache-control") !== "no-store" || !uuid(response.headers.get("x-request-id")) ||
        response.headers.get("content-type")?.split(";")[0].trim().toLowerCase() !== "application/json") {
      developmentWarning(`${method} ${path} returned unexpected response headers`, { status: response.status, redirected: response.redirected,
        cacheControl: response.headers.get("cache-control"), requestId: response.headers.get("x-request-id"), contentType: response.headers.get("content-type") });
      return fail("protocol");
    }
    let value: unknown;
    try { value = await response.json(); } catch { return fail("protocol"); }
    if (signal?.aborted) return fail("cancelled");
    if (![200, 201].includes(response.status)) {
      if (!object(value) || value.statusCode !== response.status || value.requestId !== response.headers.get("x-request-id")) return fail("protocol");
      if (response.status === 401) return fail("authentication");
      if (response.status === 403) return fail("forbidden");
      if (response.status === 404) return fail("not-found");
      if (response.status === 409) return fail("conflict");
      if ([400, 415].includes(response.status)) return fail("invalid");
      return fail("unavailable");
    }
    if (response.status !== (method === "POST" && (path.endsWith("/rides") || path === "/v1/communities") ? 201 : 200)) return fail("protocol");
    return value;
  }
  function path(communityId: string, id?: string) { return `/v1/communities/${identifier(communityId)}/rides${id ? `/${identifier(id)}` : ""}`; }
  function cursor(after?: string) { return after ? `?after=${identifier(after)}` : ""; }
  async function sendChat(communityId: string, id: string, requestKey: string, body: string,
    kind: RideChatMessage["kind"], signal?: AbortSignal): Promise<RideChatMessage> {
    identifier(requestKey);
    if (!chatText(body)) fail("invalid");
    const suffix = kind === "announcement" ? "/messages/announcements" : "/messages";
    const value = await request(path(communityId, id) + suffix, "POST", { requestKey, text: body }, undefined, signal);
    if (!exact(value, "message")) fail("protocol");
    const message = chatMessage(value.message);
    if (message.body !== body || message.kind !== kind || message.viewerRelation !== "sender") fail("protocol");
    return message;
  }

  return Object.freeze({
    bootstrap: accounts.bootstrap,
    async sendMessage(communityId: string, id: string, requestKey: string, body: string, signal?: AbortSignal): Promise<RideChatMessage> {
      return sendChat(communityId, id, requestKey, body, "text", signal);
    },
    async announce(communityId: string, id: string, requestKey: string, body: string, signal?: AbortSignal): Promise<RideChatMessage> {
      return sendChat(communityId, id, requestKey, body, "announcement", signal);
    },
    async acknowledgeMessages(communityId: string, id: string, messageIds: readonly string[], status: "delivered" | "read",
      signal?: AbortSignal): Promise<void> {
      if (!Array.isArray(messageIds) || messageIds.length < 1 || messageIds.length > 50 ||
          messageIds.some((value) => !uuid(value)) || new Set(messageIds).size !== messageIds.length ||
          !["delivered", "read"].includes(status)) fail("invalid");
      const value = await request(path(communityId, id) + "/messages/receipts", "POST", { messageIds, status }, undefined, signal);
      if (!exact(value, "messageIds,status") || value.status !== status || !Array.isArray(value.messageIds) ||
          value.messageIds.length !== messageIds.length || value.messageIds.some((item, index) => item !== messageIds[index])) fail("protocol");
    },
    async messageReceiptSummary(communityId: string, id: string, messageId: string,
      signal?: AbortSignal): Promise<RideChatReceiptSummary> {
      identifier(messageId);
      const value = await request(path(communityId, id) + `/messages/${messageId}/receipts`, "GET", undefined, undefined, signal);
      if (!exact(value, "deliveredRecipients,intendedRecipients,messageId,readRecipients") || value.messageId !== messageId ||
          ![value.intendedRecipients, value.deliveredRecipients, value.readRecipients].every((count) =>
            typeof count === "number" && Number.isSafeInteger(count) && count >= 0) ||
          (value.deliveredRecipients as number) > (value.intendedRecipients as number) ||
          (value.readRecipients as number) > (value.deliveredRecipients as number)) fail("protocol");
      return Object.freeze({ messageId, intendedRecipients: value.intendedRecipients as number,
        deliveredRecipients: value.deliveredRecipients as number, readRecipients: value.readRecipients as number });
    },
    async messages(communityId: string, id: string, after?: string, signal?: AbortSignal): Promise<RideChatPage> {
      if (after !== undefined && !chatCursor(after)) fail("invalid");
      const value = await request(path(communityId, id) + "/messages" + (after === undefined ? "" : `?after=${after}`),
        "GET", undefined, undefined, signal);
      if (!exact(value, "communityId,messages,nextCursor,rideId") || value.communityId !== communityId || value.rideId !== id ||
          !Array.isArray(value.messages) || value.messages.length > 50 ||
          !(value.nextCursor === null || chatCursor(value.nextCursor))) fail("protocol");
      let previous = after === undefined ? 0n : BigInt(after);
      const messages = value.messages.map((item): RideChatMessage => {
        const message = chatMessage(item);
        if (BigInt(message.sequence) <= previous) fail("protocol");
        previous = BigInt(message.sequence);
        return message;
      });
      if (value.nextCursor !== null && (messages.length !== 50 || BigInt(value.nextCursor) !== previous)) fail("protocol");
      return Object.freeze({ rideId: id, communityId, messages: Object.freeze(messages), nextCursor: value.nextCursor });
    },
    async recentMessages(communityId: string, id: string, signal?: AbortSignal): Promise<RideChatPage> {
      const value = await request(path(communityId, id) + "/messages?latest=1", "GET", undefined, undefined, signal);
      if (!exact(value, "communityId,messages,nextCursor,rideId") || value.communityId !== communityId || value.rideId !== id ||
          !Array.isArray(value.messages) || value.messages.length > 50 || value.nextCursor !== null) fail("protocol");
      let previous = 0n;
      const messages = value.messages.map((item): RideChatMessage => {
        const message = chatMessage(item);
        if (BigInt(message.sequence) <= previous) fail("protocol");
        previous = BigInt(message.sequence);
        return message;
      });
      return Object.freeze({ rideId: id, communityId, messages: Object.freeze(messages), nextCursor: null });
    },
    async locationConsent(communityId: string, id: string, signal?: AbortSignal): Promise<RideLocationConsent> {
      const value = await request(path(communityId, id) + "/location-consent", "GET", undefined, undefined, signal);
      if (!exact(value, "communityId,consented,rideId") || value.communityId !== communityId || value.rideId !== id ||
          typeof value.consented !== "boolean") fail("protocol");
      return Object.freeze({ communityId, rideId: id, consented: value.consented });
    },
    async setLocationConsent(communityId: string, id: string, consented: boolean, signal?: AbortSignal): Promise<RideLocationConsent> {
      if (typeof consented !== "boolean") fail("invalid");
      const value = await request(path(communityId, id) + "/location-consent", "PUT", { consented }, undefined, signal);
      if (!exact(value, "communityId,consented,rideId") || value.communityId !== communityId || value.rideId !== id ||
          value.consented !== consented) fail("protocol");
      return Object.freeze({ communityId, rideId: id, consented });
    },
    async uploadLocationSample(communityId: string, id: string, sample: RideLocationSample, signal?: AbortSignal): Promise<RideLocationReceipt> {
      if (!uuid(sample.sampleId) || !instant(sample.capturedAt) || !Number.isFinite(sample.latitude) || Math.abs(sample.latitude) > 90 ||
          !Number.isFinite(sample.longitude) || Math.abs(sample.longitude) > 180 || !Number.isFinite(sample.accuracyM) ||
          sample.accuracyM < 0 || sample.accuracyM > 10000) fail("invalid");
      const value = await request(path(communityId, id) + "/location-samples", "POST", sample, undefined, signal);
      if (!exact(value, "receivedAt,sampleId") || value.sampleId !== sample.sampleId || !instant(value.receivedAt)) fail("protocol");
      return Object.freeze({ sampleId: sample.sampleId, receivedAt: value.receivedAt });
    },
    async locations(communityId: string, id: string, after?: string, signal?: AbortSignal): Promise<RideLocationPage> {
      if (after !== undefined && !uuid(after)) fail("invalid");
      const value = await request(path(communityId, id) + "/locations" + (after ? `?after=${after}` : ""), "GET", undefined, undefined, signal);
      if (!exact(value, "communityId,locations,nextCursor,rideId") || value.communityId !== communityId || value.rideId !== id ||
          !Array.isArray(value.locations) || value.locations.length > 50 || !(value.nextCursor === null || uuid(value.nextCursor)) ||
          (after !== undefined && value.nextCursor !== null && value.nextCursor <= after)) fail("protocol");
      let previous = "";
      const locations = value.locations.map((item): RideLiveLocation => {
        if (!exact(item, "accountId,accuracyM,capturedAt,latitude,longitude,receivedAt") || !uuid(item.accountId) ||
            item.accountId <= previous || typeof item.latitude !== "number" || !Number.isFinite(item.latitude) || Math.abs(item.latitude) > 90 ||
            typeof item.longitude !== "number" || !Number.isFinite(item.longitude) || Math.abs(item.longitude) > 180 ||
            typeof item.accuracyM !== "number" || !Number.isFinite(item.accuracyM) || item.accuracyM < 0 || item.accuracyM > 10000 ||
            !instant(item.capturedAt) || !instant(item.receivedAt)) fail("protocol");
        previous = item.accountId;
        return Object.freeze({ accountId: item.accountId, latitude: item.latitude, longitude: item.longitude,
          accuracyM: item.accuracyM, capturedAt: item.capturedAt, receivedAt: item.receivedAt });
      });
      return Object.freeze({ rideId: id, communityId, locations: Object.freeze(locations), nextCursor: value.nextCursor });
    },
    async events(communityId: string, after?: string, signal?: AbortSignal) {
      if (after !== undefined && !eventCursor(after)) return fail("invalid");
      const value = await request(`/v1/communities/${identifier(communityId)}/ride-events${after === undefined ? "" : `?after=${after}`}`,
        "GET", undefined, undefined, signal);
      if (!exact(value, "events,hasMore,nextCursor") || !Array.isArray(value.events) || value.events.length > 50 ||
          !eventCursor(value.nextCursor) || typeof value.hasMore !== "boolean") return fail("protocol");
      const events = value.events.map((item): RideEvent => {
        if (!exact(item, "kind,occurredAt,rideId,sequence") || !eventCursor(item.sequence) || !uuid(item.rideId) ||
            !["created", "started", "ended"].includes(item.kind as string) || !instant(item.occurredAt)) return fail("protocol");
        return Object.freeze({ sequence: item.sequence, rideId: item.rideId, kind: item.kind as RideEvent["kind"], occurredAt: item.occurredAt });
      });
      if (after === undefined ? events.length !== 0 || value.hasMore :
          events.some((item, index) => BigInt(item.sequence) <= BigInt(index === 0 ? after : events[index - 1].sequence)) ||
          (events.at(-1)?.sequence ?? after) !== value.nextCursor || value.hasMore && events.length !== 50) return fail("protocol");
      return { events, nextCursor: value.nextCursor, hasMore: value.hasMore };
    },
    async createCommunity(name: string, key: string, signal?: AbortSignal): Promise<{ id: string; name: string }> {
      identifier(key);
      const value = await request("/v1/communities", "POST", { name }, key, signal);
      if (!exact(value, "id,name,role") || !uuid(value.id) || value.name !== name.normalize("NFC").trim() || value.role !== "Leader") fail("protocol");
      return { id: value.id, name: value.name as string };
    },
    async communities(after?: string, signal?: AbortSignal) {
      const value = await request("/v1/me/communities" + cursor(after), "GET", undefined, undefined, signal);
      if (!exact(value, "communities,nextCursor") || !Array.isArray(value.communities) || value.communities.length > 50 ||
          !(value.nextCursor === null || uuid(value.nextCursor)) || value.nextCursor === after) return fail("protocol");
      const communities = value.communities.map((item): Community => {
        if (!exact(item, "id,name,role") || !uuid(item.id) || typeof item.name !== "string" || !item.name.trim() || !role(item.role)) return fail("protocol");
        return Object.freeze({ id: item.id, name: item.name, role: item.role });
      });
      if (new Set(communities.map((item) => item.id)).size !== communities.length ||
          (value.nextCursor !== null && (communities.length !== 50 || value.nextCursor !== communities[49].id))) return fail("protocol");
      return { communities, nextCursor: value.nextCursor };
    },
    async list(communityId: string, after?: string, signal?: AbortSignal) {
      const value = await request(path(communityId) + cursor(after), "GET", undefined, undefined, signal);
      if (!exact(value, "nextCursor,rides,role") || !role(value.role) || !Array.isArray(value.rides) || value.rides.length > 50 ||
          !(value.nextCursor === null || uuid(value.nextCursor)) || value.nextCursor === after) return fail("protocol");
      const rides = value.rides.map((item) => ride(item, communityId));
      if (new Set(rides.map((item) => item.id)).size !== rides.length ||
          (value.nextCursor !== null && (rides.length !== 50 || value.nextCursor !== rides[49].id))) return fail("protocol");
      return { role: value.role, rides, nextCursor: value.nextCursor };
    },
    async history(communityId: string, after?: string, signal?: AbortSignal) {
      const value = await request(path(communityId) + "/history" + cursor(after), "GET", undefined, undefined, signal);
      if (!exact(value, "nextCursor,rides,role") || !role(value.role) || !Array.isArray(value.rides) || value.rides.length > 50 ||
          !(value.nextCursor === null || uuid(value.nextCursor)) || value.nextCursor === after) fail("protocol");
      const rides = value.rides.map((item) => historyEntry(item, communityId));
      if (new Set(rides.map((item) => item.ride.id)).size !== rides.length ||
          (value.nextCursor !== null && (rides.length !== 50 || value.nextCursor !== rides[49].ride.id))) fail("protocol");
      return { role: value.role, rides, nextCursor: value.nextCursor };
    },
    async statistics(communityId: string, signal?: AbortSignal): Promise<RideStatistics> {
      const value = await request(path(communityId) + "/history/stats", "GET", undefined, undefined, signal);
      if (!exact(value, "completedRides,latestRideAt,totalDurationSeconds") ||
          typeof value.completedRides !== "number" || !Number.isSafeInteger(value.completedRides) || value.completedRides < 0 ||
          typeof value.totalDurationSeconds !== "number" || !Number.isSafeInteger(value.totalDurationSeconds) || value.totalDurationSeconds < 0 ||
          !(value.latestRideAt === null || instant(value.latestRideAt)) ||
          (value.completedRides === 0 ? value.latestRideAt !== null || value.totalDurationSeconds !== 0 : value.latestRideAt === null)) fail("protocol");
      return Object.freeze({ completedRides: value.completedRides, totalDurationSeconds: value.totalDurationSeconds,
        latestRideAt: value.latestRideAt });
    },
    async activeEmergencies(communityId: string, id: string, after?: string, signal?: AbortSignal): Promise<ActiveRideEmergencyPage> {
      const value = await request(path(communityId, id) + "/emergencies/active" + cursor(after), "GET", undefined, undefined, signal);
      if (!exact(value, "emergencies,nextCursor,rideId") || value.rideId !== id || !Array.isArray(value.emergencies) || value.emergencies.length > 50 ||
          !(value.nextCursor === null || uuid(value.nextCursor)) || value.nextCursor === after) fail("protocol");
      const emergencies = value.emergencies.map((item) => activeEmergency(item, id));
      if (new Set(emergencies.map((item) => item.id)).size !== emergencies.length ||
          (value.nextCursor !== null && (emergencies.length !== 50 || value.nextCursor !== emergencies[49].id))) fail("protocol");
      return Object.freeze({ rideId: id, emergencies: Object.freeze(emergencies), nextCursor: value.nextCursor });
    },
    async activateEmergency(communityId: string, id: string, requestKey: string,
      signal?: AbortSignal): Promise<EmergencyActivationReceipt> {
      identifier(requestKey);
      const value = await request(path(communityId, id) + "/emergencies", "POST", { requestKey }, undefined, signal);
      if (!exact(value, "deliveryStatus,emergency") || value.deliveryStatus !== "unconfirmed") fail("protocol");
      return Object.freeze({ emergency: emergencyRecord(value.emergency, id), deliveryStatus: "unconfirmed" });
    },
    async emergencyHistory(communityId: string, id: string, after?: string, signal?: AbortSignal): Promise<EmergencyHistoryPage> {
      const value = await request(path(communityId, id) + "/emergencies/history" + cursor(after), "GET", undefined, undefined, signal);
      if (!exact(value, "emergencies,nextCursor,rideId") || value.rideId !== id || !Array.isArray(value.emergencies) ||
          value.emergencies.length > 50 || !(value.nextCursor === null || uuid(value.nextCursor)) || value.nextCursor === after) fail("protocol");
      const emergencies = value.emergencies.map((item) => emergencyRecord(item, id));
      if (new Set(emergencies.map((item) => item.id)).size !== emergencies.length ||
          (value.nextCursor !== null && (emergencies.length !== 50 || value.nextCursor !== emergencies[49].id))) fail("protocol");
      return Object.freeze({ rideId: id, emergencies: Object.freeze(emergencies), nextCursor: value.nextCursor });
    },
    async acknowledgeEmergencies(communityId: string, id: string, emergencyIds: readonly string[], signal?: AbortSignal): Promise<void> {
      if (!Array.isArray(emergencyIds) || emergencyIds.length < 1 || emergencyIds.length > 50 ||
          emergencyIds.some((value) => !uuid(value)) || new Set(emergencyIds).size !== emergencyIds.length) fail("invalid");
      const value = await request(path(communityId, id) + "/emergencies/receipts", "POST", { emergencyIds }, undefined, signal);
      if (!exact(value, "emergencyIds") || !Array.isArray(value.emergencyIds) || value.emergencyIds.length !== emergencyIds.length ||
          value.emergencyIds.some((item, index) => item !== emergencyIds[index])) fail("protocol");
    },
    async emergencyReceiptSummary(communityId: string, id: string, emergencyId: string,
      signal?: AbortSignal): Promise<EmergencyForegroundReceiptSummary> {
      identifier(emergencyId);
      const value = await request(path(communityId, id) + `/emergencies/${emergencyId}/receipts`, "GET", undefined, undefined, signal);
      if (!exact(value, "emergencyId,foregroundAcknowledgedRecipients,intendedRecipients") || value.emergencyId !== emergencyId ||
          typeof value.intendedRecipients !== "number" || !Number.isSafeInteger(value.intendedRecipients) || value.intendedRecipients < 0 ||
          typeof value.foregroundAcknowledgedRecipients !== "number" || !Number.isSafeInteger(value.foregroundAcknowledgedRecipients) ||
          value.foregroundAcknowledgedRecipients < 0 || value.foregroundAcknowledgedRecipients > value.intendedRecipients) fail("protocol");
      return Object.freeze({ emergencyId, intendedRecipients: value.intendedRecipients,
        foregroundAcknowledgedRecipients: value.foregroundAcknowledgedRecipients });
    },
    async resolveEmergency(communityId: string, id: string, emergencyId: string, signal?: AbortSignal): Promise<ResolvedRideEmergency> {
      const value = await request(path(communityId, id) + `/emergencies/${identifier(emergencyId)}/resolve`, "POST", {}, undefined, signal);
      if (!exact(value, "id,resolvedAt,resolvedBy,rideId,state,triggeredAt,triggeredBy") || value.id !== emergencyId ||
          value.rideId !== id || !uuid(value.triggeredBy) || !instant(value.triggeredAt) || value.state !== "resolved" ||
          !uuid(value.resolvedBy) || !instant(value.resolvedAt) || Date.parse(value.resolvedAt) < Date.parse(value.triggeredAt)) fail("protocol");
      return Object.freeze(value as unknown as ResolvedRideEmergency);
    },
    async get(communityId: string, id: string, signal?: AbortSignal) {
      const value = await request(path(communityId, id), "GET", undefined, undefined, signal);
      if (!exact(value, "ride,role") || !role(value.role)) return fail("protocol");
      const selected = ride(value.ride, communityId);
      if (selected.id !== id) return fail("protocol");
      return { role: value.role, ride: selected };
    },
    async create(communityId: string, input: RideIntent, key: string, signal?: AbortSignal) {
      identifier(key);
      const value = await request(path(communityId), "POST", input, key, signal);
      if (!exact(value, "communityId,id,mode,scheduledFor,state,title,vehicleType") || !uuid(value.id) || value.communityId !== communityId || value.state !== "draft" ||
          value.title !== null || value.vehicleType !== null ||
          value.mode !== input.mode || value.scheduledFor !== (input.mode === "scheduled" ? input.scheduledFor : null)) return fail("protocol");
      return value.id;
    },
    async transition(communityId: string, id: string, action: "start" | "end", signal?: AbortSignal) {
      const value = await request(path(communityId, id) + "/" + action, "POST", {}, undefined, signal);
      if (!exact(value, "communityId,endedAt,id,startedAt,state") || value.id !== id || value.communityId !== communityId || !instant(value.startedAt) ||
          (action === "start" ? value.state !== "active" || value.endedAt !== null : value.state !== "completed" || !instant(value.endedAt))) fail("protocol");
    },
    async participate(communityId: string, id: string, joining: boolean, signal?: AbortSignal) {
      const value = await request(path(communityId, id) + (joining ? "/join" : "/leave"), "POST", {}, undefined, signal);
      if (!exact(value, "communityId,id,joined,role") || value.id !== id || value.communityId !== communityId || value.joined !== joining || !role(value.role)) fail("protocol");
    },
    async route(communityId: string, id: string, signal?: AbortSignal) {
      return route(await request(path(communityId, id) + "/route", "GET", undefined, undefined, signal), communityId, id);
    },
    async saveRoute(communityId: string, id: string, input: RouteInput, signal?: AbortSignal) {
      const saved = route(await request(path(communityId, id) + "/route", "PUT", input, undefined, signal), communityId, id);
      const samePoint = (left: RidePoint | null, right: RidePoint | null) => left === null || right === null
        ? left === right : left.latitude === right.latitude && left.longitude === right.longitude;
      if (saved.revision !== input.expectedRevision + 1 || !samePoint(saved.destination, input.destination) ||
          saved.breakpoints.length !== input.breakpoints.length || !saved.breakpoints.every((point, index) => samePoint(point, input.breakpoints[index]))) fail("protocol");
      return saved;
    },
  });
}
