# Migration guide

This document provides guidance on migrating to newer versions of `rokt-ux-helper-ios`.

## Response-wide placement count, decode, and text budgets

Selection responses now enforce response-wide limits across placements in addition to existing per-placement limits:

- **16-placement ceiling**: at most 16 placements are decoded or rendered per response; trailing placements beyond 16 are omitted.
- **Aggregate decode budgets**: response-wide ceilings apply across placements for expanded layout cost (16,384 units), dropdown option work (524,288 units), layout schema JSON bytes (16 MiB), and `DataImage` key lookups (65,536 lookups). Schema byte and image lookup work from rejected placements counts toward the response-wide totals. Placements that exceed an aggregate decode budget are skipped while earlier valid placements remain renderable.
- **Shared generated-text budget**: placeholder expansion shares one 1,048,576 UTF-16 unit growth budget across all rendered placements in a response; text that exceeds the remaining shared allowance is truncated and emits a diagnostic warning.

Responses that hit these ceilings will omit placements over the cap or aggregate decode budgets, or truncate generated text. To stay within the limits, reduce the number of placements per response or reduce layout schema and generated text volume across placements.

## DataImage key length and lookup limits

Compatible dependency updates pick up stricter decode-time limits for `DataImage` image keys:

- **256-byte key ceiling**: each `DataImage` `imageKey` (and each creative image map key compared by a carousel) must be at most 256 UTF-8 bytes.
- **16,384-lookups-per-placement ceiling**: decode-time `DataImage` key resolution across all slots in a placement is capped at 16,384 dictionary lookups.

Exceeding either limit drops the affected placement during decoding (other valid placements in the same response continue to decode). To stay within the limits, use shorter pipe-delimited fallback key lists or reduce the number of catalog or template `DataImage` lookups per placement.

## Default remote image loader bounds and HTTPS requirement

When no custom `RoktUXImageLoader` is configured, the default remote image loader now
requires `https://` URLs (including redirect targets) and enforces resource limits before
displaying a downloaded image:

- **Scheme:** `https://` only (`http://` URLs are rejected even when the host app permits
  them through App Transport Security exceptions).
- **Download size:** 10 MiB maximum per response.
- **Redirects:** 5 redirects maximum.
- **Total transfer duration:** 120 seconds maximum per download from transfer start
  (non-resetting deadline, even when response chunks continue arriving within the idle
  stall timeout).
- **Decoded image area:** 16,777,216 pixels maximum (`4096 x 4096` equivalent total area).

Images that violate these limits fail to load, are not rendered, and standalone image
components collapse.

### Migration options

- Serve remote images and any redirect targets over `https://` within the 10 MiB download
  size, 5-redirect, 120-second total transfer duration, and 16,777,216-pixel area limits.
- Or configure a host image loader via `RoktUXConfig.Builder().imageLoader(_:)` with a
  custom `RoktUXImageLoader` implementation if your app requires different transport,
  sizing, or longer transfer duration behavior.

```swift
let config = RoktUXConfig.Builder()
    .imageLoader(customImageLoader)
    .build()
```

## Migrating to the LayoutFailure reason API

`RoktUXEvent.LayoutFailure` now includes `sessionId` and a `reason` so partners can tell
**no offer returned** apart from **rendering / integration failures**.

Existing checks for `event is RoktUXEvent.LayoutFailure` continue to work. Switch on
`reason` when you need the split:

```swift
if let failure = event as? RoktUXEvent.LayoutFailure {
    switch failure.reason {
    case .noOffers:
        // Offers request succeeded but nothing to show — not an integration bug.
        // Share failure.sessionId with your account manager.
        break
    case .invalidResponse:
        // Experience response could not be decoded or mapped.
        break
    case .invalidSchema:
        // Layout schema failed validation/transform.
        break
    case .missingEmbeddedTarget:
        // Host app did not provide a LayoutLoader for the embedded selector.
        break
    case .presentationFailed:
        // Overlay/bottom sheet could not find a suitable view controller to present from.
        break
    }
}
```

| Reason                   | Meaning                                                     |
| ------------------------ | ----------------------------------------------------------- |
| `.noOffers`              | Response decoded but contained no renderable offers/layouts |
| `.invalidResponse`       | Response could not be decoded or mapped                     |
| `.invalidSchema`         | Layout schema validation/transform failed                   |
| `.missingEmbeddedTarget` | No `LayoutLoader` for the embedded placement target         |
| `.presentationFailed`    | Overlay/bottom sheet could not be presented                 |

Console logging (when enabled via `RoktUX.setLogLevel` / `RoktUXConfig`) appends
`| sessionId=<id>` on log lines that have a session in the current `RoktUX` instance,
and uses distinct messages for `.noOffers` versus rendering failures.

## Migrating to 2.0.0

Version **2.0.0** makes `SelectResponse` the single canonical response model. The raw
rendering entry points now decode the snake_case offers selection response directly,
and the legacy camel-case wire-response model tree has been removed. Rendering,
events, catalog and payment behaviour are unchanged — only the accepted input shape
and a handful of response model types are affected.

### Raw responses must be the snake_case selection response

`loadLayout(experienceResponse:)` (both overloads) and `parseExperience(_:)` now expect
the snake_case offers selection response (for example `session_id`, `session_token`,
`page_context`, `plugins[].plugin.config`, `outer_layout_schema`). Camel-case responses
from earlier versions are no longer accepted and will fail to decode. Direct and
server-to-server integrations should pass the response through unchanged rather than
re-serialising it.

### Removed response model types

The legacy wire-response types have been removed. They were only reachable when
decoding the old camel-case response and have no replacement — decode the snake_case
`SelectResponse` instead:

- `RoktUXExperienceResponse`
- `RoktUXS2SExperienceResponse`
- `RoktUXPlacementResponse`, `RoktUXPlacement`, `RoktUXPlacementContext`
- `RoktUXPage`, `RoktUXPageContext`
- `RoktUXOffer`, `RoktUXCreative`, `RoktUXSlot`

### `RoktUXParseResult` now carries the decoded response

`parseExperience(_:)` still returns a `RoktUXParseResult`, which now also exposes the
decoded `response: SelectResponse` alongside the existing `pageModel`. Render with
`pageModel` as before; use `response` for session-token and real-time-event handling.

> Note: `parseExperience(_:)`, `loadLayout(pageModel:)`, `RoktUXParseResult`,
> `RoktUXPageModel` and `SelectResponse` are intended for the Rokt mobile SDK and are
> not supported public integration APIs.

## Migrating to 1.0.0

Version **1.0.0** trims the public API surface ahead of the first stable release. The changes below are the only ones that can affect callers.

> Note: log **configuration** is unchanged — `RoktUXLogLevel`, `RoktUX.setLogLevel(_:)`, and `RoktUXConfig.Builder.logLevel(_:)` all remain public. Only the deprecated `enableLogging(_:)` and the internal `RoktUXLogger` implementation are affected.

### Removed: `RoktUXConfig.Builder.enableLogging(_:)`

The deprecated `enableLogging(_:)` builder method has been removed. Use `logLevel(_:)` instead.

```swift
// Before
let config = RoktUXConfig.Builder()
    .enableLogging(true)
    .build()

// After
let config = RoktUXConfig.Builder()
    .logLevel(.debug)   // use .none to disable logging
    .build()
```

### `RoktUXLogger` is now internal

The `RoktUXLogger` implementation class is no longer part of the public API. Configure logging through the public log-level API instead of touching the logger directly.

```swift
// Before
RoktUXLogger.shared.logLevel = .debug

// After
RoktUX.setLogLevel(.debug)
// or per-configuration:
let config = RoktUXConfig.Builder().logLevel(.debug).build()
```

### Removed: `RoktUXPaymentProvider`

The unused `RoktUXPaymentProvider` type alias has been removed. Reference `PaymentProvider` directly (for example, via `CartItemDevicePay.paymentProvider`).

```swift
// Before
let provider: RoktUXPaymentProvider = cartItem.paymentProvider

// After
let provider: PaymentProvider = cartItem.paymentProvider
```

## Migrating from versions < 0.3.0

From version **0.3.0 onwards**, the `ImageLoader` class has been **renamed** to `RoktUXImageLoader` to maintain consistency with the library's naming conventions.
