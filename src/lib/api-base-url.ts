/**
 * Keep bearer-token requests on HTTPS, except for a loopback development API on the same PC.
 * Android development builds reach it through `adb reverse tcp:3000 tcp:3000`, so traffic never leaves the machine.
 */
export function apiBaseUrl(value: string | undefined, allowLocalHttp = false): string | null {
  if (!value?.trim()) return null;
  try {
    const url = new URL(value.trim());
    if (!url.hostname || url.username || url.password || url.search || url.hash) return null;
    const localHttp = allowLocalHttp && url.protocol === "http:" &&
      (url.hostname === "127.0.0.1" || url.hostname === "localhost" || url.hostname === "[::1]");
    if (url.protocol !== "https:" && !localHttp) return null;
    return url.toString().replace(/\/+$/, "");
  } catch { return null; }
}

/** Loopback HTTP is a development-only exception for Expo web and Android development builds. */
export function allowLocalDevHttp(platform: string): boolean {
  return (platform === "web" || platform === "android") && process.env.NODE_ENV === "development";
}
