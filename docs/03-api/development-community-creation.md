# Development community creation

Status: P6 creation implementation in review. The owner approved creation by any active signed-in rider. A newly created community gives that rider the initial Leader role. See [ADR-028](../01-architecture/architecture-decisions/ADR-028-community-ride-workflows.md) and the [OpenAPI contract](openapi.json).

`POST /v1/communities` accepts exact JSON `{ "name": "..." }` under the current verified development Bearer session and active mapped account. The development identity verifier is disabled by default and unavailable in production. There is no separate community-creation preview flag. The name is NFC-normalized and trimmed, contains 1–100 Unicode code points, and rejects controls and isolated surrogates. Creation and the initial Leader membership commit atomically. The 201 response includes only community ID, normalized name and initial role, with a request ID and `Cache-Control: no-store`.

A caller may supply a UUID `Idempotency-Key` to recover an uncertain creation response. The same account, key and normalized name return the original receipt after current account authorization. A changed name with the same key conflicts. Without a key, separate POSTs create separate communities. The app retains the key and name on an uncertain response and retries the exact intention. Current membership must still be read for any later action.

`GET /v1/me/communities` lists the current account's communities, names and current roles in pages of up to 50. It does not expose other members. Invitation, role mutation, succession, removal, membership audit and shared-data deletion remain P6 work. Real provider sessions and native-device behavior have not been verified here.
