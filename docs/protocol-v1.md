# Sada peer protocol v1 (text-only draft)

Status: initial contract for implementation; not yet validated on devices.

## Transport-independent envelope

Messages are UTF-8 JSON objects with a required integer `v: 1` and a `type` discriminator. Transport framing is separate: implementations must impose a maximum frame size and support chunking only if later required.

### Post

```json
{
  "v": 1,
  "type": "post",
  "id": "immutable-random-id",
  "author_token": "installation-scoped-random-token",
  "kind": "text",
  "text": "Post body",
  "created_at": "2026-01-01T12:00:00.000Z",
  "expires_at": "2026-01-02T12:00:00.000Z",
  "hop_count": 0,
  "max_hops": 8
}
```

### Comment

```json
{
  "v": 1,
  "type": "comment",
  "id": "immutable-random-id",
  "post_id": "parent-post-id",
  "author_token": "installation-scoped-random-token",
  "text": "Comment body",
  "created_at": "2026-01-01T12:05:00.000Z",
  "hop_count": 0,
  "max_hops": 8
}
```

## Validation

- Reject unknown protocol versions and message types.
- Reject empty text and text exceeding the MVP limit of 2,000 Unicode characters.
- Reject invalid timestamps, negative hop counts, and hop counts greater than max_hops.
- Apply a conservative maximum encoded message size at the transport boundary.
- Expired messages are not displayed or relayed.
- Deduplicate posts and comments independently by immutable ID.

## Comment numbering

The UI label is not transmitted as authoritative identity. Each device derives the visible number from the accepted comment order for that post. For deterministic convergence across peers, v1 sorts comments by `created_at` (UTC), then by immutable `id` as a tie-breaker, and assigns 1-based numbers. This means a late-arriving earlier timestamp can change displayed numbering; clients should refresh the labels when the thread changes.

## Relay

A peer stores each valid unseen message before attempting to relay it. A forwarded message increments `hop_count`; it must not alter the message ID, author token, body, or original timestamps. Do not relay when `hop_count >= max_hops` or the expiry time has passed.

## Privacy caveat

The author token is pseudonymous metadata, not a real identity. It may allow the same app installation to be correlated across posts. Do not expose it in the interface. Future protocol review must consider token rotation, abuse prevention, and metadata leakage before public release.
