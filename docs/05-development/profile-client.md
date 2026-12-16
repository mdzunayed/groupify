# Development rider-details client

> The Expo client this page describes was removed
> ([ADR-066](../01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)). The Flutter app's Profile and Settings
> screens replace it, including the profile picture and account tools; see the [Flutter app guide](../../mobile/README.md).

Status: implemented text-only increment, in review. This does not accept P3/P5,
R1–R4 or a complete profile. Pictures, media handling, other-rider visibility,
recovery and deletion remain unfinished. The approved profile requirement still
includes pictures; the UI does not claim completion or gate unrelated features.

## Configuration and entry

Use the pinned Node version and locked install. Copy the blank `.env.example`
and configure `EXPO_PUBLIC_GROUPIFY_API_URL` with the development API base URL.
No credentials, query or fragment are accepted in that URL; an optional path
prefix is retained. Public environment values are bundled, so never put a secret
in either setting. Restart Expo after changes. Only Expo web development on the
same PC may use a loopback HTTP API. Native and production builds require HTTPS.

The backend needs its separate server-only development identity configuration,
PostGIS/Redis and applied migrations; see [backend setup](../../backend/README.md)
and [the actual text API](../03-api/self-profile-text.md). It rejects disabled,
unconfigured or production identity verification. The client uses its current MongoDB account bearer session. Native device evidence remains pending.
The backend allows explicitly configured development browser origins. A local
browser registration and profile flow was exercised with a disposable stack;
native device evidence remains pending.

Home opens the protected `/profile` route. Opening Profile requests account
bootstrap, followed by a profile GET. Only a correlated JSON 404 opens a new
form; its display name starts with the MongoDB account name, while riding type
stays unselected. Existing details load from the API. Missing/invalid API
configuration shows a readable unavailable state without obtaining a token.

## Editing and failure behavior

Save sends only display name, motorcycle/bicycle riding type and optional vehicle
text. Empty vehicle text clears the saved value. The API remains authoritative
for NFC/trim validation and 80/160-code-point development bounds; native UTF-16
`maxLength` is not incorrectly used as a code-point limit. Reusable fields,
buttons, Inter and approved light tokens retain scrolling and minimum 48-point
controls. Pictures are explicitly unavailable; the action is **Save details**.

Existing edits use the complete strong profile-identity/version ETag. The client
keeps bigint versions as strings, validates response shape and no-store tags,
obtains a fresh default token for each request, omits ambient cookies and rejects
redirects with the named SDK 58 `expo/fetch`. Tokens/errors are never logged or
saved by this client. No new dependency or native configuration is introduced.

Requests have a synchronous duplicate guard; edits disable while saving. A save
success appears only after a validated success response. A conflict or uncertain
mutation outcome preserves the draft and blocks another save until the rider
explicitly reloads. Reload clearly replaces unsaved text; it never retries a
write blindly. Correctable 400/415 inputs remain editable. Authentication/access
denial clears private fields. Raw server/provider/transport messages are never
shown. No timeout, automatic retry or server rollback guarantee is invented.

Changing account or session remounts the editor and discards the draft. Closing
the screen aborts outgoing work and ignores late results. An aborted client
request may already have committed on the server; returning requires a new read.
Drafts are memory-only; no sensitive profile cache or navigation parameter is
persisted.

## Evidence and remaining validation

`npm run check` includes the pure client and Router/UI tests with mocked
identity/HTTP. A local HTTPS browser flow also verified registration, OTP,
login, community creation and ride creation on disposable MongoDB/PostGIS/Redis.
Android export checks JavaScript/assets only. These checks do not establish
native TLS/fetch/cookies/cancellation, TalkBack,
keyboard, Android font scaling or physical-device behavior. A correctly configured
development identity/HTTPS API and an Android device are still needed for those
checks; never mark them passed based on fixture responses or an open port.

Before native verification, fetch SDK-matched docs per AGENTS.md. This increment
used [SDK 58](https://docs.expo.dev/versions/v58.0.0/),
[Expo fetch](https://docs.expo.dev/versions/v58.0.0/sdk/expo.md),
[protected routes](https://docs.expo.dev/router/advanced/protected.md),
[environment variables](https://docs.expo.dev/guides/environment-variables.md),
[Router tests](https://docs.expo.dev/router/reference/testing.md), RN 0.88
TextInput/ScrollView/accessibility docs and
[account authentication](../authentication.md).
