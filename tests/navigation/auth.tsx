import { useSyncExternalStore, type ReactNode } from 'react';

type Identity = { isLoaded: boolean; isSignedIn: boolean; sessionUnavailable: boolean; userId: string | null; sessionId: string | null; displayName: string | null };
const initial: Identity = { isLoaded: true, isSignedIn: false, sessionUnavailable: false, userId: null, sessionId: null, displayName: null };
let identity = initial;
const listeners = new Set<() => void>();
export function setIdentity(next: Partial<Identity>) {
  if (next.isSignedIn === true) next = { userId: 'fixture_user_a', sessionId: 'fixture_session_a', displayName: 'Test Rider', ...next };
  if (next.isSignedIn === false) next = { userId: null, sessionId: null, displayName: null, ...next };
  identity = { ...identity, ...next };
  listeners.forEach((listener) => listener());
}
function useIdentity() {
  return useSyncExternalStore((listener) => { listeners.add(listener); return () => { listeners.delete(listener); }; }, () => identity);
}
export const signOut = jest.fn<Promise<void>, []>();
export const getToken = jest.fn<Promise<string | null>, []>();
export const register = jest.fn<Promise<string>, [string, string, string]>();
export const login = jest.fn<Promise<string>, [string, string]>();
export const verify = jest.fn<Promise<void>, [string, string]>();
export const retrySession = jest.fn<Promise<void>, []>();
export const providerRendered = jest.fn();
export function resetIdentity(next: Partial<Identity> = {}) {
  identity = { ...initial, ...(next.isSignedIn ? { userId: 'fixture_user_a', sessionId: 'fixture_session_a', displayName: 'Test Rider' } : {}), ...next };
  providerRendered.mockReset();
  getToken.mockReset(); getToken.mockResolvedValue('fixture_only_not_a_credential');
  register.mockReset(); register.mockResolvedValue('fixture_challenge');
  login.mockReset(); login.mockResolvedValue('fixture_challenge');
  verify.mockReset(); verify.mockImplementation(async () => { setIdentity({ isSignedIn: true }); });
  retrySession.mockReset(); retrySession.mockImplementation(async () => { setIdentity({ sessionUnavailable: false }); });
  signOut.mockReset(); signOut.mockImplementation(async () => { setIdentity({ isSignedIn: false }); });
}
export function AccountAuthProvider({ children }: { children: ReactNode }) { providerRendered(); return children; }
export const useAccountAuth = () => ({ ...useIdentity(), getToken, register, login, verify, signOut, retrySession });
