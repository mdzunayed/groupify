# ADR-063 — Push-to-talk floor control over HTTP, without voice

**Status:** In review. On 2026-12-15 the owner chose "Floor control now, voice later" when asked how to build PTT while no
voice service is chosen. This exposes the internal [speaker slot](ADR-036-internal-ride-speaker-slot.md) with its
[Member interruption](ADR-038-member-speaker-preemption.md) to the Flutter app and builds the PTT screen (design 11). It does
not select a [media transport](ADR-006-ptt-transport.md) (OD-06), settle locked-screen use (OD-08) or verified recovery of
disconnected sessions (OD-13). No database change.

**Update 2026-12-24:** voice now rides on this floor control over Agora ([ADR-084](ADR-084-agora-ptt-voice.md)) when the
server has an Agora project. Without one the screen stays floor control only, as described here.

**HTTP.** `GET …/rides/{rideId}/speaker` says who has the floor (account, current role, claim time),
`POST …/speaker/claim` takes it for a UUID control session and `POST …/speaker/release` gives it back with the session and
fence ([API](../../03-api/development-ride-speaker.md)). The rules are the slot's: one holder per ride, idempotent same-session
claims, a Leader or Co-leader replaces a Member, peers and Members get 409, and release needs the account, session and fence.
The read returns the session and fence only to the holder's own account. Without that, an app that restarted while holding the
floor could not give it back, and the floor would stay taken until the rider left the ride. Other riders never see another
rider's session. Release still requires the same account, so this adds no way to take or clear someone else's floor.

**App.** The PTT screen keeps one random control session for each opening, in memory. While it is open and Groupify is in the
foreground it reads the floor every 2 seconds; the answer is a few hundred bytes, so this stays light on mobile data in
Bangladesh, and nothing runs in the background. "Tap to talk" claims and "Tap to stop" releases (owner decision D3). A claim
whose answer is lost is settled by the next read, which shows whether this session holds the floor. Closing the screen or
leaving the app gives the floor back (OD-08 is open, so nothing is said from the background). A floor that the rider's account
holds from another session is shown as such and released only when the rider taps "Tap to stop". A Leader or Co-leader sees
"Interrupt and talk" when a Member has the floor; the Member then sees "Interrupted by Leader" (or Co-leader).

**Design 11, honestly.** The screen follows the reference layout but shows only what is real: a "Voice not connected — floor
control only" label instead of "18 connected" (nothing connects), no waveform (nothing is recorded), and a holder card with
"Rider ·xxxx", role and claim time, because the API has no rider names. There is no microphone permission request: the app
does not use the microphone yet, and asking for it would suggest otherwise. The disc does not animate.

**Preview flag.** As the implementation plan requires until audio exists, the screen is a development preview: on in debug and
profile builds, and in release builds only with `--dart-define=GROUPIFY_PTT_FLOOR_CONTROL=true`. Otherwise the PTT button
explains that push-to-talk needs a voice service that has not been chosen.

**Consequences.** Riders can practise taking turns, and the slot is exercised end to end before audio exists. A client that
vanishes without releasing still holds the floor until its rider leaves, the ride ends, a Leader or Co-leader interrupts a
Member, or the same account gives it back; a stuck Leader or Co-leader floor has no recovery yet (OD-13). A future media
adapter must still enforce the current fence where audio is published (ADR-036). Physical-device checks remain required.
