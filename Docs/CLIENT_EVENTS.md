# Client events

## Friend request alerts

Both clients present a generic local notification after successfully saving a newly visible incoming friend request in the background. Opening the notification opens Requests. The notification contains no sender name or location. An existing request's profile update does not generate another alert. When the inbox becomes empty or the account signs out, the client removes the notification.

Open Settings → Notifications to enable alerts. Android can receive new requests while its existing Live Requests foreground service is connected. iOS can alert when an existing socket or a background catch-up receives the request. Local notifications do not wake either app to fetch messages. The fork still uses Zood's existing encrypted inbox and does not register tokens with Zood's push provider.

## Places and shared groups

See the [screen layouts and launch storyboard](GROUPS_PLACES_LAUNCH.md).

[Paralino's place processing](https://paralino.com/architecture/#place-alerts-privacy) separates detection, delivery, and presentation. Its [direct Android client](https://github.com/paralino/paralino/blob/29c636b4f937f3237686861c911cece2b4e49f84/androidApp/src/direct/java/app/paralino/android/tracking/geofence/GeofenceManager.kt) does not register Google geofences. Its documented delivery service is independent of detection.

For Amidst, detect transitions on the phone sharing its location. The person using that phone must approve each place and its recipients. Use an initial sample to establish state quietly, reject stale or inaccurate samples, and persist transition state before retrying delivery. Queue an encrypted event with a stable ID for each approved recipient. Keep place coordinates and event details out of push data. Before sending queued events, recheck that sharing remains enabled and the recipient is still authorized. On Android without Play Services, use the existing location feed and allow for delayed transitions.

A shared group is a roster distinct from a private friend folder. The creator can manage membership. Each recipient explicitly accepts, and group membership grants no location access by itself. Start with existing person-to-person sharing permissions and keep a direct share independent of membership. A client protocol needs stable group IDs, authenticated owner updates, monotonically increasing revisions, durable invites, and a rule for invalidating membership on removal. Legacy Zood clients should ignore the new messages. Use the existing encrypted inbox for delivery and account backup for restoring state, with no new Zood endpoints.

Reliable iOS delivery while the app is suspended needs an Amidst APNs provider. The provider can send a generic push after an authorized event and leave the event itself in the encrypted inbox. Local alert presentation can remain the fallback.
