# Handoff: App Store name and subtitle for Amidst

**Decided November 24, 2026.** Name: **Amidst: Where Everyone Is** (25). Subtitle: **Open Source, Always Encrypted** (29). No final period and no price word. Recorded in `Docs/APP_REVIEW.md` and in the Android `fastlane` title and short description. The home-screen name stays Amidst.

For the next agent picking up naming. Source: the Codex chat "Find a replacement brand name" (`~/.codex/sessions/2026/11/23/rollout-2026-11-23T18-49-47-01a20b07-bfee-7f93-a10c-6d6eb53f507f.jsonl`) and a follow-up brainstorm.

## The task

The app is **Amidst** on the home screen (already shipped in both apps). Plain "Amidst" is taken on the App Store, so the **listing name must be "Amidst: …"**, plus a **subtitle**. Brainstorm them as **name + subtitle pairs**.

- Apple limits: name ≤ 30 characters, subtitle ≤ 30 characters. Google Play title ≤ 30, plus an 80-character short description.
- Don't repeat a word between the name and the subtitle: App Store search indexes each word once, so repeats waste space.
- No "free" or prices in the name (App Review 2.3.7). Don't use "Find My" (Apple) or Life360 wording.

## Where it stands

- **"Amidst: Where Everyone Is" (25 chars)** is the founder's current leading name: "alright", not loved.
- **None of the subtitles so far "hit it home."**
- **New direction to explore: play off the word "Amidst" itself** (wordplay, the "in the middle of" idea, being among your people) rather than bolting a plain description onto it.

Already suggested (avoid repeating unless reworked):

- Names: Family & Friends Map · Together on the Map · Your People, Mapped · Where Everyone Is · Private Family Map · Share Your Location · Family Location Map
- Subtitles: Private, encrypted locations · Encrypted family location app · End-to-end encrypted locations · Encrypted family & friends map · Know they made it home · Share where you are, privately · Only family & friends can see
- Too long for the 30 limit: "See Where Your People Are" (33).

## What the product is

- Location sharing for **family and friends**: see where your people are, request a fresh location, folders of people, timed share links, and walking/driving/cycling activity icons.
- **End-to-end encrypted.** The server can't read locations. Free, open source (AGPL), no ads. Works with Zood Location on Android, so it isn't iPhone-only.
- **Icon:** three friendly pastel people (yellow, green, orange) holding a green folded map with beige roads, on a calm sky-blue background.

## What the founder wants the brand to feel like (from the Codex chat)

- **Happy, warm, welcoming, inviting. Friends-and-family feeling. Peace of mind and privacy.** In the founder's wife's words: "No tracker vibes."
- A **forever-free alternative** to services that are bad with user data, but it **should not feel like an "alternative."**
- **Not** surveillance, a GPS utility, navigation, or parental control. A trial icon was rejected because it felt like "Big Brother is watching."
- **Benchmark: the founder's gas app "Gasket"** ("gas get"): a familiar word, clever connection to the purpose, easy to say and spell, rewards people who catch the wordplay. The founder admires **Glympse**, **Life360** and **Find My** as names.
- Conversational test: "Are you on Amidst?", "Check Amidst to see where everyone is."

## Reactions worth respecting

- **Rejected and why:**
  - *Dearfolk*: the wife pictured "a bunch of rednecks".
  - *BackYet*: "dad-coded" or corny.
  - *StillClose*: hopeful/sad; the marketing shouldn't imply you'll *hopefully* stay close to your kids.
  - *Outwith*: reads as "Out with you!"
  - *InYet*: sounds like "vignette".
  - *Bliplet* and *Mapette*: not specific enough.
  - Compound names: "trying too hard to combine words."
  - *Zenly*: warm, but not tied to location.
  - *Viciniti*.
- **Liked:** Amidst (the pick), Pointlet (second), HereAway (warm and functional, but slightly awkward to say).
- **Codex's honest caveat about Amidst:** it suggests *being among people* more readily than *seeing where they are*. The name/subtitle pair should close that gap without sounding like a tracker.
- **Avoid crowded generic words as the brand:** Find, Track, GPS, Location, Family, Friend, Pal, Kin, Fam, Spot, Circle, Near, Where. They're fine sparingly in a descriptive subtitle, which is what search relies on.

## Suggested next steps

1. Explore "Amidst" wordplay for the part after the colon: in the midst of, in the middle of things, among your people, right in the middle of everyone's day. Pair each with a subtitle that adds what the name doesn't say: **seeing where people are** and **privacy**.
2. Count characters for every pair, and keep each one distinct from the others.
3. Before recommending a pair, search the App Store and Google Play for the exact wording after the colon.
4. Present 6–10 screened pairs with a one-line reason each and a clear pick, and say what wasn't checked.

Once a pair is chosen, it goes in the store metadata: `Docs/APP_REVIEW.md` here, and `fastlane/metadata/android/en-US/title.txt` and `short_description.txt` in the Android repo (`/Users/username/Desktop/Zood Android`, branch `family-ios-compat`).
