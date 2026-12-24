import { createSign } from "node:crypto";
import { readFileSync } from "node:fs";

/** One notification for one phone. No message text or location ever goes in it (ADR-083). */
export type PushMessage = Readonly<{
  token: string;
  title: string;
  body: string;
  data: Readonly<Record<string, string>>;
  channel: "sos" | "rides" | "chat";
  urgent: boolean;
  collapseKey?: string;
}>;

/** sent: Firebase accepted it. invalid_token: the phone's token no longer works and should be forgotten. */
export type PushResult = "sent" | "invalid_token" | "failed";

type ServiceAccount = { client_email: string; private_key: string; token_uri: string };
type Fetch = typeof fetch;

const scope = "https://www.googleapis.com/auth/firebase.messaging";

function base64url(value: string | Buffer): string {
  return Buffer.from(value).toString("base64url");
}

/**
 * Sends notifications through the Firebase Cloud Messaging HTTP v1 API with a service account (ADR-083). It is configured
 * by GROUPIFY_FCM_PROJECT_ID and GROUPIFY_FCM_SERVICE_ACCOUNT_FILE, the path of the service account's JSON key, which stays
 * on the server and never in the repository or the app. Without both, nothing is sent.
 */
export class FcmSender {
  private account?: ServiceAccount | null;
  private accessToken?: { value: string; expiresAt: number };
  private pendingToken?: Promise<string>;

  constructor(private readonly options: Readonly<{ projectId?: string; serviceAccountFile?: string; fetcher?: Fetch;
    now?: () => number; serviceAccount?: ServiceAccount }> = {}) {}

  static fromEnvironment(): FcmSender {
    return new FcmSender({ projectId: process.env.GROUPIFY_FCM_PROJECT_ID?.trim() || undefined,
      serviceAccountFile: process.env.GROUPIFY_FCM_SERVICE_ACCOUNT_FILE?.trim() || undefined });
  }

  /** Whether a project and a readable service account are configured. */
  get configured(): boolean {
    return Boolean(this.options.projectId && /^[a-z0-9-]{1,64}$/.test(this.options.projectId) && this.serviceAccount());
  }

  async send(message: PushMessage): Promise<PushResult> {
    if (!this.configured) return "failed";
    let bearer: string;
    try {
      bearer = await this.token();
    } catch {
      return "failed";
    }
    const payload = {
      message: {
        token: message.token,
        notification: { title: message.title, body: message.body },
        data: message.data,
        android: {
          priority: message.urgent ? "HIGH" : "NORMAL",
          ...(message.collapseKey ? { collapse_key: message.collapseKey } : {}),
          notification: { channel_id: message.channel, ...(message.collapseKey ? { tag: message.collapseKey } : {}) },
        },
        apns: {
          headers: { "apns-priority": message.urgent ? "10" : "5",
            ...(message.collapseKey ? { "apns-collapse-id": message.collapseKey } : {}) },
          payload: { aps: { sound: "default" } },
        },
      },
    };
    let response: Response;
    try {
      response = await this.fetcher()(`https://fcm.googleapis.com/v1/projects/${this.options.projectId}/messages:send`, {
        method: "POST",
        headers: { Authorization: `Bearer ${bearer}`, "Content-Type": "application/json" },
        body: JSON.stringify(payload),
        signal: AbortSignal.timeout(10_000),
      });
    } catch {
      return "failed";
    }
    if (response.ok) return "sent";
    if (response.status === 401) this.accessToken = undefined;
    const text = await response.text().catch(() => "");
    // Only an answer about the token itself forgets the token; a mistake in the message must not wipe every phone.
    if (response.status === 404 && text.includes("UNREGISTERED")) return "invalid_token";
    if (response.status === 400 && text.includes("message.token")) return "invalid_token";
    return "failed";
  }

  private fetcher(): Fetch {
    return this.options.fetcher ?? fetch;
  }

  private now(): number {
    return (this.options.now ?? Date.now)();
  }

  private serviceAccount(): ServiceAccount | null {
    if (this.account !== undefined) return this.account;
    let candidate: unknown = this.options.serviceAccount;
    if (!candidate && this.options.serviceAccountFile) {
      try {
        candidate = JSON.parse(readFileSync(this.options.serviceAccountFile, "utf8"));
      } catch {
        candidate = null;
      }
    }
    const value = candidate as Partial<ServiceAccount> | null;
    this.account = value && typeof value.client_email === "string" && typeof value.private_key === "string" &&
      typeof value.token_uri === "string" && value.token_uri.startsWith("https://")
      ? { client_email: value.client_email, private_key: value.private_key, token_uri: value.token_uri } : null;
    return this.account;
  }

  /** A Google OAuth access token for the service account, reused until a minute before it expires. */
  private async token(): Promise<string> {
    const cached = this.accessToken;
    if (cached && cached.expiresAt - 60_000 > this.now()) return cached.value;
    this.pendingToken ??= this.exchange().finally(() => { this.pendingToken = undefined; });
    return this.pendingToken;
  }

  private async exchange(): Promise<string> {
    const account = this.serviceAccount();
    if (!account) throw new Error("Push is not configured");
    const issued = Math.floor(this.now() / 1000);
    const header = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
    const claims = base64url(JSON.stringify({ iss: account.client_email, scope, aud: account.token_uri, iat: issued, exp: issued + 3600 }));
    const signer = createSign("RSA-SHA256");
    signer.update(`${header}.${claims}`);
    const assertion = `${header}.${claims}.${base64url(signer.sign(account.private_key))}`;
    const response = await this.fetcher()(account.token_uri, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }).toString(),
      signal: AbortSignal.timeout(10_000),
    });
    if (!response.ok) throw new Error("Push authorization failed");
    const body = await response.json() as { access_token?: unknown; expires_in?: unknown };
    if (typeof body.access_token !== "string") throw new Error("Push authorization failed");
    const seconds = typeof body.expires_in === "number" && body.expires_in > 0 ? body.expires_in : 3600;
    this.accessToken = { value: body.access_token, expiresAt: this.now() + seconds * 1000 };
    return body.access_token;
  }
}
