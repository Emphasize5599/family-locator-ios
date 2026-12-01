# Shared groups, place alerts, and launch screenshots

## Shared groups

A group is a shared roster and a map filter. Private friend folders stay in the friend bar for personal organization. The group creator owns membership. Each member decides who gets their location.

| Screen | Layout and actions |
| --- | --- |
| Groups | A Groups entry by the friend bar opens a list of joined groups and invitations. Each row shows the name, a few avatars and the member count. **New Group** starts creation. |
| New Group | Name the group, select existing Amidst friends, then **Send Invites**. Pending recipients are visible to the owner. |
| Group invitation | Show the inviter and group name, then **Join** or **Decline**. Before joining, explain that other members can see the person's group profile and that each location share is optional. |
| Group map | Keep the usual map and bottom bar. Show only the group's members while its filter is active, with a clear way back to **All Friends**. Only members who already share with the viewer appear on the map. Other members appear in the roster with a simple status. |
| Group details | List owner, members and pending invitations visible to the owner. Owners can rename, invite, remove, revoke an invite or disband the group. Members can leave. Open the usual friend card to manage an individual share. |

The first version has one owner and keeps ownership fixed. Document that the owner can disband the group. Ownership transfer can follow once two-device tests cover retries and stale membership updates.

Joining, inviting and removing members never toggles a direct share. A removed member loses access to future group updates when clients process the removal. A direct share still works until its owner turns it off. A member who has left should need a fresh invitation. In version one the group itself grants no location access, so a delayed roster update cannot open a new sharing path.

**Protocol.** Send invitations, acceptance, roster snapshots and removals through the existing encrypted person-to-person inbox. Use an opaque group ID and invitation ID, and authenticate each role against the envelope sender. The owner applies accepted invitations and distributes a versioned roster only to accepted members. Clients ignore stale revisions, persist removal tombstones and deduplicate by message ID. Retry failed deliveries without reissuing consent. Keep private group state in encrypted account backup. Legacy clients ignore the new types. Joining and receiving group updates requires compatible Amidst clients.

## Places and geofences

Start with a person creating places for **their own phone**, then selecting who receives alerts. This covers the family use case of letting someone know you've made it home. Requests to monitor someone else's phone can come later with a separate acceptance flow.

| Screen | Layout and actions |
| --- | --- |
| Places | Open **Places** from the map's actions. List the user's saved places with a small map icon, name and an on/off status. **Add Place** opens the editor. |
| Add or edit place | Search or drop a pin, show its radius on the map, then name it. Offer compact radius choices and separate **Arrives** and **Leaves** toggles. **Notify** lists existing friends you already share with. Start with none selected. The save summary names the recipients and the selected events. |
| Permission and status | Request background location when the user enables a place. Show whether the place is active, paused or needs permission. If monitoring is unavailable, keep the saved place so the user can enable it later. |
| Activity | Add a recent **Activity** tab alongside Requests for received place events. Display the person, place label, arrival or departure, and occurrence time. Use a generic lock-screen alert. Keep a short event list rather than a map of past movement. |

Detect transitions on the sharing phone. Establish the initial inside or outside state quietly. Ignore stale or inaccurate fixes, and use separate entry and exit thresholds so GPS drift does not cause repeat alerts. On iOS use Core Location region monitoring with a small initial place limit and room for the existing background tracking region. On Android, support the existing location feed so the GitHub build does not require Google Play Services. Events from that path can be delayed.

Persist outbound events locally with a stable ID and recheck that the place is enabled, the recipient is approved, and direct sharing still exists before retrying. The encrypted event needs the sender, place label, transition and occurrence time. The recipient does not need the geofence's coordinates or radius. Store configurations in the encrypted account backup, keep local detection state separate, and suppress repeat notifications during inbox catch-up. Until a push relay is available, an iPhone can show an alert only when iOS lets Amidst receive and process the event.

## Build and verification order

1. Build and test own-place creation, detection and encrypted delivery between both clients. Verify initial-state silence, boundary jitter, permission loss, offline retry, and revocation before sending.
2. Build group creation, invite acceptance, roster changes and the map filter. Verify reordered updates, removal and re-invite, cross-platform restore, and independent direct sharing. Check both platforms with legacy Zood contacts.
3. Verify locked-device arrival and departure delivery before advertising timely alerts. Exercise the app with an interrupted connection, denied notification permission, and after restarting. Verify the push relay separately when available.

## Screenshot storyboard

**Lead promise:** Private location sharing for families on iPhone and Android.

[Paralino's listing](https://apps.apple.com/us/app/paralino-private-gps-tracker/id6736908747) connects features to familiar tasks such as family check-ins and travel. Amidst can use the same concrete approach with its own product and imagery. Lead with the map and the family scenario. Use open source and end-to-end encryption as reasons to trust the app.

| Proposed headline | Screenshot |
| --- | --- |
| **See if they made it home** | Light Central Park map with three fictional people and an open friend card. The map and names should read at thumbnail size. |
| **One map. iPhone and Android.** | Continue the Central Park map colors across the seam. Use actual iPhone UI in the App Store gallery and show both devices side by side on the landing page. |
| **Choose who can see you** | Show an actual friend card with the sharing control. The caption can explain that friend-to-friend locations are end-to-end encrypted and the source code is public. |
| **Share for just this trip** | Dark highway map with a fictional traveler and the timed-sharing panel. Explain in longer copy that anyone with the timed link can view it while the share is active. |
| **Give each group its own map** | Future tile showing the shared group filter and roster. Use it once shared groups ship. |
| **Get a heads-up when they arrive** | Future tile showing the opt-in place settings and a received arrival event. Use it once place alerts ship. Describe delivery according to the tested background behavior. |

Use **no subscription** in the landing-page or description copy if it still applies at launch. Keep screenshot captions focused on the feature shown. Avoid claiming location history, instant delivery or support for old clients that the app has not verified.

### The split-phone effect

It's a panoramic App Store screenshot composition, also called a device spanning adjacent frames. Place a phone mockup over the seam of a two-tile canvas and export the canvas as two individually sized images. One tile gets the left edge of the phone and the next gets the right. [Launch Shots calls this Frame Extension](https://www.launchshots.com/). It can also be built manually with two export slices on a single design canvas.

For Amidst, let the light Central Park map bleed from tile one into tile two and use a tilted foreground phone to cross the seam. Keep the main app screen and headline readable within tile one, and give tile two its own readable claim and real UI. Preview the gap between tiles and review each tile by itself. The App Store can surface only the first few screenshots in search, and Apple asks for screenshots that show the actual app in use. Keep the dark highway slide independent so the color change feels intentional. [Apple product page guidance](https://developer.apple.com/app-store/product-page/) · [Apple screenshot requirements](https://developer.apple.com/help/app-review/guideline-reference/2-3-3-screenshots/)
