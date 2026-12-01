/** Keep bearer-token requests on HTTPS, except for the same PC's development web API. */
export function apiBaseUrl(value: string | undefined, allowLocalWebHttp = false): string | null {
  if (!value?.trim()) return null;
  try {
    const url = new URL(value.trim());
    if (!url.hostname || url.username || url.password || url.search || url.hash) return null;
    const localHttp = allowLocalWebHttp && url.protocol === "http:" &&
      (url.hostname === "127.0.0.1" || url.hostname === "localhost" || url.hostname === "[::1]");
    if (url.protocol !== "https:" && !localHttp) return null;
    return url.toString().replace(/\/+$/, "");
  } catch { return null; }
}

export function allowLocalWebHttp(platform: string): boolean {
  return platform === "web" && process.env.NODE_ENV === "development";
}
