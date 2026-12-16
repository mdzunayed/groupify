# ADR-074 — The rider who planned a ride is shown as its Ride Leader

**Status:** In review. The owner chose "The rider who planned it" on 2026-12-16, when asked who Ride Details should show
as the "Ride Leader". It needs no database change or outside service: rides already record who created them.

**Decision.** Design 09 shows a "Ride Leader" with a picture, name and crown at the top of Ride Details. That is now the
member who planned (created) the ride. It is a label only. Starting and ending a ride stay with the community's Leader
and Co-leaders (ADR-026), and the creator still gains no ride role, participation or permission from it (ADR-025).

**Server.** The ride participant list (ADR-073) gains `plannedBy`: the planner's account id, display name, current
community role and picture digest. It follows the same visibility rule as the rest of the list. It is null once the
planner is no longer a member with an active account, and an erased planner is already replaced by a tombstone account
that is never a member. It comes from the same statement as the list.

**App.** Ride Details' Overview opens with "Ride Leader": the planner's picture or initial, name with a crown, and
"Ride Leader", marked "(you)" for the planner themselves. Without a planner to show, the section is left out. The
"Your Community" section, with its button back to the community, moved below the breakpoints. The design's call and chat
buttons are not included: calling needs a phone-sharing decision (D8), and ride chat opens from the live ride.

**Checks.** Database checks cover the planner of a draft and an active ride, their role changing, and the planner
leaving the community. App tests cover the card for another rider, for the rider themselves and when there is none.
