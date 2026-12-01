import * as SecureStore from "expo-secure-store";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Platform } from "react-native";

import { allowLocalWebHttp, apiBaseUrl } from "./api-base-url";

const storageKey = "groupify_account_session_v1";
type Account = { accountId: string; username: string; displayName: string };
type State = { loaded: boolean; token: string | null; account: Account | null; unavailable: boolean };
type AuthContextValue = {
  isLoaded: boolean; isSignedIn: boolean; sessionUnavailable: boolean; userId: string | null; sessionId: string | null; displayName: string | null;
  getToken: () => Promise<string | null>;
  register: (username: string, displayName: string, password: string) => Promise<string>;
  login: (username: string, password: string) => Promise<string>;
  verify: (challengeId: string, code: string) => Promise<void>;
  startDeactivation: (password: string) => Promise<string>;
  confirmDeactivation: (challengeId: string, code: string) => Promise<string>;
  startRecovery: (username: string, password: string) => Promise<string>;
  confirmRecovery: (challengeId: string, code: string) => Promise<void>;
  signOut: () => Promise<void>;
  retrySession: () => Promise<void>;
};
const AuthContext = createContext<AuthContextValue | null>(null);
const accountShape = (value: unknown): value is Account => {
  if (!value || typeof value !== "object") return false;
  const item = value as Record<string, unknown>;
  return typeof item.accountId === "string" && /^[0-9a-f-]{36}$/.test(item.accountId) &&
    typeof item.username === "string" && typeof item.displayName === "string";
};
class AuthRequestError extends Error { constructor(message: string, readonly status: number) { super(message); } }
function baseUrl() {
  const value = apiBaseUrl(process.env.EXPO_PUBLIC_GROUPIFY_API_URL, allowLocalWebHttp(Platform.OS));
  if (!value) throw new Error("Sign-in service is not configured.");
  return value;
}
async function storedToken() {
  if (Platform.OS === "web") return typeof sessionStorage === "undefined" ? null : sessionStorage.getItem(storageKey);
  return SecureStore.getItemAsync(storageKey);
}
async function saveToken(token: string | null) {
  if (Platform.OS === "web") {
    if (typeof sessionStorage !== "undefined") { if (token) sessionStorage.setItem(storageKey, token); else sessionStorage.removeItem(storageKey); }
    return;
  }
  if (token) await SecureStore.setItemAsync(storageKey, token, { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY });
  else await SecureStore.deleteItemAsync(storageKey);
}
async function request(path: string, method: string, body?: object, token?: string) {
  let response: Response;
  try {
    response = await fetch(`${baseUrl()}/v1/auth/${path}`, { method, credentials: "omit", redirect: "error",
      headers: { Accept: "application/json", "Cache-Control": "no-store", ...(body ? { "Content-Type": "application/json" } : {}),
        ...(token ? { Authorization: `Bearer ${token}` } : {}) }, ...(body ? { body: JSON.stringify(body) } : {}) });
  } catch (error) {
    if (error instanceof Error && error.message === "Sign-in service is not configured.") throw error;
    throw new AuthRequestError("Could not reach the sign-in service. Try again.", 0);
  }
  if (response.redirected) throw new Error("Sign-in service returned an unexpected response.");
  if (!response.ok) {
    if (response.status === 401) throw new AuthRequestError("Details or code are invalid. Please try again.", 401);
    if (response.status === 409) throw new AuthRequestError(path.includes("recovery")
      ? "Recovery is unavailable. Check the deadline or try again."
      : path.includes("deactivation") ? "Deactivation could not be confirmed. Check your session and try again."
        : "Username is unavailable. Choose another.", 409);
    if (response.status === 400) throw new AuthRequestError("Check the name, username, password, or code and try again.", 400);
    if (response.status === 429) throw new AuthRequestError("Too many attempts. Please wait and try again.", 429);
    throw new AuthRequestError("Sign-in is unavailable. Please try again later.", response.status);
  }
  if (response.status === 204) return null;
  if (response.headers.get("content-type")?.split(";")[0].trim() !== "application/json") throw new Error("Sign-in service returned an unexpected response.");
  return response.json() as Promise<unknown>;
}
export function AccountAuthProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<State>({ loaded: false, token: null, account: null, unavailable: false });
  const stateRef = useRef(state);
  function update(next: State) { stateRef.current = next; setState(next); }
  const mounted = useRef(true);
  const retrySession = useCallback(async () => {
    update({ loaded: false, token: null, account: null, unavailable: false });
    let token: string | null;
    try { token = await storedToken(); }
    catch { if (mounted.current) update({ loaded: true, token: null, account: null, unavailable: true }); return; }
    if (!token || !/^[A-Za-z0-9_-]{43}$/.test(token)) {
      if (token) await saveToken(null).catch(() => undefined);
      if (mounted.current) update({ loaded: true, token: null, account: null, unavailable: false });
      return;
    }
    try {
      const account = await request("session", "GET", undefined, token);
      if (!accountShape(account)) throw new Error("Sign-in service returned an unexpected response.");
      if (mounted.current) update({ loaded: true, token, account, unavailable: false });
    } catch (error) {
      if (error instanceof AuthRequestError && error.status === 401) {
        await saveToken(null).catch(() => undefined);
        if (mounted.current) update({ loaded: true, token: null, account: null, unavailable: false });
      } else if (mounted.current) update({ loaded: true, token: null, account: null, unavailable: true });
    }
  }, []);
  useEffect(() => {
    let active = true;
    mounted.current = true;
    void Promise.resolve().then(() => { if (active) return retrySession(); });
    return () => { active = false; mounted.current = false; };
  }, [retrySession]);
  const getToken = useCallback(async () => stateRef.current.token, []);
  const register = useCallback(async (username: string, displayName: string, password: string) => {
    const data = await request("register", "POST", { username, displayName, password });
    if (!data || typeof data !== "object" || typeof (data as Record<string, unknown>).challengeId !== "string") throw new Error("Sign-in service returned an unexpected response.");
    return (data as { challengeId: string }).challengeId;
  }, []);
  const login = useCallback(async (username: string, password: string) => {
    const data = await request("login", "POST", { username, password });
    if (!data || typeof data !== "object" || typeof (data as Record<string, unknown>).challengeId !== "string") throw new Error("Sign-in service returned an unexpected response.");
    return (data as { challengeId: string }).challengeId;
  }, []);
  const verify = useCallback(async (challengeId: string, code: string) => {
    const data = await request("verify", "POST", { challengeId, code });
    if (!data || typeof data !== "object") throw new Error("Sign-in service returned an unexpected response.");
    const item = data as Record<string, unknown>;
    if (typeof item.accessToken !== "string" || !/^[A-Za-z0-9_-]{43}$/.test(item.accessToken) || !accountShape(item.account))
      throw new Error("Sign-in service returned an unexpected response.");
    await saveToken(item.accessToken);
    update({ loaded: true, token: item.accessToken, account: item.account, unavailable: false });
  }, []);
  const challenge = useCallback(async (path: string, body: object, token?: string) => {
    const data = await request(path, "POST", body, token);
    if (!data || typeof data !== "object" || typeof (data as Record<string, unknown>).challengeId !== "string")
      throw new Error("Sign-in service returned an unexpected response.");
    return (data as { challengeId: string }).challengeId;
  }, []);
  const startDeactivation = useCallback(async (password: string) => {
    const token = stateRef.current.token;
    if (!token) throw new AuthRequestError("Sign in again to continue.", 401);
    return challenge("deactivation/challenge", { password }, token);
  }, [challenge]);
  const confirmDeactivation = useCallback(async (challengeId: string, code: string) => {
    const token = stateRef.current.token;
    if (!token) throw new AuthRequestError("Sign in again to continue.", 401);
    const data = await request("deactivation/confirm", "POST", { challengeId, code }, token);
    if (!data || typeof data !== "object" || (data as Record<string, unknown>).deactivated !== true ||
      typeof (data as Record<string, unknown>).recoveryUntil !== "string") throw new Error("Sign-in service returned an unexpected response.");
    await saveToken(null).catch(() => undefined);
    update({ loaded: true, token: null, account: null, unavailable: false });
    return (data as { recoveryUntil: string }).recoveryUntil;
  }, []);
  const startRecovery = useCallback((username: string, password: string) =>
    challenge("recovery/challenge", { username, password }), [challenge]);
  const confirmRecovery = useCallback(async (challengeId: string, code: string) => {
    const data = await request("recovery/confirm", "POST", { challengeId, code });
    if (!data || typeof data !== "object" || (data as Record<string, unknown>).recovered !== true)
      throw new Error("Sign-in service returned an unexpected response.");
  }, []);
  const signOut = useCallback(async () => {
    const token = stateRef.current.token;
    if (token) await request("logout", "POST", undefined, token);
    await saveToken(null);
    update({ loaded: true, token: null, account: null, unavailable: false });
  }, []);
  const value = useMemo<AuthContextValue>(() => ({ isLoaded: state.loaded, isSignedIn: !!state.account && !!state.token, sessionUnavailable: state.unavailable,
    userId: state.account?.accountId ?? null, sessionId: state.token?.slice(0, 16) ?? null,
    displayName: state.account?.displayName ?? null, getToken, register, login, verify,
    startDeactivation, confirmDeactivation, startRecovery, confirmRecovery, signOut, retrySession }),
  [state, getToken, register, login, verify, startDeactivation, confirmDeactivation, startRecovery, confirmRecovery, signOut, retrySession]);
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}
export function useAccountAuth() {
  const context = useContext(AuthContext);
  if (!context) throw new Error("Account authentication provider is missing");
  return context;
}
