# ADR-040: Leader ride announcements

Status: P11 development increment in review on 2026-11-24. The owner approved Leader announcements for active-ride chat. The [development chat contract](../../03-api/development-ride-chat.md) describes the separate command.

A Leader who is currently joined to an active ride may post an announcement. Authorization reads the current community role and participation inside the same protected transaction as the write. A Co-leader or Member cannot invoke this Leader command; future permissions for other announcement types remain undecided. The service stores an announcement in the same ordered ride ledger as ordinary text, with a distinct `kind`, and binds the request key to both kind and exact text. Exact retries return the committed receipt. Cross-kind reuse conflicts. All current participants can read the distinguished record through the existing scoped pages.

The app renders an announcement label and offers a separate action to the current Leader. The backend remains the authority if the displayed role becomes stale. The migration defaults existing rows to `text` and refuses a rollback that would erase the kind of any announcement. The server receipt means persistence only. Recipient delivery, read status, push, durable offline retry, history retention, production identity and native-device evidence remain separate work.
