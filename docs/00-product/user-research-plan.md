# User research plan — first round

**Status:** Proposed, 2026-12-17. Nothing here is approved: methods, incentives and recruiting channels are for the
owner to confirm. No research has been run yet; this plan holds no findings.

## Why now

Groupify's screens follow the design and most features work end to end. What is left depends on decisions that
riders, not the code, should inform:

| Decision | Open item | What we need to learn |
| --- | --- | --- |
| How riders get into a community | OD-14, assumption [A-03](assumptions.md) | How groups recruit and admit riders today, and which way of joining they would trust: invite link, code, QR, leader approval, or public groups (Discover) |
| Whether push-to-talk needs real voice | OD-06 | Whether riders talk while riding, with what (calls, intercoms, Messenger), and what would make them switch |
| Phone-number login | OD-04 | Whether username and password stops anyone, and what riders expect from SMS codes |
| Turn-by-turn and ETA on the live ride | D9 | Whether riders follow a leader or navigate themselves, and which numbers they look at while riding |
| Community announcements | D8 | How leaders brief the group before a ride today, and where that happens |
| SOS | OD-18 | What riders expect to happen after pressing SOS, and whether "I'm safe" (ADR-079) matches how they would cancel one |

## Method

Three parts. Run them in order: part 1 shapes the tasks in part 2, and part 3 is optional.

| Part | Method | Who | How many | Time |
| --- | --- | --- | --- | --- |
| 1 | Interviews, 45 minutes | Ride leaders and riders | 6 leaders, 6 riders | 2 weeks |
| 2 | Usability test of the current Android build, 45 minutes | Riders who have not seen Groupify | 6 | 1 week |
| 3 | Short survey (optional) | Members of riding groups | 100 or more | 1–2 weeks |

Five to eight people per group is usually enough to find the main themes and the biggest usability problems. The survey
is only worth running if the interviews leave a question that needs numbers, such as how many groups organise rides in
public groups compared with private chats.

## Participants

Mix these in each group, and note them for every participant:

- **Vehicle:** motorcycle and bicycle riders, about half each.
- **Role:** people who organise rides (admins of riding groups, people who plan routes) and people who join them.
- **Place:** Dhaka and at least one other city or district, since roads, connection and riding culture differ.
- **Group size:** small friend groups (under 15) and large clubs (50 or more).
- **Phone:** include mid-range and budget Android phones, as Groupify is Android first.

Leave out people who work on Groupify, and their close friends.

**Screener questions**

1. Do you ride a motorcycle, a bicycle, or both?
2. In the last 3 months, how many group rides have you joined? (Recruit: 2 or more.)
3. Have you organised or led a group ride? How many people came?
4. How does your group plan rides today? (Open answer; do not suggest apps.)
5. Which phone do you use?
6. Which language do you prefer for the session: Bangla or English?

**Recruiting.** Ask riding groups and clubs, with their admins' permission, and ask participants to suggest one more
person. The incentive (for example mobile recharge or a voucher) and its amount are the owner's choice.

## Part 1 — Interview guide

Run it in the participant's language: translate this guide into Bangla before the first session, and keep the
probes. Ask about what people did, not what they would do. "Tell me about the last time…" works better than "Would
you use…".

**1. Warm-up (5 min)**
- Explain the session, ask for consent to record, and say there are no wrong answers.
- "Tell me a little about your riding. How did you start? How often do you ride with a group?"

**2. Context: the last group ride (10 min)**
- "Walk me through the last group ride you went on, from when you first heard about it."
- Probes: Where was it announced? Who decided the route and time? How did you know who was coming?

**3. Deep dive (20 min).** Leaders get all of it; riders get the parts that fit.

*Joining a group (OD-14)*
- "How did you join the group you ride with most? Who let you in?"
- "When someone new wants to join, what happens? Has anyone joined who caused a problem?"
- "Do you ride with people you don't know? How do you decide to trust them?"
- Probes: invite links in Messenger or WhatsApp, Facebook group approvals, admin checks, public or closed groups.

*On the ride (OD-06, D9)*
- "How does the group stay together on the road? What happens when someone falls behind?"
- "Do you talk to each other while riding? With what: calls, intercoms, shouting at stops?"
- "Who knows the route? Do you follow the leader or use a map yourself?"
- Probes: phone mounts, earphones or helmet intercoms, mobile data on highways, battery.

*Safety (OD-18)*
- "Has anyone in your group had a breakdown, accident or emergency on a ride? What happened next? Who found out, and how?"
- "If you pressed an emergency button in an app, what would you expect to happen? Who should see it?"
- "How would you tell the group you were fine again?"

*Before and after the ride (D8)*
- "How does the leader share the plan, changes or reminders?"
- "After a ride, do you look back at anything: photos, distance, who came?"

*Signing in (OD-04)*
- "Which apps do you sign into with your phone number? With a password? Which is easier, and why?"

**4. Reaction (10 min).** Show screens from the current build, starting with Home, Community, Ride Details and the live
ride. Ask "What do you think this does?" before explaining anything. Note where they hesitate.

**5. Wrap-up (5 min)**
- "What would make you stop using an app like this on a ride?"
- "Is there anything about riding in a group that we didn't talk about?"
- Thank them and give the incentive.

## Part 2 — Usability test

**Set-up.** Use a development server and an Android build. The app cannot add a rider to a community yet, so before each
session a developer adds the participant's test account to a prepared community, the same way the backend tests do.
Use test accounts only. A second phone, held by the facilitator, acts as another rider for the live-ride tasks.

**Privacy.** The live-ride tasks share real location. Run them only with the participant's consent, on the test server,
and delete the test accounts and rides afterwards.

**Tasks.** Read each task aloud and ask the participant to think aloud. Score each one: done unaided, done with help, or
not done.

1. Create an account and sign in (development code 222222).
2. Find the ride your community has planned for this weekend, and tell the leader you are going.
3. *(As a leader)* Plan a ride for Saturday morning, called "Old Dhaka Loop", with two stops on the way.
4. The ride has started: join it and share your location.
5. Find where the other rider is on the map.
6. Send a message to everyone on the ride.
7. You've had a breakdown: send an SOS. Then tell the group you are fine.
8. Use push-to-talk to talk to the group. (Note what they expect to hear; it carries no voice yet.)
9. After the ride: find how far you went in total.

**What to watch.** Where they tap first, misreadings of labels (such as "Going" and "Joined"), whether they notice that
location sharing is off until they tap Share, and what they expect after SOS and push-to-talk. The app is in English
only, so also note every label a participant misreads or asks about: this tells us whether a Bangla version of the app
is needed.

## Part 3 — Survey (optional)

Ten questions or fewer, in Bangla and English. Only write it after the interviews, so the answer options come from what
riders actually said. Likely topics: where rides are organised, how new members are admitted, talking while riding, and
sign-in preference.

## Analysis

- **Affinity mapping:** write one observation per note, cluster them into themes, and keep the participant number on
  each note.
- **Decision table:** for each decision in [Why now](#why-now), record what we saw, how many participants it applies
  to, and a recommendation.
- **Usability issues:** list each problem with the task, how many participants hit it, and how severe it was (blocked,
  slowed down, or minor).
- Keep quotes in the participant's own words. When a quote is translated, keep the original too.

## Deliverables

1. Bangla translation of the interview guide and tasks, before the first session: drafted in the
   [Bangla research kit](user-research-kit-bn.md), to be checked by a native speaker.
2. Notes and recordings, stored privately and deleted at the end of the study unless participants agreed otherwise.
3. Synthesis report: themes, the decision table and usability issues, with a short set of quotes.
4. Updated [open decisions](open-decisions.md) and [assumptions](assumptions.md), with the owner's answers.

## Timeline

| Week | Work |
| --- | --- |
| 1 | Owner approves the plan; translate the guide; recruit and schedule |
| 2–3 | Interviews; first synthesis |
| 4 | Usability tests; final report |
| 5 (optional) | Survey |
