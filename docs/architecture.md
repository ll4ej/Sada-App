# Sada architecture (initial)

## Product constraints

1. Offline-first: no central server participates in peer discovery, post delivery, or comment delivery.
2. Anonymous UI: the post author is rendered as `OP`; comment authors are rendered using a number scoped to that post.
3. Text-only MVP. Images and other media are explicitly out of scope for v1.
4. Every participating device should automatically store and relay eligible unseen posts when the operating system allows the app to run.
5. Shared domain rules and wire format; platform-specific transport adapters.

## Proposed layers

- **Presentation (Flutter):** feed, post composer, thread view, settings and connectivity status.
- **Domain:** posts, comments, validation, expiry, deduplication and relay policy.
- **Local persistence:** durable post/comment store, a pending-comment queue for comments that arrive before their parent post, and a seen-message index. Pending comments attach automatically when the parent post arrives.
- **Wire protocol:** versioned UTF-8 JSON envelope for the first text-only prototype.
- **Platform adapters:** native iOS and Android discovery/transport implementations exposed to Dart through platform channels or a federated plugin boundary.

## Identity and numbering

- Each installation creates a cryptographically random local author token.
- The token is protocol metadata only; never display it as a profile or public handle.
- A comment's visible number is assigned in the context of its post, based on the first accepted appearance of that installation's comment in that thread.
- A person's number may differ between posts.
- This is pseudonymous, not strong identity verification: reinstalling the app or using another device can create a different token. Avoid claiming that a person is uniquely identified.

## Relay policy

- Deduplicate by immutable message ID.
- Reject malformed, oversized, expired, or unsupported-version messages.
- Relay only unseen valid messages while hop count is below the configured maximum.
- Increment hop count on forwarding; preserve original creation and expiry timestamps.
- Apply per-peer rate limits and bounded queues before enabling real-world relay.
- Comments must also have immutable IDs and deduplication; numbering must be deterministic under concurrent arrival. The v1 protocol document defines the initial ordering rule.

## Platform reality

iOS and Android do not provide identical background execution guarantees. A Flutter UI does not remove those restrictions. The native adapters must be prototyped and tested on physical devices before promising continuous background relay. In particular, test foreground, background, screen-locked, force-quit, Bluetooth-off, and permission-revoked cases separately.

## Delivery plan

1. Shared data contracts and tests.
2. Local persistence and feed/thread UI.
3. Foreground peer discovery and transfer on Android and iOS.
4. Cross-platform interoperability tests.
5. Background relay experiments and documented limitations.
6. Release packaging for App Store and Google Play.
