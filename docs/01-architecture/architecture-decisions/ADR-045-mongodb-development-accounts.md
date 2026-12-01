# ADR-045: MongoDB development accounts and test OTP

**Status:** Owner-directed development change, implementation in review (2026-11-30).

**Decision:** Replace Clerk sign-up, login and session verification with local MongoDB account documents. Registration takes a name, username and password; login takes a username and password. A fixed test OTP `222222` completes either challenge for now. Keep PostgreSQL/PostGIS for mapped app accounts, communities, rides, routes, chat and locations.

**Boundary:** The fixed OTP and account endpoints require an explicit development/test flag and are unavailable in production. Passwords are salted scrypt hashes; bearer tokens are random and stored only as hashes. Challenges expire after five minutes and permit five incorrect attempts; sessions expire after seven days and can be revoked. MongoDB fixed-window counters bound requests per observed socket address and password attempts per normalized username across backend instances. Client protected routes are presentation only; every backend operation still checks a current session and current PostgreSQL account/role/participation state.

**Migration:** Provider `groupify`, issuer `mongodb-local` and Mongo account UUID form the identity mapping. Earlier Clerk-linked PostgreSQL accounts are not linked automatically. A production rollout needs a deliberate migration and recovery plan, delivered per-challenge OTP, abuse controls, and native/device evidence. This ADR supersedes the development Clerk choice in ADR-004, ADR-018 and ADR-020; their earlier evidence remains historical.
