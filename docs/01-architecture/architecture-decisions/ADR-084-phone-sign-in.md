# ADR-084 — Phone sign-in with a provider-neutral code sender

**Status:** In review. This is the phone/SMS OTP row (B13, design 03) in the [design implementation plan](../../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need).
On 2026-12-19 the owner approved it ("Phone/SMS login code, OD-04, go for it"). Asked about the details, the owner chose
two things. Codes go through a **provider-neutral sender**, so no paid SMS service is chosen yet. Phone sign-in sits
**alongside** username and password and does not replace it. This partly resolves OD-04
([open decisions](../../00-product/open-decisions.md#resolved-decisions)) for the sign-in flow. The SMS provider, its
Bangladesh route and its cost stay open. Like the rest of development login ([ADR-045](ADR-045-mongodb-development-accounts.md)),
it works only on development and test servers.

**Decision.** A rider can sign in, or sign up, with a mobile number and a 6-digit code. A number that already has an
account signs straight in. A new number first confirms the code, then picks a name and a username. That account has
**no password**. It signs in, deactivates, requests deletion and recovers with codes sent to its phone. A rider with a
username account can add a phone number in Settings, then sign in with either.

**Provider-neutral sender.** `PhoneCodeSender` (`backend/src/identity/phone-code-sender.ts`) has two methods.
`send(phone)` returns an opaque reference, and `check(reference, phone, code)` says whether the code is right. Both
kinds of provider fit behind it:

- A verification service (Twilio Verify and similar) makes, sends and checks the code itself.
- A plain SMS gateway (the local Bangladesh gateways) needs Groupify to make a random code, send it and keep only a hash
  of it under the reference.

The only sender today is `DevelopmentPhoneCodeSender`. It sends nothing, and the code is always 222222, as for username
login. Choosing a provider means writing its sender and changing one binding in `IdentityModule`. The routes, limits and
app stay the same. Firebase phone auth does not fit this shape, because its app checks the code and the backend would
verify a Firebase token instead.

**Abuse limits.** Every SMS will cost money, so a number gets one code per 30 seconds and five per hour. That is on top
of the existing per-source limit of 30 requests in 5 minutes. A challenge expires after 5 minutes and allows five wrong
codes. After a right code, a new number has 15 minutes to choose a name and username. Starting a phone sign-in gives the
same answer whether or not the number has an account. Phone recovery also answers the same way for an unknown number,
and then sends nothing. These are development defaults, not the approved OTP parameters that OD-20 asks for.

**Numbers.** Numbers are stored in E.164. A Bangladesh number (+880) must be a mobile number: +8801, then an operator
digit 3–9 and eight digits. Other countries need 8–15 digits. The app defaults to Bangladesh, offers a short country
list, and accepts the local form riders type (01712 345678).

**Server.** Every route returns `no-store` and works only on development servers, like the rest of development login.

- `POST /v1/auth/phone/challenge {phone}` sends a sign-in code and returns `{challengeId}`.
- `POST /v1/auth/phone/verify {challengeId, code}` returns `{status: "signedIn", accessToken, account}`, or
  `{status: "newAccount"}` for a new number. A code works once. A deactivated account's number gets 409, because it is
  recovered, not signed into or registered again.
- `POST /v1/auth/phone/register {challengeId, username, displayName}` creates the account for a verified new number and
  signs it in. A taken username gives 409 and leaves the challenge usable.
- `POST /v1/auth/phone/link/challenge {phone}` and `POST /v1/auth/phone/link/confirm {challengeId, code}`, with a
  session, add a number to the account or change it. A challenge belongs to the session that started it. A number that
  another account has gives 409.
- Deactivation and deletion challenges take `{}` from an account without a password, and the code goes to its phone. An
  account with a password still needs `{password}`.
- The recovery challenge also takes `{phone}`, for accounts without a password.
- Session and sign-in answers now include `hasPassword` and, when the account has one, `phone`.

**Storage.** MongoDB `accounts` gains an optional `phone`, with a unique partial index, and `passwordHash` becomes
optional. Phone challenges live in a new `phone_challenges` collection with a TTL index. Its documents hold the phone,
the sender's reference and the attempt count, never the code. Because the challenges have their own collection, an
expired one never deletes an account, which is why older builds' TTL index on `accounts` was removed. Erasing an account also removes its
phone challenges and phone rate buckets. PostgreSQL does not change.

**App.** The log in screen leads with phone (design 03). It shows the country code, the phone number and Send OTP. The
code sheet has a resend countdown, and a new number then gets "Finish your account". "Use username and password
instead" keeps the old flow one tap away. Recovery offers phone or username. Settings has "Add phone number" or "Phone
number". Account closure for an account without a password sends the code to its phone instead of asking for a
password. While no provider is approved, every code sheet says that no SMS is sent and the code is 222222.

**Not included.**

- A real SMS provider: its choice, Bangladesh sender-ID registration, rates and fallback (OD-04).
- Removing a phone number from an account. An account without a password would be locked out.
- Adding a password to an account made with a phone number.
- Production identity. These routes fail closed outside development and test servers.
- Approved OTP parameters and country-code defaults (OD-20). The numbers above are placeholders.

**Checks.** Unit checks cover number parsing, the development sender, and phone routes failing closed in production
before any code is sent. A database check covers sign-up without a password, the single-use code, the 30-second and
hourly limits, five wrong codes, a taken username, signing back in, a username login refused for a passwordless account,
adding and changing a number, a number already in use, session-bound link challenges, and deactivation and recovery by
phone through the PostgreSQL lifecycle. The contract check covers the new routes and shapes. App tests cover number
parsing and display, the API calls and refused answers, the sign-up flow with resend and a taken username, signing in a
known number, username login staying reachable, recovery by phone, closing an account without a password, and adding a
number in Settings.
