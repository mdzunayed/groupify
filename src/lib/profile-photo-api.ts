import { apiBaseUrl } from "./api-base-url";
import { ProfileApiError } from "./profile-api";

const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const maxInputBytes = 3_000_000;
const maxOutputBytes = 1_500_000;

function fail(kind: ConstructorParameters<typeof ProfileApiError>[0]): never { throw new ProfileApiError(kind); }

function decodeBase64(value: string): Uint8Array {
  if (!value || value.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) return fail("invalid");
  const count = value.length / 4 * 3 - (value.endsWith("==") ? 2 : value.endsWith("=") ? 1 : 0);
  if (count > maxInputBytes) return fail("invalid");
  const output = new Uint8Array(count);
  let offset = 0;
  for (let index = 0; index < value.length; index += 4) {
    const bits = (alphabet.indexOf(value[index]) << 18) | (alphabet.indexOf(value[index + 1]) << 12) |
      ((value[index + 2] === "=" ? 0 : alphabet.indexOf(value[index + 2])) << 6) |
      (value[index + 3] === "=" ? 0 : alphabet.indexOf(value[index + 3]));
    output[offset++] = (bits >> 16) & 255;
    if (offset < count) output[offset++] = (bits >> 8) & 255;
    if (offset < count) output[offset++] = bits & 255;
  }
  return output;
}

function encodeBase64(value: Uint8Array): string {
  let output = "";
  for (let index = 0; index < value.length; index += 3) {
    const bits = (value[index] << 16) | ((value[index + 1] ?? 0) << 8) | (value[index + 2] ?? 0);
    output += alphabet[(bits >> 18) & 63] + alphabet[(bits >> 12) & 63] +
      (index + 1 < value.length ? alphabet[(bits >> 6) & 63] : "=") +
      (index + 2 < value.length ? alphabet[bits & 63] : "=");
  }
  return output;
}

type Options = { baseUrl: string | undefined; getToken: () => Promise<string | null>;
  allowLocalHttp?: boolean; fetcher?: typeof fetch };

export function createProfilePhotoApi(options: Options) {
  const base = apiBaseUrl(options.baseUrl, options.allowLocalHttp);
  if (!base) return fail("configuration");
  const fetcher = options.fetcher ?? fetch;
  async function request(method: "GET" | "PUT" | "DELETE", body?: Blob): Promise<Response> {
    let token: string | null;
    try { token = await options.getToken(); } catch { return fail("authentication"); }
    if (!token || /[^\x21-\x7e]/.test(token)) return fail("authentication");
    let response: Response;
    try {
      response = await fetcher(`${base}/v1/me/profile/photo`, { method, credentials: "omit", redirect: "error",
        headers: { Authorization: `Bearer ${token}`, Accept: method === "GET" ? "image/png" : "application/json",
          "Cache-Control": "no-store", ...(body ? { "Content-Type": "image/jpeg" } : {}) },
        ...(body ? { body } : {}) });
    } catch { return fail("network"); }
    if (response.redirected) return fail("protocol");
    if (response.status === 401) return fail("authentication");
    if (response.status === 403) return fail("forbidden");
    if (response.status === 400 || response.status === 413 || response.status === 415) return fail("invalid");
    if (response.status === 409) return fail("conflict");
    return response;
  }
  return Object.freeze({
    async get(): Promise<string | null> {
      const response = await request("GET");
      if (response.status === 404) return null;
      if (response.status !== 200 || response.headers.get("content-type")?.split(";")[0] !== "image/png" ||
          response.headers.get("cache-control") !== "no-store") return fail("protocol");
      const statedLength = Number(response.headers.get("content-length"));
      if (statedLength > maxOutputBytes) return fail("protocol");
      const bytes = new Uint8Array(await response.arrayBuffer());
      if (!bytes.length || bytes.length > maxOutputBytes) return fail("protocol");
      return `data:image/png;base64,${encodeBase64(bytes)}`;
    },
    async put(base64Jpeg: string): Promise<string> {
      const bytes = decodeBase64(base64Jpeg);
      if (bytes.length < 16 || bytes[0] !== 0xff || bytes[1] !== 0xd8 || bytes[2] !== 0xff) return fail("invalid");
      const payload = new Blob([bytes.buffer as ArrayBuffer], { type: "image/jpeg" });
      const response = await request("PUT", payload);
      if (response.status !== 200 || response.headers.get("content-type")?.split(";")[0] !== "application/json") return fail("unavailable");
      const data = await response.json() as Record<string, unknown>;
      if (data.updated !== true || typeof data.digest !== "string" || !/^[0-9a-f]{64}$/.test(data.digest)) return fail("protocol");
      return this.get().then((uri) => uri ?? fail("protocol"));
    },
    async remove(): Promise<void> {
      const response = await request("DELETE");
      if (response.status !== 204) return fail("unavailable");
    },
  });
}
