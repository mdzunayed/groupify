import { randomUUID } from "node:crypto";

/**
 * Sends a login code to a phone and later checks what the rider typed. Groupify has no approved SMS provider yet
 * (OD-04), so the only implementation is the development stand-in below. A real provider plugs in here without any
 * change to the routes or the app:
 * - a verification service (Twilio Verify and similar) creates, sends and checks the code itself, so `send` returns its
 *   verification reference and `check` asks the service;
 * - a plain SMS gateway needs Groupify to make the code, so `send` generates and sends a random code and keeps only a
 *   hash of it under the returned reference, and `check` compares against that hash.
 * Abuse limits, attempt counting and expiry stay in DevelopmentIdentityService for every provider.
 */
export interface PhoneCodeSender {
  /** Sends a new code to `phone` (E.164). The reference is stored with the challenge and passed back to `check`. */
  send(phone: string): Promise<{ reference: string }>;
  /** Whether `code` is the one sent under `reference` to `phone`. */
  check(reference: string, phone: string, code: string): Promise<boolean>;
}

export const PHONE_CODE_SENDER = Symbol("PHONE_CODE_SENDER");

/** Development and test only: sends nothing, and the code is always the test OTP 222222, as for username login. */
export class DevelopmentPhoneCodeSender implements PhoneCodeSender {
  async send(): Promise<{ reference: string }> { return { reference: randomUUID() }; }
  async check(_reference: string, _phone: string, code: string): Promise<boolean> { return code === "222222"; }
}

/**
 * Accepts a phone number in E.164 form (+ and country code). Bangladesh numbers (+880) must be mobile numbers:
 * +880 1, an operator digit 3–9 and eight more digits. Other countries need 8–15 digits in all.
 */
export function phoneNumber(value: unknown): string | null {
  if (typeof value !== "string" || !/^\+[1-9]\d{7,14}$/.test(value)) return null;
  if (value.startsWith("+880") && !/^\+8801[3-9]\d{8}$/.test(value)) return null;
  return value;
}
