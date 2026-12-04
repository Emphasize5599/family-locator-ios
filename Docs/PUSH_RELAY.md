# Amidst push relay

A small PHP service at `https://amidst.sanzone.net` that lets one Amidst phone wake another, on any platform,
through the push service the receiver chose. It follows the Zood API's conventions so the apps reuse what they
already have: Zood user IDs and keys, `crypto_box`, base64 for binary data in JSON, and user IDs as hex in paths.

Zood's own server (`api.zood.xyz`) still stores and delivers every message. The relay only rings the doorbell.

## What it can and can't see

| The relay knows | The relay never sees |
| --- | --- |
| Each registered phone's Zood user ID, push service and push token | Names, usernames, locations, message contents |
| That user A asked to wake user B, and when (Zood's server knows this too) | Who is friends with whom (it never gets a friend list) |

Message envelopes pass through in memory and are never stored or logged.

## Notification choices (in the apps)

| Platform | Choice | Service | Notes |
| --- | --- | --- | --- |
| iPhone | Apple Push | `apns` (+ `apns-location`) | The only iPhone choice. A friend's Refresh wakes the phone and gets its location with Amidst closed (Location Push Service Extension, needs "Always" location). |
| Android (Play build) | **Google** (default) | `fcm` | Firebase Cloud Messaging. |
| Android (both builds) | **UnifiedPush** | `unifiedpush` | Libre: through a distributor app the user installs (for example ntfy). Default on the GitHub build when a distributor is present. |
| Android (both builds) | **Off** | none | Today's behaviour: the always-connected Live Requests service. |

Choosing **Off** on Android deletes that phone's registration from the relay. An iPhone always registers.

## Authentication: Zood keys, no passwords

The relay has its own `crypto_box` key pair, published by `GET /v1/relay`. Each request carries a proof:

```
X-Amidst-User:  <hex Zood user ID of the caller>
X-Amidst-Proof: <base64(nonce)>.<base64(crypto_box(statement, nonce, relayPublicKey, callerSecretKey))>
statement     = "<METHOD> <path> <unix seconds> <base64(sha256(body))> <base64(16 random bytes)>"
```

The relay fetches the caller's public key from Zood (`GET https://api.zood.xyz/1/users/<hex id>`, cached for a
day), opens the box with its secret key, and checks:
- the method, path and body hash match this request;
- the time is within 5 minutes;
- the 16-byte request ID hasn't been seen in the last 10 minutes (replay protection).

Opening the box proves the caller holds that Zood account's secret key. No user's Zood password or access token
ever reaches the relay.

Zood only answers `/users/<id>` with an access token, so the relay has its own Zood account (created once with
`php Relay/tools/create-zood-account.php`). It signs in with Zood's challenge protocol using that account's secret
key, caches the token for 6 hours, and signs in again when Zood returns 401. The account file lives in the data
folder as `relay-zood.json` (`username`, `secret_key`); the full copy, with its password, stays in
`~/.config/amidst-stores/relay-zood.json`. Zood's JSON is snake_case (`public_key`).

The host's IIS only hands GET and POST to PHP; PUT and DELETE get 405 from the static file handler. The apps send
them as `POST` with `X-HTTP-Method-Override: PUT|DELETE`. The proof signs the real method, so the header can't
turn one request into another.

## Endpoints

All bodies are JSON. Errors are `{"error": "<code>", "message": "…"}` with a 4xx/5xx status.

### `GET /v1/relay`
No proof needed. Returns `{"publicKey": "<base64>", "services": ["apns", "apns-location", "fcm", "unifiedpush"], "version": 1}`.

### `PUT /v1/users/{userId}/devices/{deviceId}`
Registers or replaces one phone. The caller must be `{userId}`. `deviceId` is a random 16-byte hex ID the phone
generates once.

```json
{ "service": "apns", "token": "<hex APNs token>", "environment": "production",
  "locationToken": "<hex APNs location-push token, optional>" }
{ "service": "fcm", "token": "<FCM registration token>" }
{ "service": "unifiedpush", "endpoint": "https://ntfy.example/upXYZ…" }
```

A user may have up to 5 devices. Returns `204`.

### `DELETE /v1/users/{userId}/devices/{deviceId}`
Removes a phone (sign-out, or switching to Private/Off). Returns `204`.

### `POST /v1/users/{recipientId}/wake`
Asks the relay to wake every registered phone of `{recipientId}`. The caller is the sender. Any signed-in Zood user
may wake anyone, as with Zood's inbox (friend requests come from strangers), but it's rate-limited.

```json
{ "kind": "message", "envelope": { "id": 123, "cipherText": "<base64>", "nonce": "<base64>", "sentDate": 1764700000 } }
{ "kind": "live-request" }
```

`envelope` is the Zood message the sender just sent to the recipient's inbox (same shape as Zood's socket
`PushNotification`, already end-to-end encrypted). It is optional and dropped if it would make a push too large;
the receiving app then fetches its inbox from Zood as usual.

| Receiver's service | `kind: message` | `kind: live-request` |
| --- | --- | --- |
| `apns` | Alert push with `mutable-content: 1` and a generic "New activity in Amidst" text; the envelope rides in the payload, and the `AmidstNotifications` Notification Service Extension decrypts it on the phone and replaces the text with a specific one naming the friend (`Shared/FriendNotificationText.swift`). Without an envelope it still names the sender, looked up by `senderId`. | Location push to `locationToken` (topic `com.bensanzone.amidst.location-query`, push type `location`) if registered; otherwise a background push (`content-available: 1`). |
| `fcm` | High-priority data message carrying the envelope. | High-priority data message `{"kind": "live-request"}`. |
| `unifiedpush` | `POST` to the endpoint with the same JSON. | Same, `{"kind": "live-request"}`. |

Returns `{"delivered": <phones reached>, "devices": <phones registered>}`. A dead token (APNs 410, FCM
`UNREGISTERED`, UnifiedPush 404/410) is deleted.

**Rate limits:** per sender→recipient pair 30 wakes per 10 minutes, per sender 300 per hour, and per recipient
120 per 10 minutes across senders. Over the limit:
`429` with `Retry-After`. Apple also limits location pushes to about 360 per phone per day.

## Server layout (Plesk on Windows / IIS, FTP only)

```
<site root>/          web root: index.php (the only entry point), web.config (rewrite to index.php, block everything else)
<site root>/../amidst-relay-data/   outside the web root where possible; otherwise a folder web.config denies
    relay.sqlite        devices, seen request IDs, rate-limit counters
    relay-keypair.json  the relay's crypto_box key pair, created on first run
    relay-zood.json     the relay's own Zood account (username + secret key) for public-key lookups
    apns.p8, fcm.json   push credentials (uploaded by FTP, never committed)
    config.php          key IDs, team ID, bundle ID, FCM project ID
    relay.log           errors only; no tokens, IDs or envelopes
```

Deployment follows update → configure → harden: upload and update the code, configure credentials and check each
service, then harden (deny the data folder, remove any test pages, tighten headers and limits).

## Code and tests

The relay is in `Relay/`: `public/index.php` and `public/web.config` are the web-facing files, and `src/` holds the
logic (`Auth`, `Store`, `Relay`, and the APNs/FCM/UnifiedPush senders in `Pushers.php`). Copy `config.example.php` to
`config.php` on the server; `config.php` and `data/` are git-ignored.

Production UnifiedPush endpoints must use a public HTTPS hostname on port 443 with a public IPv4 address.
The relay resolves them again at delivery and pins curl to the validated addresses. Keep the relay configuration,
SQLite database, keypair and log outside the document root. When updating the code over FTPS, preserve those files
and verify that `GET /v1/relay` returns the same public key after deployment.

`php Relay/tests/run.php` (PHP 8.2 with sodium, curl and pdo_sqlite; `brew install php@8.2`) starts the relay and
pretend Zood, APNs, Google OAuth, FCM and UnifiedPush servers on localhost with throwaway keys. It checks every
delivery path, the APNs ES256 and Google RS256 signatures, dead-token cleanup, rate limits, and the security checks
(impersonation, replays, tampered or stale requests, unsigned calls, log contents).

The real APNs key (topic-specific, production) was confirmed against Apple for both `com.bensanzone.amidst` and
`com.bensanzone.amidst.location-query`, and the FCM service account (`amidstpush`, Cloud Messaging only) against
Google, using made-up device tokens so nothing was delivered.
