import { BadRequestException, ConflictException, HttpException, Inject, Injectable, OnApplicationShutdown, Optional,
  ServiceUnavailableException, UnauthorizedException } from "@nestjs/common";
import { randomBytes, randomUUID, scrypt as scryptCallback, createHash, timingSafeEqual } from "node:crypto";
import { promisify } from "node:util";
import { Db, MongoClient } from "mongodb";

import { DevelopmentPhoneCodeSender, PHONE_CODE_SENDER, type PhoneCodeSender, phoneNumber } from "./phone-code-sender";

const scrypt = promisify(scryptCallback);
const testOtp = "222222";
const challengeLifetimeMs = 5 * 60 * 1000;
/** After a phone code is right, a new rider has this long to choose a name and username. */
const phoneSignUpLifetimeMs = 15 * 60 * 1000;
const sessionLifetimeMs = 7 * 24 * 60 * 60 * 1000;
// Every SMS costs money, so a phone number gets one code per 30 seconds and five an hour, on top of the source limit.
const rateLimits = {
  source: { windowMs: 5 * 60 * 1000, limit: 30 },
  username: { windowMs: 15 * 60 * 1000, limit: 10 },
  "phone-burst": { windowMs: 30 * 1000, limit: 1 },
  phone: { windowMs: 60 * 60 * 1000, limit: 5 },
} as const;
type Pending = { challengeId: string; purpose: "register" | "login" | "deactivate" | "delete" | "recover";
  expiresAt: Date; attempts: number; sessionId?: string; cycleId?: string;
  /** Set when the code went to the account's phone: the sender's reference for checking it. */
  reference?: string };
/** An account made with a phone number has no password; it signs in, closes and recovers with codes to that phone. */
type Account = { _id: string; username: string; displayName: string; passwordHash?: string; phone?: string;
  verified: boolean; active: boolean; pending?: Pending; createdAt: Date;
  deletionCycleId?: string; deletionRequestedAt?: Date; recoveryUntil?: Date;
  recoveryCompletedCycleId?: string; recoveryClosedCycleId?: string };
/** A code sent to a phone that may not belong to any account yet. `verifiedAt` marks a right code that is still
 * waiting for a new rider's name and username. */
type PhoneChallenge = { _id: string; purpose: "signin" | "link"; phone: string; reference: string; attempts: number;
  createdAt: Date; expiresAt: Date; verifiedAt?: Date; accountId?: string; sessionId?: string };
type Session = { _id: string; accountId: string; tokenHash: string; expiresAt: Date; createdAt: Date; revokedAt?: Date };
type RateBucket = { _id: string; count: number; expiresAt: Date };
export type VerifiedExternalIdentity = Readonly<{ provider: string; issuer: string; subject: string; sessionId: string }>;
export type AuthAccount = Readonly<{ accountId: string; username: string; displayName: string; hasPassword: boolean; phone?: string }>;
export type PhoneSignIn = Readonly<{ status: "signedIn"; accessToken: string; account: AuthAccount } | { status: "newAccount" }>;
export type LifecycleProof = Readonly<{ provider: "groupify"; issuer: "mongodb-local"; subject: string;
  challengeId: string; purpose: "deactivate" | "delete" | "recover"; sessionId?: string; cycleId?: string }>;
export type LifecycleCycle = Readonly<{ accountId: string; cycleId: string; requestedAt: string; recoveryUntil: string }>;

function config(): { uri: string; database: string } {
  const uri = process.env.MONGODB_URI?.trim() ?? "";
  const database = process.env.MONGODB_DATABASE?.trim() ?? "";
  if (process.env.GROUPIFY_DEV_AUTH_ENABLED !== "true" || !["development", "test"].includes(process.env.NODE_ENV ?? "") ||
      !/^mongodb(?:\+srv)?:\/\//.test(uri) || !/^[a-zA-Z0-9_-]{1,64}$/.test(database)) {
    throw new ServiceUnavailableException("Development account authentication is unavailable");
  }
  return { uri, database };
}
function username(value: unknown): string {
  if (typeof value !== "string" || !/^[a-zA-Z][a-zA-Z0-9_]{2,31}$/.test(value)) {
    throw new BadRequestException("Username must be 3–32 letters, numbers or underscores");
  }
  return value.toLowerCase();
}
function displayName(value: unknown): string {
  if (typeof value !== "string" || value.trim().length < 1 || [...value.trim()].length > 80 ||
      [...value].some((part) => { const point = part.codePointAt(0)!; return point < 32 || point === 127 || point >= 0xd800 && point <= 0xdfff; })) {
    throw new BadRequestException("Name must contain 1–80 visible characters");
  }
  return value.normalize("NFC").trim();
}
function password(value: unknown): string {
  if (typeof value !== "string" || value.length < 10 || value.length > 128 || /[\u0000-\u001f\u007f]/.test(value)) {
    throw new BadRequestException("Password must contain 10–128 characters");
  }
  return value;
}
function challengeId(value: unknown): string {
  if (typeof value !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Challenge is invalid");
  }
  return value.toLowerCase();
}
function bearer(authorization: unknown): string {
  const match = typeof authorization === "string" ? /^Bearer ([A-Za-z0-9_-]{43})$/i.exec(authorization) : null;
  if (!match) throw new UnauthorizedException("Authentication is required");
  return match[1];
}
function digest(value: string): string { return createHash("sha256").update(value).digest("hex"); }
function phone(value: unknown): string {
  const selected = phoneNumber(value);
  if (!selected) throw new BadRequestException("Phone number must be in international form, such as +8801712345678");
  return selected;
}
function authAccount(account: Account): AuthAccount {
  return { accountId: account._id, username: account.username, displayName: account.displayName,
    hasPassword: Boolean(account.passwordHash), ...(account.phone ? { phone: account.phone } : {}) };
}
function duplicateKey(error: unknown): { phone: boolean } | null {
  if (typeof error !== "object" || error === null || !("code" in error) || error.code !== 11000) return null;
  const pattern = "keyPattern" in error && typeof error.keyPattern === "object" && error.keyPattern !== null ? error.keyPattern : {};
  return { phone: "phone" in pattern };
}
const absentPasswordHash = "scrypt-v1:00000000000000000000000000000000:" + "0".repeat(128);
function otpCode(value: unknown): string {
  if (typeof value !== "string" || !/^\d{6}$/.test(value)) throw new BadRequestException("OTP must have six digits");
  return value;
}
function validCycle(value: LifecycleCycle): { requestedAt: Date; recoveryUntil: Date } {
  const requestedAt = new Date(value.requestedAt), recoveryUntil = new Date(value.recoveryUntil);
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value.accountId) ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value.cycleId) ||
      !Number.isFinite(requestedAt.getTime()) || !Number.isFinite(recoveryUntil.getTime()) ||
      recoveryUntil.getTime() - requestedAt.getTime() !== 720 * 60 * 60 * 1000) {
    throw new BadRequestException("Recovery cycle is invalid");
  }
  return { requestedAt, recoveryUntil };
}
async function hashPassword(value: string): Promise<string> {
  const salt = randomBytes(16).toString("hex");
  const key = await scrypt(value, Buffer.from(salt, "hex"), 64) as Buffer;
  return `scrypt-v1:${salt}:${key.toString("hex")}`;
}
async function matchesPassword(value: string, stored: string): Promise<boolean> {
  const parts = stored.split(":");
  if (parts.length !== 3 || parts[0] !== "scrypt-v1" || !/^[0-9a-f]{32}$/.test(parts[1]) || !/^[0-9a-f]{128}$/.test(parts[2])) return false;
  const actual = await scrypt(value, Buffer.from(parts[1], "hex"), 64) as Buffer;
  return timingSafeEqual(actual, Buffer.from(parts[2], "hex"));
}

@Injectable()
export class DevelopmentIdentityService implements OnApplicationShutdown {
  private connection: Promise<{ client: MongoClient; db: Db }> | null = null;
  private readonly sender: PhoneCodeSender;

  constructor(@Optional() @Inject(PHONE_CODE_SENDER) sender?: PhoneCodeSender) {
    this.sender = sender ?? new DevelopmentPhoneCodeSender();
  }

  private async db(): Promise<Db> {
    const selected = config();
    this.connection ??= (async () => {
      const client = new MongoClient(selected.uri, { serverSelectionTimeoutMS: 2500, socketTimeoutMS: 3000, maxPoolSize: 10 });
      try {
        await client.connect();
        const db = client.db(selected.database);
        // A TTL index on a field in an account document deletes the entire account
        // when its OTP challenge expires. Remove the index created by older builds.
        try { await db.collection<Account>("accounts").dropIndex("pending.expiresAt_1"); }
        catch (error) {
          // A brand-new database has no accounts collection (26); an existing
          // collection without the legacy index returns IndexNotFound (27).
          if (!(typeof error === "object" && error !== null && "code" in error &&
            (error.code === 26 || error.code === 27))) throw error;
        }
        await Promise.all([
          db.collection<Account>("accounts").createIndex({ username: 1 }, { unique: true }),
          // One account per phone number; accounts without a phone are left out of the index.
          db.collection<Account>("accounts").createIndex({ phone: 1 },
            { unique: true, partialFilterExpression: { phone: { $type: "string" } } }),
          // Phone challenges live in their own collection, so expiring one never touches an account.
          db.collection<PhoneChallenge>("phone_challenges").createIndex({ expiresAt: 1 }, { expireAfterSeconds: 0 }),
          db.collection<Session>("sessions").createIndex({ tokenHash: 1 }, { unique: true }),
          db.collection<Session>("sessions").createIndex({ expiresAt: 1 }, { expireAfterSeconds: 0 }),
          db.collection<RateBucket>("auth_rate_buckets").createIndex({ expiresAt: 1 }, { expireAfterSeconds: 0 }),
        ]);
        return { client, db };
      } catch (error) { await client.close().catch(() => undefined); throw error; }
    })().catch((error) => { this.connection = null; throw error; });
    try { return (await this.connection).db; }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
  }

  async onApplicationShutdown() { const connection = this.connection; this.connection = null;
    if (connection) await connection.then(({ client }) => client.close()).catch(() => undefined); }

  private async consumeRateBucket(db: Db, kind: keyof typeof rateLimits, value: string): Promise<void> {
    const now = new Date();
    const { windowMs, limit } = rateLimits[kind];
    const expiresAt = new Date(now.getTime() + windowMs);
    let bucket: RateBucket | null;
    try {
      bucket = await db.collection<RateBucket>("auth_rate_buckets").findOneAndUpdate(
        { _id: digest(`${kind}:${value}`) },
        [{ $set: {
          count: { $cond: [{ $gt: ["$expiresAt", now] }, { $add: [{ $ifNull: ["$count", 0] }, 1] }, 1] },
          expiresAt: { $cond: [{ $gt: ["$expiresAt", now] }, "$expiresAt", expiresAt] },
        } }], { upsert: true, returnDocument: "after" });
    } catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!bucket || !Number.isSafeInteger(bucket.count)) throw new ServiceUnavailableException("Account database is unavailable");
    if (bucket.count > limit) throw new HttpException("Too many authentication attempts", 429);
  }

  private async limitRequest(db: Db, sourceAddress: string, selectedUsername?: string): Promise<void> {
    await this.consumeRateBucket(db, "source", sourceAddress);
    if (selectedUsername) await this.consumeRateBucket(db, "username", selectedUsername);
  }

  /** Limits a request that sends a code to `selectedPhone`. */
  private async limitPhone(db: Db, sourceAddress: string, selectedPhone: string): Promise<void> {
    await this.consumeRateBucket(db, "source", sourceAddress);
    await this.consumeRateBucket(db, "phone-burst", selectedPhone);
    await this.consumeRateBucket(db, "phone", selectedPhone);
  }

  private async sendCode(selectedPhone: string): Promise<string> {
    let sent: { reference: string };
    try { sent = await this.sender.send(selectedPhone); }
    catch { throw new ServiceUnavailableException("Phone codes are unavailable"); }
    if (typeof sent?.reference !== "string" || sent.reference.length < 1 || sent.reference.length > 200) {
      throw new ServiceUnavailableException("Phone codes are unavailable");
    }
    return sent.reference;
  }

  private async codeMatches(reference: string, selectedPhone: string, code: string): Promise<boolean> {
    try { return await this.sender.check(reference, selectedPhone, code) === true; }
    catch { throw new ServiceUnavailableException("Phone codes are unavailable"); }
  }

  /** Checks a code against an account's pending challenge: the phone sender's for a code sent to the phone, otherwise
   * the development test OTP. */
  private async pendingCodeMatches(account: Account, code: string): Promise<boolean> {
    const reference = account.pending?.reference;
    if (!reference) return code === testOtp;
    if (!account.phone) return false;
    return this.codeMatches(reference, account.phone, code);
  }

  private async createSession(db: Db, accountId: string): Promise<string> {
    const accessToken = randomBytes(32).toString("base64url");
    const session: Session = { _id: randomUUID(), accountId,
      tokenHash: digest(accessToken), createdAt: new Date(), expiresAt: new Date(Date.now() + sessionLifetimeMs) };
    try { await db.collection<Session>("sessions").insertOne(session); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    return accessToken;
  }

  // ---- Phone sign-in and sign-up ----

  /** Sends a code to a phone number. The answer is the same whether or not the number has an account. */
  async startPhoneSignIn(input: { phone: unknown }, sourceAddress = "internal"): Promise<{ challengeId: string }> {
    config();
    const selectedPhone = phone(input.phone);
    const db = await this.db();
    await this.limitPhone(db, sourceAddress, selectedPhone);
    const reference = await this.sendCode(selectedPhone);
    const now = new Date();
    const challenge: PhoneChallenge = { _id: randomUUID(), purpose: "signin", phone: selectedPhone, reference, attempts: 0,
      createdAt: now, expiresAt: new Date(now.getTime() + challengeLifetimeMs) };
    try { await db.collection<PhoneChallenge>("phone_challenges").insertOne(challenge); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    return { challengeId: challenge._id };
  }

  /** Checks the code. A number with an account signs in; a new number is kept verified so the rider can pick a name and
   * username with registerWithPhone. A deactivated account's number is refused with 409: it can be recovered instead. */
  async verifyPhoneSignIn(input: { challengeId: unknown; code: unknown }, sourceAddress = "internal"): Promise<PhoneSignIn> {
    config();
    const selectedId = challengeId(input.challengeId), code = otpCode(input.code);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress);
    const challenges = db.collection<PhoneChallenge>("phone_challenges");
    const open = () => ({ _id: selectedId, purpose: "signin" as const, verifiedAt: { $exists: false },
      expiresAt: { $gt: new Date() }, attempts: { $lt: 5 } });
    let challenge: PhoneChallenge | null;
    try { challenge = await challenges.findOne(open()); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!challenge) throw new UnauthorizedException("OTP is invalid or expired");
    if (!await this.codeMatches(challenge.reference, challenge.phone, code)) {
      try { await challenges.updateOne(open(), { $inc: { attempts: 1 } }); }
      catch { throw new ServiceUnavailableException("Account database is unavailable"); }
      throw new UnauthorizedException("OTP is invalid or expired");
    }
    let account: Account | null;
    try {
      // Only one request can turn a right code into a verified challenge.
      const verified = await challenges.findOneAndUpdate(open(),
        { $set: { verifiedAt: new Date(), expiresAt: new Date(Date.now() + phoneSignUpLifetimeMs) } });
      if (!verified) throw new UnauthorizedException("OTP is invalid or expired");
      account = await db.collection<Account>("accounts").findOne({ phone: challenge.phone });
      if (account) await challenges.deleteOne({ _id: selectedId });
    } catch (error) { if (error instanceof UnauthorizedException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!account) return { status: "newAccount" };
    if (!account.active || !account.verified) throw new ConflictException("This phone number belongs to a deactivated account");
    const accessToken = await this.createSession(db, account._id);
    return { status: "signedIn", accessToken, account: authAccount(account) };
  }

  /** Creates an account for a phone number whose code was right, with no password, and signs it in. */
  async registerWithPhone(input: { challengeId: unknown; username: unknown; displayName: unknown },
    sourceAddress = "internal"): Promise<{ accessToken: string; account: AuthAccount }> {
    config();
    const selectedId = challengeId(input.challengeId);
    const selectedUsername = username(input.username), selectedName = displayName(input.displayName);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress);
    const challenges = db.collection<PhoneChallenge>("phone_challenges");
    let challenge: PhoneChallenge | null;
    try { challenge = await challenges.findOne({ _id: selectedId, purpose: "signin", verifiedAt: { $exists: true },
      expiresAt: { $gt: new Date() } }); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!challenge) throw new UnauthorizedException("Phone verification is invalid or expired");
    const account: Account = { _id: randomUUID(), username: selectedUsername, displayName: selectedName,
      phone: challenge.phone, verified: true, active: true, createdAt: new Date() };
    try { await db.collection<Account>("accounts").insertOne(account); }
    catch (error) {
      const duplicate = duplicateKey(error);
      if (duplicate?.phone) throw new ConflictException("Phone number is already in use");
      // A taken username leaves the challenge open, so the rider can pick another one.
      if (duplicate) throw new ConflictException("Username is unavailable");
      throw new ServiceUnavailableException("Account database is unavailable");
    }
    try { await challenges.deleteOne({ _id: selectedId }); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    return { accessToken: await this.createSession(db, account._id), account: authAccount(account) };
  }

  /** Sends a code to a phone number the signed-in rider wants to add, or to change theirs to. */
  async startPhoneLink(authorization: unknown, input: { phone: unknown }, sourceAddress = "internal"): Promise<{ challengeId: string }> {
    config();
    const selectedPhone = phone(input.phone);
    const { account, session } = await this.session(authorization);
    const db = await this.db();
    await this.limitPhone(db, sourceAddress, selectedPhone);
    const reference = await this.sendCode(selectedPhone);
    const now = new Date();
    const challenge: PhoneChallenge = { _id: randomUUID(), purpose: "link", phone: selectedPhone, reference, attempts: 0,
      createdAt: now, expiresAt: new Date(now.getTime() + challengeLifetimeMs), accountId: account._id, sessionId: session._id };
    try { await db.collection<PhoneChallenge>("phone_challenges").insertOne(challenge); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    return { challengeId: challenge._id };
  }

  /** Puts the phone number on the account once its code is right. 409 when another account has the number. */
  async confirmPhoneLink(authorization: unknown, input: { challengeId: unknown; code: unknown },
    sourceAddress = "internal"): Promise<AuthAccount> {
    config();
    const selectedId = challengeId(input.challengeId), code = otpCode(input.code);
    const { account, session } = await this.session(authorization);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress);
    const challenges = db.collection<PhoneChallenge>("phone_challenges");
    const open = () => ({ _id: selectedId, purpose: "link" as const, accountId: account._id, sessionId: session._id,
      expiresAt: { $gt: new Date() }, attempts: { $lt: 5 } });
    let challenge: PhoneChallenge | null;
    try { challenge = await challenges.findOne(open()); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!challenge) throw new UnauthorizedException("OTP is invalid or expired");
    if (!await this.codeMatches(challenge.reference, challenge.phone, code)) {
      try { await challenges.updateOne(open(), { $inc: { attempts: 1 } }); }
      catch { throw new ServiceUnavailableException("Account database is unavailable"); }
      throw new UnauthorizedException("OTP is invalid or expired");
    }
    let updated: Account | null;
    try {
      if (!await challenges.findOneAndDelete(open())) throw new UnauthorizedException("OTP is invalid or expired");
      updated = await db.collection<Account>("accounts").findOneAndUpdate({ _id: account._id, active: true, verified: true },
        { $set: { phone: challenge.phone } }, { returnDocument: "after" });
    } catch (error) {
      if (error instanceof UnauthorizedException) throw error;
      if (duplicateKey(error)?.phone) throw new ConflictException("Phone number is already in use");
      throw new ServiceUnavailableException("Account database is unavailable");
    }
    if (!updated) throw new UnauthorizedException("Authentication is required");
    return authAccount(updated);
  }

  async register(input: { username: unknown; displayName: unknown; password: unknown }, sourceAddress = "internal"): Promise<{ challengeId: string }> {
    config();
    const selectedUsername = username(input.username), selectedName = displayName(input.displayName);
    const selectedPassword = password(input.password);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress);
    const account: Account = { _id: randomUUID(), username: selectedUsername, displayName: selectedName,
      passwordHash: await hashPassword(selectedPassword), verified: false, active: true, createdAt: new Date(),
      pending: { challengeId: randomUUID(), purpose: "register", expiresAt: new Date(Date.now() + challengeLifetimeMs), attempts: 0 } };
    try { await db.collection<Account>("accounts").insertOne(account); }
    catch (error) { if (typeof error === "object" && error !== null && "code" in error && error.code === 11000) {
      // A registration challenge can expire without discarding the account. The
      // original password lets its owner restart it after the expiry window.
      let existing: Account | null;
      try { existing = await db.collection<Account>("accounts").findOne({ username: selectedUsername }); }
      catch { throw new ServiceUnavailableException("Account database is unavailable"); }
      if (!existing || existing.verified || !existing.active || !existing.pending ||
          existing.pending.purpose !== "register" || existing.pending.expiresAt > new Date() ||
          !existing.passwordHash || !(await matchesPassword(selectedPassword, existing.passwordHash))) {
        throw new ConflictException("Username is unavailable");
      }
      const pending: Pending = { challengeId: randomUUID(), purpose: "register",
        expiresAt: new Date(Date.now() + challengeLifetimeMs), attempts: 0 };
      try {
        const restarted = await db.collection<Account>("accounts").findOneAndUpdate({ _id: existing._id,
          verified: false, active: true, "pending.purpose": "register", "pending.expiresAt": { $lte: new Date() } },
        { $set: { pending, displayName: selectedName } }, { returnDocument: "after" });
        if (!restarted) throw new ConflictException("Username is unavailable");
      } catch (updateError) {
        if (updateError instanceof ConflictException) throw updateError;
        throw new ServiceUnavailableException("Account database is unavailable");
      }
      return { challengeId: pending.challengeId };
    }
      if (error instanceof ServiceUnavailableException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
    return { challengeId: account.pending!.challengeId };
  }

  async login(input: { username: unknown; password: unknown }, sourceAddress = "internal"): Promise<{ challengeId: string }> {
    const selectedUsername = username(input.username), selectedPassword = password(input.password);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress, selectedUsername);
    let account: Account | null;
    try { account = await db.collection<Account>("accounts").findOne({ username: selectedUsername, verified: true, active: true }); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    // An account made with a phone number has no password, so it can only sign in by phone.
    const valid = await matchesPassword(selectedPassword, account?.passwordHash ?? absentPasswordHash);
    if (!account?.passwordHash || !valid) throw new UnauthorizedException("Login details are invalid");
    const pending: Pending = { challengeId: randomUUID(), purpose: "login",
      expiresAt: new Date(Date.now() + challengeLifetimeMs), attempts: 0 };
    try { const result = await db.collection<Account>("accounts").updateOne({ _id: account._id, active: true }, { $set: { pending } });
      if (!result.matchedCount) throw new UnauthorizedException("Login details are invalid"); }
    catch (error) { if (error instanceof UnauthorizedException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
    return { challengeId: pending.challengeId };
  }

  async verifyOtp(input: { challengeId: unknown; code: unknown }, sourceAddress = "internal"): Promise<{ accessToken: string; account: AuthAccount }> {
    const selectedId = challengeId(input.challengeId);
    if (typeof input.code !== "string" || !/^\d{6}$/.test(input.code)) throw new BadRequestException("OTP must have six digits");
    const db = await this.db(); const accounts = db.collection<Account>("accounts");
    await this.limitRequest(db, sourceAddress);
    if (input.code !== testOtp) {
      try { await accounts.updateOne({ "pending.challengeId": selectedId, "pending.purpose": { $in: ["register", "login"] },
        "pending.expiresAt": { $gt: new Date() },
        "pending.attempts": { $lt: 5 } }, { $inc: { "pending.attempts": 1 } }); }
      catch { throw new ServiceUnavailableException("Account database is unavailable"); }
      throw new UnauthorizedException("OTP is invalid or expired");
    }
    let account: Account | null;
    try { account = await accounts.findOneAndUpdate({ "pending.challengeId": selectedId,
      "pending.purpose": { $in: ["register", "login"] },
      "pending.expiresAt": { $gt: new Date() }, "pending.attempts": { $lt: 5 }, active: true },
    { $unset: { pending: "" }, $set: { verified: true } }, { returnDocument: "after" }); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!account) throw new UnauthorizedException("OTP is invalid or expired");
    return { accessToken: await this.createSession(db, account._id), account: authAccount(account) };
  }

  private async session(authorization: unknown): Promise<{ account: Account; session: Session }> {
    config();
    const token = bearer(authorization);
    const db = await this.db();
    let session: Session | null, account: Account | null;
    try {
      session = await db.collection<Session>("sessions").findOne({ tokenHash: digest(token),
        expiresAt: { $gt: new Date() }, revokedAt: { $exists: false } });
      account = session ? await db.collection<Account>("accounts").findOne({ _id: session.accountId, verified: true, active: true }) : null;
    } catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!session || !account) throw new UnauthorizedException("Authentication is required");
    return { account, session };
  }

  async current(authorization: unknown): Promise<AuthAccount> {
    const { account } = await this.session(authorization);
    return authAccount(account);
  }
  async logout(authorization: unknown): Promise<void> {
    const { session } = await this.session(authorization);
    try { await (await this.db()).collection<Session>("sessions").updateOne({ _id: session._id }, { $set: { revokedAt: new Date() } }); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
  }
  async verifyBearer(authorization: unknown): Promise<VerifiedExternalIdentity> {
    const { account, session } = await this.session(authorization);
    return Object.freeze({ provider: "groupify", issuer: "mongodb-local", subject: account._id, sessionId: session._id });
  }

  /** Internal proof half of the development lifecycle. No public route calls this yet. */
  async startDeactivationChallenge(authorization: unknown, suppliedPassword: unknown, sourceAddress = "internal") {
    return this.startAccountClosureChallenge(authorization, suppliedPassword, "deactivate", sourceAddress);
  }

  async startDeletionChallenge(authorization: unknown, suppliedPassword: unknown, sourceAddress = "internal") {
    return this.startAccountClosureChallenge(authorization, suppliedPassword, "delete", sourceAddress);
  }

  /** An account with a password proves itself with the password and then the test OTP. An account made with a phone
   * number has no password: it passes no password, and the code goes to its phone. */
  private async startAccountClosureChallenge(authorization: unknown, suppliedPassword: unknown,
    purpose: "deactivate" | "delete", sourceAddress: string) {
    const selectedPassword = suppliedPassword === undefined ? undefined : password(suppliedPassword);
    const { account, session } = await this.session(authorization);
    const db = await this.db();
    let reference: string | undefined;
    if (account.passwordHash) {
      if (selectedPassword === undefined) throw new BadRequestException("Password is required");
      await this.limitRequest(db, sourceAddress, account.username);
      if (!(await matchesPassword(selectedPassword, account.passwordHash))) {
        throw new UnauthorizedException("Account proof is invalid");
      }
    } else {
      if (selectedPassword !== undefined || !account.phone) throw new UnauthorizedException("Account proof is invalid");
      await this.limitPhone(db, sourceAddress, account.phone);
      reference = await this.sendCode(account.phone);
    }
    const pending: Pending = { challengeId: randomUUID(), purpose, sessionId: session._id,
      expiresAt: new Date(Date.now() + challengeLifetimeMs), attempts: 0, ...(reference ? { reference } : {}) };
    try {
      const updated = await db.collection<Account>("accounts").updateOne({ _id: account._id, active: true }, { $set: { pending } });
      if (!updated.matchedCount) throw new UnauthorizedException("Account proof is invalid");
    } catch (error) { if (error instanceof UnauthorizedException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
    return { challengeId: pending.challengeId };
  }

  async checkDeactivationChallenge(authorization: unknown, suppliedId: unknown, suppliedCode: unknown,
    sourceAddress = "internal"): Promise<LifecycleProof> {
    return this.checkAccountClosureChallenge(authorization, suppliedId, suppliedCode, "deactivate", sourceAddress);
  }

  async checkDeletionChallenge(authorization: unknown, suppliedId: unknown, suppliedCode: unknown,
    sourceAddress = "internal"): Promise<LifecycleProof> {
    return this.checkAccountClosureChallenge(authorization, suppliedId, suppliedCode, "delete", sourceAddress);
  }

  private async checkAccountClosureChallenge(authorization: unknown, suppliedId: unknown, suppliedCode: unknown,
    purpose: "deactivate" | "delete", sourceAddress: string): Promise<LifecycleProof> {
    const selectedId = challengeId(suppliedId), code = otpCode(suppliedCode);
    const { account, session } = await this.session(authorization);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress);
    const filter = { _id: account._id, active: true, "pending.challengeId": selectedId,
      "pending.purpose": purpose, "pending.sessionId": session._id,
      "pending.expiresAt": { $gt: new Date() }, "pending.attempts": { $lt: 5 } };
    if (account.pending?.challengeId !== selectedId || !await this.pendingCodeMatches(account, code)) {
      try { await db.collection<Account>("accounts").updateOne(filter, { $inc: { "pending.attempts": 1 } }); }
      catch { throw new ServiceUnavailableException("Account database is unavailable"); }
      throw new UnauthorizedException("Account proof is invalid");
    }
    try { if (!await db.collection<Account>("accounts").findOne(filter)) throw new UnauthorizedException("Account proof is invalid"); }
    catch (error) { if (error instanceof UnauthorizedException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
    return Object.freeze({ provider: "groupify", issuer: "mongodb-local", subject: account._id,
      challengeId: selectedId, purpose, sessionId: session._id });
  }

  async finishDeactivation(proof: LifecycleProof, cycle: LifecycleCycle): Promise<void> {
    if (!["deactivate", "delete"].includes(proof.purpose) || !proof.sessionId) {
      throw new BadRequestException("Account proof is invalid");
    }
    const dates = validCycle(cycle), db = await this.db();
    try {
      const accounts = db.collection<Account>("accounts");
      if (await accounts.findOne({ _id: proof.subject, active: false, deletionCycleId: cycle.cycleId })) return;
      const eligible = () => ({ _id: proof.subject, active: true,
        "pending.challengeId": proof.challengeId, "pending.purpose": proof.purpose,
        "pending.sessionId": proof.sessionId, "pending.expiresAt": { $gt: new Date() },
        "pending.attempts": { $lt: 5 } });
      if (!await accounts.findOne(eligible())) throw new UnauthorizedException("Account proof is invalid");
      // Revoke before disabling the account so no operation after the state
      // transition can fail and strand an inaccessible retry challenge.
      await db.collection<Session>("sessions").updateMany({ accountId: proof.subject, revokedAt: { $exists: false } },
        { $set: { revokedAt: new Date() } });
      const updated = await accounts.findOneAndUpdate(eligible(),
      { $set: { active: false, deletionCycleId: cycle.cycleId,
        deletionRequestedAt: dates.requestedAt, recoveryUntil: dates.recoveryUntil },
        $unset: { pending: "", recoveryCompletedCycleId: "", recoveryClosedCycleId: "" } }, { returnDocument: "after" });
      if (!updated && !await accounts.findOne({ _id: proof.subject, active: false, deletionCycleId: cycle.cycleId })) {
        throw new UnauthorizedException("Account proof is invalid");
      }
    } catch (error) { if (error instanceof UnauthorizedException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
  }

  /** Internal replay of a PostgreSQL-accepted deactivation. The caller holds
   * the matching SQL row lock; no fresh OTP is needed after that acceptance. */
  async completeAcceptedDeactivation(subject: string, cycle: LifecycleCycle): Promise<void> {
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(subject)) {
      throw new BadRequestException("Deactivation identity is invalid");
    }
    const dates = validCycle(cycle), db = await this.db();
    try {
      const accounts = db.collection<Account>("accounts");
      if (await accounts.findOne({ _id: subject, active: false, deletionCycleId: cycle.cycleId })) return;
      await db.collection<Session>("sessions").updateMany({ accountId: subject, revokedAt: { $exists: false } },
        { $set: { revokedAt: new Date() } });
      const updated = await accounts.findOneAndUpdate({ _id: subject, active: true, verified: true },
        { $set: { active: false, deletionCycleId: cycle.cycleId,
          deletionRequestedAt: dates.requestedAt, recoveryUntil: dates.recoveryUntil },
          $unset: { pending: "", recoveryCompletedCycleId: "", recoveryClosedCycleId: "" } },
        { returnDocument: "after" });
      if (!updated && !await accounts.findOne({ _id: subject, active: false, deletionCycleId: cycle.cycleId })) {
        throw new ConflictException("Deactivation is unavailable");
      }
    } catch (error) { if (error instanceof ConflictException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
  }

  async startRecoveryChallenge(input: { username: unknown; password: unknown }, sourceAddress = "internal") {
    const selectedUsername = username(input.username), selectedPassword = password(input.password);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress, selectedUsername);
    let account: Account | null;
    try { account = await db.collection<Account>("accounts").findOne({ username: selectedUsername,
      verified: true, active: false, recoveryClosedCycleId: { $exists: false },
      recoveryUntil: { $gt: new Date() } }); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    const valid = await matchesPassword(selectedPassword, account?.passwordHash ?? absentPasswordHash);
    if (!account?.passwordHash || !account.deletionCycleId || !valid) throw new UnauthorizedException("Account proof is invalid");
    const pending: Pending = { challengeId: randomUUID(), purpose: "recover", cycleId: account.deletionCycleId,
      expiresAt: new Date(Date.now() + challengeLifetimeMs), attempts: 0 };
    try {
      const updated = await db.collection<Account>("accounts").updateOne({ _id: account._id, active: false,
        deletionCycleId: account.deletionCycleId, recoveryClosedCycleId: { $exists: false },
        recoveryUntil: { $gt: new Date() } }, { $set: { pending } });
      if (!updated.matchedCount) throw new UnauthorizedException("Account proof is invalid");
    } catch (error) { if (error instanceof UnauthorizedException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
    return { challengeId: pending.challengeId };
  }

  /** Starts recovery of a deactivated account by its phone number; the code goes to that phone. The answer is the same
   * challenge shape when no recoverable account has the number, and then nothing is sent. */
  async startPhoneRecoveryChallenge(input: { phone: unknown }, sourceAddress = "internal"): Promise<{ challengeId: string }> {
    config();
    const selectedPhone = phone(input.phone);
    const db = await this.db();
    await this.limitPhone(db, sourceAddress, selectedPhone);
    const recoverable = () => ({ phone: selectedPhone, verified: true, active: false, deletionCycleId: { $exists: true },
      recoveryClosedCycleId: { $exists: false }, recoveryUntil: { $gt: new Date() } });
    let account: Account | null;
    try { account = await db.collection<Account>("accounts").findOne(recoverable()); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!account?.deletionCycleId) return { challengeId: randomUUID() };
    const reference = await this.sendCode(selectedPhone);
    const pending: Pending = { challengeId: randomUUID(), purpose: "recover", cycleId: account.deletionCycleId, reference,
      expiresAt: new Date(Date.now() + challengeLifetimeMs), attempts: 0 };
    try { await db.collection<Account>("accounts").updateOne({ ...recoverable(), _id: account._id,
      deletionCycleId: account.deletionCycleId }, { $set: { pending } }); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    return { challengeId: pending.challengeId };
  }

  async checkRecoveryChallenge(suppliedId: unknown, suppliedCode: unknown,
    sourceAddress = "internal"): Promise<LifecycleProof> {
    const selectedId = challengeId(suppliedId), code = otpCode(suppliedCode);
    const db = await this.db();
    await this.limitRequest(db, sourceAddress);
    const filter = { active: false, verified: true, "pending.challengeId": selectedId,
      "pending.purpose": "recover", "pending.expiresAt": { $gt: new Date() },
      "pending.attempts": { $lt: 5 }, recoveryUntil: { $gt: new Date() } };
    let account: Account | null;
    try { account = await db.collection<Account>("accounts").findOne(filter); }
    catch { throw new ServiceUnavailableException("Account database is unavailable"); }
    if (!account) throw new UnauthorizedException("Account proof is invalid");
    if (!await this.pendingCodeMatches(account, code)) {
      try { await db.collection<Account>("accounts").updateOne(filter, { $inc: { "pending.attempts": 1 } }); }
      catch { throw new ServiceUnavailableException("Account database is unavailable"); }
      throw new UnauthorizedException("Account proof is invalid");
    }
    if (!account.deletionCycleId || account.pending?.cycleId !== account.deletionCycleId) {
      throw new UnauthorizedException("Account proof is invalid");
    }
    return Object.freeze({ provider: "groupify", issuer: "mongodb-local", subject: account._id,
      challengeId: selectedId, purpose: "recover", cycleId: account.deletionCycleId });
  }

  async finishRecovery(proof: LifecycleProof): Promise<AuthAccount> {
    if (proof.purpose !== "recover" || !proof.cycleId) throw new BadRequestException("Account proof is invalid");
    const db = await this.db();
    try {
      const accounts = db.collection<Account>("accounts");
      const eligible = () => ({ _id: proof.subject, active: false, verified: true, deletionCycleId: proof.cycleId,
        "pending.challengeId": proof.challengeId, "pending.purpose": "recover",
        "pending.cycleId": proof.cycleId, "pending.expiresAt": { $gt: new Date() },
        "pending.attempts": { $lt: 5 }, recoveryUntil: { $gt: new Date() } });
      if (!await accounts.findOne(eligible())) throw new UnauthorizedException("Account proof is invalid");
      await db.collection<Session>("sessions").updateMany({ accountId: proof.subject, revokedAt: { $exists: false } },
        { $set: { revokedAt: new Date() } });
      const account = await accounts.findOneAndUpdate(eligible(),
      { $set: { active: true, recoveryCompletedCycleId: proof.cycleId },
        $unset: { pending: "", deletionCycleId: "", deletionRequestedAt: "", recoveryUntil: "", recoveryClosedCycleId: "" } },
      { returnDocument: "after" });
      if (!account) throw new UnauthorizedException("Account proof is invalid");
      return authAccount(account);
    } catch (error) { if (error instanceof UnauthorizedException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
  }

  /** An atomic fence for an expired PostgreSQL recovery. A concurrent Mongo
   * activation either wins and leaves its completion marker, or loses because
   * this update consumed the pending challenge. The SQL row stays locked by
   * the caller until it commits the matching outcome. */
  async closeExpiredRecovery(subject: string, cycleId: string): Promise<"completed" | "closed"> {
    if (!/^[0-9a-f-]{36}$/i.test(subject) || !/^[0-9a-f-]{36}$/i.test(cycleId)) {
      throw new BadRequestException("Recovery cycle is invalid");
    }
    const db = await this.db();
    try {
      const accounts = db.collection<Account>("accounts");
      const closed = await accounts.findOneAndUpdate({ _id: subject, active: false,
        deletionCycleId: cycleId, recoveryUntil: { $lte: new Date() } },
      { $set: { recoveryClosedCycleId: cycleId }, $unset: { pending: "" } }, { returnDocument: "after" });
      if (closed) return "closed";
      const completed = await accounts.findOne({ _id: subject, active: true, recoveryCompletedCycleId: cycleId });
      if (completed) return "completed";
      throw new ConflictException("Recovery settlement is unavailable");
    } catch (error) { if (error instanceof ConflictException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable"); }
  }

  /** Only the due, SQL-locked erasure worker may call this. Mongo deletion is
   * retryable: a later call also removes sessions if the account is absent. */
  async eraseAcceptedAccount(subject: string, cycleId: string): Promise<void> {
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(subject) ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(cycleId)) {
      throw new BadRequestException("Erasure cycle is invalid");
    }
    const db = await this.db();
    try {
      const accounts = db.collection<Account>("accounts");
      const removed = await accounts.findOneAndDelete({ _id: subject, active: false, deletionCycleId: cycleId });
      if (!removed && await accounts.findOne({ _id: subject })) throw new ConflictException("Erasure cycle is unavailable");
      await db.collection<Session>("sessions").deleteMany({ accountId: subject });
      if (removed) await db.collection<RateBucket>("auth_rate_buckets")
        .deleteOne({ _id: digest(`username:${removed.username}`) });
      if (removed?.phone) {
        await db.collection<RateBucket>("auth_rate_buckets").deleteMany({ _id: { $in: [
          digest(`phone:${removed.phone}`), digest(`phone-burst:${removed.phone}`)] } });
        await db.collection<PhoneChallenge>("phone_challenges").deleteMany({ phone: removed.phone });
      }
    } catch (error) {
      if (error instanceof ConflictException) throw error;
      throw new ServiceUnavailableException("Account database is unavailable");
    }
  }
}
