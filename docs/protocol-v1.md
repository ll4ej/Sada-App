# Sada peer protocol v1 (text-only)

Status: wire-format contract for the current Flutter domain models. Bluetooth
transport and device-to-device delivery are not implemented yet.

## Frame encoding

Each frame is one UTF-8 JSON object. The current codec enforces a maximum
encoded frame size of 16 KiB. Version is the integer `v: 1`; the discriminator
is `kind` (not `type`). Transport adapters must preserve the exact bytes or
decode and re-encode without changing immutable message fields.

## Post frame

```json
{
  "v": 1,
  "id": "immutable-random-id",
  "author_token": "installation-scoped-random-token",
  "kind": "text",
  "text": "Post body",
  "created_at": "2026-12-27T12:00:00.000Z",
  "expires_at": "2026-12-28T12:00:00.000Z",
  "hop_count": 0,
  "max_hops": 8
}
```

## Comment frame

```json
{
  "v": 1,
  "kind": "comment",
  "id": "immutable-random-id",
  "post_id": "parent-post-id",
  "author_token": "installation-scoped-random-token",
  "text": "Comment body",
  "created_at": "2026-12-27T12:05:00.000Z",
  "hop_count": 0,
  "max_hops": 8
}
```

Comment relay fields default to 0 and 8 when decoding older v1 comments
without those fields. New senders should always include them.

## Validation and limits

- Reject unknown versions and mismatched frame kinds.
- Posts: non-empty text up to 2,000 characters.
- Comments: non-empty text up to 1,000 characters.
- Reject empty frames, frames over 16 KiB, invalid JSON, and invalid envelopes.
- Reject negative hop counts, max_hops below 1, or hop_count above max_hops.
- Posts are expired when current UTC time is at or after expires_at.
- A comment is relay-eligible only while its parent post is valid and both
  comment and parent remain below their hop limits.
- Persist and deduplicate each unseen message by immutable ID before relay.

## Relay behavior

A relay must preserve id, author_token, body, and original timestamps. It
increments hop_count by exactly one in the forwarded copy. It must not forward
expired posts, comments whose parent is expired/missing, or messages at their
hop limit. The local receiver should save valid messages before scheduling
outbound relay. Pending comments may be stored until their parent post arrives,
but must not be relayed until the parent is known and valid.

## Comment numbering

Visible numbers are derived locally per post; they are not transmitted as
identity. Sort accepted comments by created_at in UTC, then immutable id as a
tie-breaker, and assign 1-based numbers. A late-arriving earlier comment can
change the displayed sequence.

## Privacy and platform constraints

author_token is pseudonymous installation metadata, not verified identity.
Never show it in the UI. BLE discovery and background delivery behavior must
be validated on physical iOS and Android devices. In particular, iOS background
execution restrictions mean continuous relay cannot be promised when an app is
suspended or terminated.
