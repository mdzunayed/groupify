# ADR-075 — Community description

**Status:** In review. The owner approved the database change on 2026-12-16 ("Yes, add a description"). No outside
service is involved.

**Decision.** Design 06 shows a short description under the community's name ("A community for riders who love
mountains, long rides, and great company."). Communities gain an optional `description` that a Leader or Co-leader
writes and every member reads.

**Database.** `communities.description` is a nullable text column of 1 to 300 characters. Rolling the migration back is
refused while any community has a description, so no text is lost silently.

**Server.**

- `PUT /v1/communities/{communityId}/description` takes `{ "description": text or null }` and returns the saved value.
  It needs the new `manage_profile` capability, which Leaders and Co-leaders have and Members do not.
- The text is normalized to NFC, Windows line ends become line feeds, and it is trimmed. It must then be at most 300
  code points, with no control characters other than line feeds. An empty text or null clears it.
- `GET /v1/me/communities` returns `description` with each community, so the Groups list and the community page need
  no extra request.

**App.** The community page shows the description under the name, where it used to show a sentence about the rider's
role; that sentence stays when there is no description. A Leader or Co-leader finds "Add a description" or "Edit
description" in the page's menu, which opens a sheet with a 300-character counter. Emptying the text removes it.

**Not included.** A public or private setting (B1's `visibility`): every community stays private until invitations and
discovery are decided (OD-14). Leaving a community is also not included.

**Checks.** Database and HTTP checks cover writing, normalizing, clearing and the length limit, refused control
characters, other value types, extra fields and query parameters, Members and outsiders being refused, the rollback
refusal, and every answer against the OpenAPI document. App tests cover reading it, the member view and a Co-leader
writing, changing and removing it.
