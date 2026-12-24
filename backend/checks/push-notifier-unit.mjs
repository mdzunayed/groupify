import assert from "node:assert/strict";
import { test } from "node:test";
import { createRequire } from "node:module";
import { createVerify, generateKeyPairSync } from "node:crypto";

const require = createRequire(import.meta.url);
const { FcmSender } = require("../dist/push/fcm-sender.js");
const { PushNotifierService, chatGapMs } = require("../dist/push/push-notifier.service.js");

const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const serviceAccount = { client_email: "push@example.iam.gserviceaccount.com", token_uri: "https://oauth2.example/token",
  private_key: privateKey.export({ type: "pkcs8", format: "pem" }) };
const ride = "22222222-2222-4222-8222-222222222222";
const community = "11111111-1111-4111-8111-111111111111";

/** Answers like Google's token endpoint and the FCM send endpoint, and records every call. */
function fakeGoogle(answers = {}) {
  const calls = [];
  const fetcher = async (url, init) => {
    calls.push({ url, init });
    if (url === serviceAccount.token_uri) {
      return new Response(JSON.stringify({ access_token: `access-${calls.length}`, expires_in: 3600 }), { status: 200 });
    }
    const token = JSON.parse(init.body).message.token;
    const answer = answers[token] ?? [200, "{}"];
    return new Response(answer[1], { status: answer[0] });
  };
  return { calls, fetcher };
}

test("without a project and service account nothing is configured or sent", async () => {
  const { calls, fetcher } = fakeGoogle();
  for (const options of [{}, { projectId: "groupify-test" }, { serviceAccount, fetcher }, { projectId: "Bad Project", serviceAccount, fetcher },
    { projectId: "groupify-test", serviceAccountFile: "missing-file.json", fetcher }]) {
    const sender = new FcmSender(options);
    assert.equal(sender.configured, false);
    assert.equal(await sender.send({ token: "t", title: "x", body: "y", data: {}, channel: "chat", urgent: false }), "failed");
  }
  assert.equal(calls.length, 0);
});

test("the sender signs a service-account JWT, reuses the access token and builds an FCM v1 message", async () => {
  let now = 1_800_000_000_000;
  const { calls, fetcher } = fakeGoogle();
  const sender = new FcmSender({ projectId: "groupify-test", serviceAccount, fetcher, now: () => now });
  assert.equal(sender.configured, true);
  const message = { token: "phone-a", title: "SOS on Hill run", body: "A rider needs help.", data: { type: "sos", rideId: ride },
    channel: "sos", urgent: true };
  assert.equal(await sender.send(message), "sent");
  assert.equal(await sender.send({ ...message, token: "phone-b", urgent: false, channel: "chat", collapseKey: "chat-1" }), "sent");
  assert.equal(calls.length, 3, "One token exchange for two sends");

  const form = new URLSearchParams(calls[0].init.body);
  assert.equal(form.get("grant_type"), "urn:ietf:params:oauth:grant-type:jwt-bearer");
  const [header, claims, signature] = form.get("assertion").split(".");
  assert.deepEqual(JSON.parse(Buffer.from(header, "base64url")), { alg: "RS256", typ: "JWT" });
  const body = JSON.parse(Buffer.from(claims, "base64url"));
  assert.equal(body.iss, serviceAccount.client_email);
  assert.equal(body.aud, serviceAccount.token_uri);
  assert.equal(body.scope, "https://www.googleapis.com/auth/firebase.messaging");
  assert.equal(body.exp - body.iat, 3600);
  assert.ok(createVerify("RSA-SHA256").update(`${header}.${claims}`).verify(publicKey, Buffer.from(signature, "base64url")));

  assert.equal(calls[1].url, "https://fcm.googleapis.com/v1/projects/groupify-test/messages:send");
  assert.equal(calls[1].init.headers.Authorization, "Bearer access-1");
  const urgent = JSON.parse(calls[1].init.body).message;
  assert.deepEqual(urgent.notification, { title: "SOS on Hill run", body: "A rider needs help." });
  assert.deepEqual(urgent.data, { type: "sos", rideId: ride });
  assert.equal(urgent.android.priority, "HIGH");
  assert.equal(urgent.android.notification.channel_id, "sos");
  assert.equal(urgent.apns.headers["apns-priority"], "10");
  const quiet = JSON.parse(calls[2].init.body).message;
  assert.equal(quiet.android.priority, "NORMAL");
  assert.equal(quiet.android.collapse_key, "chat-1");
  assert.equal(quiet.apns.headers["apns-collapse-id"], "chat-1");

  now += 3_600_000;
  await sender.send(message);
  assert.equal(calls.at(-2).url, serviceAccount.token_uri, "An expiring access token is exchanged again");
});

test("only answers about the token itself mark it invalid", async () => {
  const { fetcher } = fakeGoogle({
    gone: [404, JSON.stringify({ error: { status: "NOT_FOUND", details: [{ errorCode: "UNREGISTERED" }] } })],
    malformed: [400, JSON.stringify({ error: { status: "INVALID_ARGUMENT", details: [{ fieldViolations: [{ field: "message.token" }] }] } })],
    payload: [400, JSON.stringify({ error: { status: "INVALID_ARGUMENT", details: [{ fieldViolations: [{ field: "message.data" }] }] } })],
    busy: [503, "{}"],
  });
  const sender = new FcmSender({ projectId: "groupify-test", serviceAccount, fetcher });
  const send = (token) => sender.send({ token, title: "t", body: "b", data: {}, channel: "rides", urgent: false });
  assert.equal(await send("gone"), "invalid_token");
  assert.equal(await send("malformed"), "invalid_token");
  assert.equal(await send("payload"), "failed");
  assert.equal(await send("busy"), "failed");
});

function notifier({ rows, results = {}, now = () => 0 }) {
  const sent = [], removed = [], asked = [];
  const sender = { configured: true, send: async (message) => { sent.push(message); return results[message.token] ?? "sent"; } };
  const service = new PushNotifierService(sender, async (notice) => { asked.push(notice); return rows; },
    async (tokens) => { removed.push(...tokens); }, now);
  return { service, sent, removed, asked };
}
const row = (token, account, title = "Hill run") => ({ token, account_id: account, title, community_name: "Dhaka Riders" });

test("notifications carry the ride and community, never a message, and forget invalid tokens", async () => {
  const { service, sent, removed, asked } = notifier({ rows: [row("a1", "a"), row("a2", "a"), row("b1", "b", null)], results: { a2: "invalid_token" } });
  service.notify({ type: "sos", communityId: community, rideId: ride, actorAccountId: "actor" });
  await service.settle();
  assert.deepEqual(asked, [{ type: "sos", communityId: community, rideId: ride, actorAccountId: "actor" }]);
  assert.deepEqual(sent.map((message) => [message.token, message.title, message.channel, message.urgent]),
    [["a1", "SOS on Hill run", "sos", true], ["a2", "SOS on Hill run", "sos", true], ["b1", "SOS on your ride", "sos", true]]);
  assert.deepEqual(sent[0].data, { type: "sos", communityId: community, rideId: ride });
  assert.deepEqual(removed, ["a2"]);

  sent.length = 0;
  service.notify({ type: "ride_started", communityId: community, rideId: ride, actorAccountId: "actor" });
  await service.settle();
  assert.deepEqual(sent.map((message) => [message.title, message.body, message.urgent]).slice(1),
    [["Ride started", "Hill run in Dhaka Riders has started.", false], ["Ride started", "A ride in Dhaka Riders has started.", false]]);
});

test("chat notifications reach each rider at most once every two minutes per ride", async () => {
  let now = 0;
  const { service, sent } = notifier({ rows: [row("a1", "a"), row("a2", "a"), row("b1", "b")], now: () => now });
  const chat = { type: "chat", communityId: community, rideId: ride, actorAccountId: "actor" };
  service.notify(chat);
  await service.settle();
  assert.deepEqual(sent.map((message) => message.token), ["a1", "a2", "b1"]);
  assert.equal(sent[0].collapseKey, `chat-${ride}`);
  assert.equal(sent[0].body, "New message on Hill run.");
  now += chatGapMs - 1;
  service.notify(chat);
  await service.settle();
  assert.equal(sent.length, 3);
  now += 1;
  service.notify(chat);
  await service.settle();
  assert.equal(sent.length, 6);
});

test("an unconfigured sender is never asked and a failing lookup does not throw", async () => {
  let asked = 0;
  const quiet = new PushNotifierService({ configured: false, send: async () => { throw new Error("unexpected"); } },
    async () => { asked += 1; return []; }, async () => undefined);
  quiet.notify({ type: "sos", communityId: community, rideId: ride, actorAccountId: "actor" });
  await quiet.settle();
  assert.equal(asked, 0);
  const failing = new PushNotifierService({ configured: true, send: async () => "sent" },
    async () => { throw new Error("database down"); }, async () => undefined);
  failing.notify({ type: "sos", communityId: community, rideId: ride, actorAccountId: "actor" });
  await failing.settle();
});
