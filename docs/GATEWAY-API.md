# Relay gateway API (contract between the HomeLabber relay and the phone app)

Status: contract v1, written in WP1.1. Spec: `PLAN.md` section 4. Both codebases follow this file; change it only together with
`Packages/InboxCore/Tests/Vectors/` (regenerate with `node tools/vectors/make-vectors.mjs`; `--check` fails on drift). The generator's
functions are the reference for sections 3 to 6. All JSON is UTF-8. Times: `ts`/`expires`/`muteUntil` are Unix **seconds**; fields
named `...Ms` or `serverTime` are **milliseconds**.

## 1. Conventions

- Base path `/api/relay/v1`. HTTPS only, home network and Tailscale only.
- Device routes send `Authorization: Bearer hlnr_...`. The token belongs to exactly one device id; a call for another device id is `403 forbidden`.
- Errors: HTTP status plus `{"error":{"code":"<code>","message":"<plain words>"}}`. `429` and `503` carry `Retry-After` (seconds).

| Code | HTTP | Meaning |
|---|---|---|
| `bad_request` | 400 | malformed JSON or a field out of range |
| `unauthorized` | 401 | missing or unknown token |
| `forbidden` | 403 | token belongs to another device |
| `pairing_invalid` | 403 | code unknown, used or expired (one code on purpose: no oracle) |
| `not_found` | 404 | no such device (or removed) |
| `payload_too_large` | 413 | body over 64 KB |
| `unprocessable` | 422 | well-formed but refused: `origin_mismatch`, `bundle_not_allowed`, `too_many_topics` (more than 150), `invalid_token_format`; the specific reason is in `error.reason` |
| `rate_limited` | 429 | pairing 5/min per address, test 6/min per device |
| `relay_disabled` | 503 | the relay switch is off |
| `relay_unconfigured` | 503 | the relay has no `ntfy-relay` connection yet |
| `ntfy_unavailable` | 503 | a topic check could not reach ntfy; `Retry-After: 30`, nothing was stored |

## 2. Routes

### `POST /pair` (no token; pairing code)
Request `{"code":"ABCD-EFGH","deviceId":"<uuid>","deviceName":"Nitin's iPhone"}` (code is case-insensitive, dash optional; 8 characters of
`ABCDEFGHJKMNPQRSTUVWXYZ23456789`). Single use, valid 10 minutes, 5 attempts per minute per address.
Reply `200 {"deviceId":"<uuid>","token":"hlnr_...","allowedTopics":null | ["media","backup-*"]}`. The token is shown once. The device id is kept in the spelling sent (it is part of every sealing AAD and notification id) and echoed back; the relay compares ids case-insensitively. Pairing an already
paired device id issues a new token and revokes the old one. A phone that wants to **keep** its subscriptions and journal must send its current `Authorization: Bearer hlnr_...` header with the pairing request; without a valid token for that same id the relay starts a fresh record (no topics, no journal, sequence numbers from 1) and the phone registers again. A stale or foreign token on `/pair` is simply ignored.

### `PUT /devices/{id}` (device token): whole registration, idempotent
```
{ "revision": 12,                      // rising integer; a lower or equal one than stored is ignored (applied:false)
  "appVersion": "1.0 (104)",
  "bundleId": "net.nateshome.pulser",  // must be in the relay's allowed list
  "name": "Nitin's iPhone",            // optional
  "apple": { "token": "<hex 32-200>", "environment": "production" | "development" } | null,
  "permissions": { "alerts": true, "timeSensitive": true, "criticalEntitlement": false, "critical": false },
  "sealing": { "key": "<base64url, 32 bytes>", "keyId": "k1" },    // keyId [A-Za-z0-9_-]{1,32}
  "ntfyOrigin": "https://ntfy.nateshome.net",                      // must equal the relay's ntfy-relay origin
  "topics": ["media", "backup"],                                   // [A-Za-z0-9_-]{1,64}, at most 150
  "rules": <rule table, section 5> }
```
Max body 64 KB. `apple: null` or `permissions.alerts:false` sets the phone `disabled` (events still journalled as held).
A changed Apple token raises the token generation; the same token on another device row removes that row.
A changed `sealing.key` (with a new `keyId`; the same `keyId` with different key bytes is `422 key_id_reused`) takes effect for every push sealed from then on; the relay seals at send time and keeps no previous key, so the phone keeps the old key for pushes already at Apple.
Each topic is checked with ntfy (`GET <origin>/<topic>/auth` with the relay's token) and against the pairing's allowed patterns.
Reply `200`:
```
{ "applied": true, "revision": 12, "accepted": ["media"], "rejected": [{"topic":"x","reason":"denied|pattern|invalid"}],
  "highSeq": 1042, "serverTime": 1800000000123 }
```
If ntfy cannot be asked about any topic the relay answers `503 ntfy_unavailable` with `Retry-After: 30` and keeps the previous registration unchanged (the revision is not consumed): retry later with the same body.
A registration is bound to the ntfy origin it names; if the relay's ntfy server changes, the phone must register again before anything is delivered from the new server.

### `GET /devices/{id}/journal?after=<seq>&limit=200` (device token)
Entries with `s > after`, ascending, at most `limit` (default and maximum 200), pushed or held, each sealed (section 4) with the current key. Journal entries are never size-shortened (no `tr`), and held rows are sealed with `lv: "passive"`.
```
{ "entries": [ { "s": 1043, "e": "<event id>", "d": "push" | "hold", "st": "queued|sending|sent|failed|expired|superseded|held",
                 "k": "k1", "v": 1, "n": "<b64url>", "c": "<b64url>" } ],
  "highSeq": 1050, "oldestSeq": 900, "more": false, "serverTime": 1800000000123 }
```
`oldestSeq` is the first sequence still kept (7 days); an `after` older than `oldestSeq - 1` means history was lost before it.

### `POST /devices/{id}/receipts` (device token)
`{"contiguous": 1042, "items":[{"s":1042,"e":"<event id>","at":1800000000456,"via":"push|journal|stream|tail"}]}` (at most 500 items).
Reply `{"ok":true,"acked":1042}`. `acked` never goes down.

### `POST /devices/{id}/test` (device token)
`{"level":"passive|active|timeSensitive|critical","title":"...","message":"..."}` (all optional; level defaults `active`, clamped by permissions).
Goes through the normal journal and send path as topic `pulser-test`. Reply `{"queued":true,"seq":1051}`. 6 per minute.

### `DELETE /devices/{id}` (device token)
Forgets the phone: state `removed`, queued rows cancelled, token revoked. Reply `{"ok":true}`.

### `GET /devices/{id}/status` (device token)
```
{ "enabled": true, "serverTime": 1800000000123, "ntfyConnected": true,
  "device": { "id":"<uuid>","name":"...","state":"active|disabled|removed","appVersion":"...","bundleId":"...","topics":9,
              "lastSeenAt":1800000000123,"highSeq":1050,"ackedSeq":1042,"queued":0,"lastSentAt":1800000000100,"lastError":null } }
```
`lastError` is a reason code only (for example `BadDeviceToken`), never text of a message.

### Web routes (signed-in session only; no token reaches them)
`GET /api/relay/status`, `PUT /api/relay/config {"enabled":bool,"allowedBundleIds":[...]}` (default `["net.nateshome.pulser"]`),
`POST /api/relay/pairing {"allowedTopics":[...]?}` → `{"code":"ABCD-EFGH","expiresAt":...}` (shown once),
`DELETE /api/relay/devices/{id}`, `POST /api/relay/devices/{id}/test`.

## 3. Identifiers

- Event id = ntfy `id`. Logical id = ntfy `sequence_id` if present, else `id`, scoped to (origin, topic). Origin = scheme://host[:port], lower case, no trailing slash.
- Notification id = first 32 hex of SHA-256 of the UTF-8 string `deviceId \n origin \n topic \n logicalId` (newline-joined; the plan's `+`
  would let topic `a` + id `bc` collide with `ab` + `c`). It is the `apns-collapse-id` and the on-device notification identifier.
- Thread id = first 16 hex of SHA-256 of `origin \n topic`.
- Vectors: `ids.json`.

## 4. Sealed push v1

Push body (the HTTP/2 request body to Apple). Key order is fixed; no whitespace; non-ASCII is raw UTF-8:
```
{"aps":{"alert":{"body":"New notification"},"mutable-content":1,"interruption-level":"<level>","relevance-score":<n>,
        "thread-id":"<16 hex>","sound":<sound>},
 "v":1,"s":<seq>,"k":"<key id>","n":"<nonce>","c":"<ciphertext+tag>"}
```
| Level (plan) | `interruption-level` | `relevance-score` |
|---|---|---|
| passive | `passive` | 0 |
| active | `active` | 0.5 |
| timeSensitive | `time-sensitive` | 1 |
| critical | `critical` | 1 |

`sound` is omitted for passive or no sound; a string for others; for critical `{"critical":1,"name":"<name>","volume":1}`.
`delete` and `clear` events are background pushes: `{"aps":{"content-available":1},"v":1,"s":..,"k":..,"n":..,"c":..}`
(headers `apns-push-type: background`, `apns-priority: 5`, `apns-collapse-id` = notification id).

- Cipher AES-256-GCM, 12-byte random nonce per encryption, 16-byte tag appended to the ciphertext. `n` and `c` are base64url, no padding.
- Authenticated data (UTF-8, not encrypted): `1|<device id>|<s>|<k>`. Device id is written exactly as the phone sent it.
- Plaintext: compact UTF-8 JSON, keys in the order of the table below, absent or empty fields omitted.

| Key | Meaning | Source (ntfy field) | Type |
|---|---|---|---|
| `e` | event id | `id` | string |
| `t` | topic | `topic` | string |
| `l` | logical id | `sequence_id` or `id` | string |
| `ts` | event time | `time` | int seconds |
| `ti` | title | `title` | string, omitted if empty |
| `m` | message | `message` | string, omitted if empty |
| `p` | priority | `priority` (default 3) | int 1..5 |
| `tg` | tags | `tags` | [string], omitted if empty |
| `cl` | click URL | `click` | string |
| `ic` | icon URL | `icon` | string |
| `ct` | content type | `content_type` | string |
| `ac` | actions | `actions` | ntfy action objects as received |
| `at` | attachment | `attachment` | `{name,type,size,expires,url}` (present keys only) |
| `x` | expiry | planner `expires` | int seconds |
| `lv` | effective level | planner | `passive|active|timeSensitive|critical` |
| `la` | late flag | planner | `true`, omitted otherwise |
| `tr` | truncated flag | size loop | `true`, omitted otherwise |
| `ev` | event kind (added in WP1.1) | `event` | `delete` or `clear`; omitted for messages |
| `tl` | tail (WP5.3, reserved) | relay | `[[seq,eventId,topic,priority,title<=60 chars]]`, at most 5, newest first |

The phone ignores keys it does not know. Held journal entries are sealed the same way with `lv` the level the phone would have had (`passive` if none).

**Size.** Build the final serialized body, measure its UTF-8 bytes; while over **4000** (Apple's limit is 4096) change one thing and rebuild:
1. drop `tl`; 2. shorten `m` by `ceil(over*3/4)+1` code points (drop it if that empties it), set `tr`; 3. drop `ac`, set `tr`; 4. drop `cl` and `ic`, set `tr`;
5. cut `ti` to 100 code points, set `tr`. With `tr` the phone fetches the full event from ntfy by event id when at home.

Key rotation: a new key id; the relay keeps the previous key until every push sealed with it has expired (24 h at most).
Vectors: `seal.json` (fixed key and nonce; exact `n`, `c` and full `body`, incl. oversized cases).

## 5. Rule table and planner

```
{ "version": 1,
  "defaults": { "1": {"level":"passive","sound":null}, ... "5": {"level":"timeSensitive","sound":"urgent"} },   // optional entries
  "topics": { "<topic>": { "muteUntil": 1800003600 | null, "priorities": { "2": {"level":"active","sound":"chime"} } } } }
```
`level` is `none` | `passive` | `active` | `timeSensitive` | `critical`; `sound` is a name (`[A-Za-z0-9._-]{1,64}`, else `default`) or `null`.
Built-in defaults: 1,2 passive/none; 3 active/default; 4 timeSensitive/default; 5 timeSensitive/urgent.

Planner `plan(event, rules, permissions, now)` → `{decision:"hold", reason}` or `{decision:"push", level, sound, late, expires}`; first match wins:
1. `permissions.alerts` false → hold `disabled`. 2. event `expires` <= now → hold `expired`. 3. age (now − time) > 12 h → hold `stale`.
4. topic `muteUntil` > now → hold `muted`. 5. entry = topic override for the priority, else phone default, else built-in (priority outside 1..5 counts as 3);
`none` → hold `rule`. 6. `critical` needs `criticalEntitlement` and `critical`, else becomes `timeSensitive`; `timeSensitive` needs `permissions.timeSensitive`, else `active`.
7. age > 15 min → `late:true`, level `passive`, no sound. Passive never has a sound. 8. `expires` = min(event `expires`, now + 24 h).
Only `message` events are planned. `delete`/`clear` are always pushed (background, level `passive`, expiry now + 24 h). Vectors: `planner.json`.

## 6. Apple headers (alert)
`apns-push-type: alert`, `apns-priority: 10`, `apns-topic` = bundle id, `apns-collapse-id` = notification id, `apns-expiration` = the row's absolute expiry.
