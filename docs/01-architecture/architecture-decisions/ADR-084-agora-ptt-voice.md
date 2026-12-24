# ADR-084 — Push-to-talk voice over Agora

**Status:** In review. On 2026-12-24 the owner chose **Agora** as the push-to-talk audio service, which resolves OD-06 and
replaces the LiveKit candidate that [ADR-006](ADR-006-ptt-transport.md) proposed to evaluate. The voice rides on the floor
control of [ADR-063](ADR-063-ptt-floor-control-http.md): the server still decides who has the floor; Agora only carries
the sound. No database change. Nothing is heard until the owner configures an Agora project; until then the PTT screen is
floor control only, as before.

**How it works.** Every active ride has one Agora channel, `ride-<rideId>`, in live-broadcasting mode. When the PTT screen
opens, the app asks the backend for a voice token and joins the channel as an audience member, so it hears whoever is
talking. When the rider taps to talk, the app asks for the microphone (the first time only), claims the floor, asks for a
new token, becomes a broadcaster and sends the microphone. Tapping to stop, being interrupted, closing the screen or
leaving the app mutes it again and gives the floor back.

**The server decides who may be heard.** `POST /v1/communities/{c}/rides/{r}/voice/token` ([API](../../03-api/ride-voice.md))
gives any active participant a token to join for 10 minutes. It adds the right to publish audio, for 30 seconds, only when
the caller's control session holds the floor in `ride_speaker_slots`. The speaker's app renews every 20 seconds. When a
Leader interrupts a Member, the Member's next token has no publishing right and their app mutes at once. A modified app
that kept sending would be cut off by Agora within 30 seconds. This is the media-side enforcement that
[ADR-036](ADR-036-internal-ride-speaker-slot.md) left open. Agora enforces publishing rights only with **co-host
authentication** switched on in the Agora project, so turning it on is part of setup. Video and data streams are never
granted.

The Agora user id is a hash of the account and control session, so other riders' apps learn no account id from the
channel. The app shows the speaker's name from the floor state, not from Agora.

**Server.** The `agora-token` package (Agora's own token builder, pinned at 2.0.7) signs tokens. `GROUPIFY_AGORA_APP_ID`
and `GROUPIFY_AGORA_APP_CERTIFICATE` configure it. The certificate is a server secret: it is never committed and never put
in the app. Without both, the endpoint answers 503 and the app stays floor control only.

**App.** `agora_rtc_engine` 6.6 on Android and iOS, behind a small `VoiceTransport` interface (`lib/live/voice.dart`), so
tests use a fake and never load Agora. The web build has no voice. The screen shows real state only:

- "Connecting voice…", "Voice connected", "You are on air" or "Voice reconnecting…";
- a five-bar level from Agora's volume reports, of the channel while listening and of the microphone while talking;
- the holder card's speaker icon.

The design's "18 connected" count is not shown. In broadcasting mode, listeners do not see each other, so any count would
be made up. Android asks for `RECORD_AUDIO` through a small platform channel only when the rider first taps to talk.
`MODIFY_AUDIO_SETTINGS` lets Agora route the sound to the speaker. iOS has a microphone usage text.

**Cost.** Agora charges by the minute for every user in a channel, listeners included: ten riders with the screen open for
an hour use 600 minutes. Agora's monthly free allowance (10,000 minutes on its published price list when this was written;
check before relying on it) covers testing and small rides. Joining only while the PTT screen is open in the foreground
keeps minutes down. The owner sees usage in the Agora console.

**Still open.** Talking or listening with the screen locked or the app in the background (OD-08). Recovering a floor held
by a phone that vanished (OD-13). Testing on real phones over Bangladeshi mobile networks.

**Consequences.** Riders on one ride can hear each other, one at a time, as the floor control already promised. Agora
receives each listener's IP address, the ride id in the channel name and the audio. Riders' names and account ids are not
sent. Changing provider later means replacing `VoiceTransport` and the token endpoint. The floor control and the screen
stay.
