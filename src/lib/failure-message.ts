import { ProfileApiError } from "./profile-api";
import { RidesApiError } from "./rides-api";

/**
 * A specific, user-facing explanation for a failed load. "Check your connection" is only said when the
 * request never reached the service; other failures say what actually happened.
 * Development builds add the failure kind and the local-setup step most likely to fix it.
 */
export function loadFailureMessage(error: unknown): string {
  const kind = error instanceof RidesApiError || error instanceof ProfileApiError ? error.kind : "unavailable";
  const message = kind === "network" ? "Groupify could not reach its service. Check your connection and try again."
    : kind === "protocol" ? "Groupify received an unexpected response. Try again, or update the app if this continues."
      : kind === "configuration" ? "This build is not connected to a Groupify service."
        : "The Groupify service is temporarily unavailable. Please try again shortly.";
  if (process.env.NODE_ENV !== "development") return message;
  const hint = kind === "network"
    ? ` Development: is the local API running at ${process.env.EXPO_PUBLIC_GROUPIFY_API_URL ?? "(no EXPO_PUBLIC_GROUPIFY_API_URL)"}? On an Android device or emulator, run "adb reverse tcp:3000 tcp:3000" again after every reconnect.`
    : " Development: see the Metro log line starting with [groupify] for the rejected status or header.";
  return `${message} [${kind}]${hint}`;
}
