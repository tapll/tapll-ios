# Tapll iOS SDK

Product analytics and crash reporting for iOS apps: live sessions, screens, features, releases, crashes. iOS 16+, Swift Package, no third-party dependencies, no IDFA.

## Install

Xcode → File → Add Package Dependencies → `https://github.com/tapll/tapll-ios`, **Up to Next Major Version** from `0.5.0`. Add the `Tapll` library to your app target. With a `Package.swift`:

```swift
.package(url: "https://github.com/tapll/tapll-ios", from: "0.5.0")
```

**Integrating with a coding agent** (Claude Code, Cursor, Codex)? Copy the setup prompt from the Tapll panel — **Settings → SDK setup** — which is filled in with your project's write key, privacy mode and connected integrations, and carries the rules the server enforces (feature roles, naming, purchase linking). A generic version is at [tapll.com/llms.txt](https://tapll.com/llms.txt).

## Upgrading from Union (0.4.x)

0.5.0 renames the SDK from Union to Tapll. The package, library and module are now `Tapll` (`import Tapll`;
`import Union` no longer compiles), the repository is `github.com/tapll/tapll-ios`, and the default ingest
endpoint is `https://in.tapll.com`. `Union` stays as a deprecated `typealias` of `Tapll` for a release or two,
so code that only names the type keeps building with a warning.

```swift
// before: import Union … Union.configure(…)
import Tapll
Tapll.configure(writeKey: "av_…", privacyMode: .productAnalytics)
```

On first launch the SDK moves what 0.4.x persisted to the new names (install id and user id in the Keychain,
defaults, the offline queue and unsent crash reports), so upgraded users stay the same person and nothing queued
is lost. If you set the RevenueCat or Survicate attribute, rename it to `tapll_install_id`; the server still
accepts `union_install_id` from apps in the wild.

## 10-minute setup

```swift
import Tapll

@main
struct MyApp: App {
    init() {
        Tapll.configure(writeKey: "av_…", privacyMode: .productAnalytics)
    }
    var body: some Scene { WindowGroup { RootView().trackScreen("Root") } }
}
```

That already sends `$first_open`, `$app_install` / `$app_update`, `$session_start` / `$session_end`, `$foreground` / `$background`, and device context (app version + build, iOS version, device model, locale, timezone). The panel's **Live** view shows the first session within seconds.

```swift
Tapll.screen("WorkoutDetail")                                        // or .trackScreen("WorkoutDetail") in SwiftUI
Tapll.track("workout_started", properties: ["plan": "strength", "minutes": 30], role: .start)
Tapll.track("workout_finished", role: .success)
Tapll.identify(userId: "user_123")                                   // after login (product_analytics only)
Tapll.identify(userId: "user_123", traits: ["email": "ada@example.com", "name": "Ada"])  // named in the panel
Tapll.reset()                                                        // on logout
Tapll.handleDeepLink(url)                                            // from onOpenURL / scene delegate
```

Traits describe the person, so the panel can head a profile with a name instead of an id. Up to 8 keys,
values ≤ 256 characters, merged key by key across calls (the limit counts the merged set; `Tapll.removeTraits(["old"])`
frees room); `reset()` forgets them with the user id. They are
stored as sent — an app that puts an email or a name here is collecting that data and must declare it in
its own App Privacy answers, which the SDK cannot do on its behalf.

Event names: lowercase `snake_case`, max 64 chars. Properties: up to 32 keys; strings ≤ 256 chars, finite numbers, booleans. Invalid events are logged and dropped — the SDK never throws or crashes your app.

## Features

Declare a feature where its events are sent, and the funnel builds itself:

```swift
let checkout = Tapll.feature("checkout")
checkout.screen("Checkout")                                   // discovery — saw it exists
checkout.start("checkout_started")                            // start — tried; the funnel's denominator
checkout.use("shipping_selected")                             // use — working inside it, not a step
checkout.success("order_placed", properties: ["total": 49.9]) // success — got what they came for
checkout.failure("payment_failed")                            // failure — the user's attempt failed
```

The roles are a funnel, so `start` and `success` are the two that make one: a feature with only
`use` counts traffic and shows nothing about where people drop, and a feature with no `failure`
reads as if nobody ever fails. `failure` means an attempt that failed *for the user* — a refused
permission, an empty result, a save that did not happen — not any caught error; those are
`recordError`. Give a giving-up its **own event name**: one name declared `success` in one place
and `failure` in another is a conflict the server shows and does not resolve.

A feature is something a user can fail to adopt. Naming one after a database table means every
user touches it on day one, so it reports full adoption and tells you nothing; events in that part
of a product are better sent with no feature key at all.

A declaration is a definition, not a hint. From production and TestFlight builds the server creates the
feature (or adds the new events to one the panel already has) — no inbox step — and the panel refines
it: rename it, set an owner, add events. Edits made in the panel are kept on later syncs. Development
builds only pre-fill the panel's editor, so experimenting with names does not create features. A typo
in the key creates a second feature; it shows up as "Declared in code" with its key and is fixed by
archiving. Keys follow the event-name rules (`snake_case`, max 64 chars). `Tapll.track(_:feature:role:)`
is the same thing without the handle.

## Feature flags

Create a flag in Tapll (Features → Flags), then read it anywhere:

```swift
if Tapll.flag("new_paywall").isEnabled {
    showNewPaywall()
}

switch Tapll.flag("paywall_layout").value(default: "control") {
case "annual": showAnnualFirst()
default: showControl()
}
```

Reads are synchronous and never throw. Until the first fetch completes — and for a key the project does
not have — `variant` is `nil` and your default applies. Flags are fetched at `configure` and whenever the
app comes back to the foreground (at most every 5 minutes), and kept on disk. Targeting by traits uses the
traits you pass to `identify`; they never leave the device. Don't put secrets in flags: anyone with the
app's client key can read the ruleset.

## Crashes, hangs and non-fatals

On by default. `configure` installs the handlers — signals, mach exceptions, `NSException` — and a
watchdog that notices when the main thread stops answering. Nothing else is needed:

```swift
Tapll.recordError("PaymentFailed", reason: "card_declined")   // a caught error, counted separately
Tapll.recordError(error)                                       // same, from a Swift Error
Tapll.setCrashKey("plan", "pro")                               // ≤ 8 labels on every later report
Tapll.leaveBreadcrumb("retrying_upload")                       // a name in the trail — never a value
```

**A crash is not sent by the process that died.** The handler writes it to disk and the SDK uploads it
on the next launch, so a crash appears minutes later, days later, or — for someone who uninstalls —
never. That is why the panel's crash-free rate is a ceiling for a window that is still filling, and
why "no crashes today" is not the same claim as "a stable day".

There are two switches and both are on by default: `Options.crashReporting` here, and the project's
own **crash reporting** setting in Tapll. Turning the project's off does not stop the upload — it
turns it into a recorded refusal, so nothing is stored and nothing is silently lost either way.

```swift
var o = Options()
o.crashReporting = false     // installs nothing at all: no handlers, no watchdog, no crash directory
o.hangDetection = true       // main-thread freezes, reported as `hang` — never added to crash counts
o.hangThreshold = 2          // seconds unanswered before it counts as a hang
```

Symbols are not part of this. Frames travel as image UUID + offset, which is the one form that is
identical with and without a dSYM, and the panel hands you the exact `atos` command per image. So
uploading dSYMs later can enrich an issue without regrouping its history — and issues grouped without
symbols cover one build, which the panel says out loud.

Custom keys are app-authored strings about a person, so they are refused in `strictAnonymous` for the
same reason `identify` is, and — like traits — an app that puts an identifier there is collecting it
and answers for it in its own App Privacy disclosures. Breadcrumbs have no field for a value at all.

### Options

```swift
var o = Options()
o.environment = .testflight        // default: DEBUG → development, sandbox receipt → testflight, else production
o.automaticScreenTracking = true   // UIKit: swizzles viewDidAppear (container/system controllers ignored)
o.flushAt = 20; o.flushInterval = 10
o.logLevel = .debug
o.logHandler = { level, msg in print("[AV]", level, msg) }
Tapll.configure(writeKey: "av_…", privacyMode: .productAnalytics, options: o)
```

One write key serves every build: the SDK detects the environment itself (DEBUG → development, TestFlight → testflight, otherwise production) and sends it with each batch; override with `Options.environment`. The first answer comes from the receipt at launch; StoreKit's signed `AppTransaction.environment` replaces it as soon as it arrives, and every batch built after that carries it. Keys created before environments were unbound are still bound to one — with such a key, a mismatch is reported once in the log and the batch is dropped.

## Linking purchases

Tapll joins purchases, renewals and refunds to a person through Apple's `appAccountToken`, which the App Store
echoes on every server notification. Set it from the install id when you start a purchase:

```swift
try await product.purchase(options: Tapll.installUUID.map { [.appAccountToken($0)] } ?? [])
```

`Tapll.installUUID` is the install id as a `UUID` — `nil` before `configure(…)` and in `strictAnonymous`. The token
has to be a UUID: the App Store accepts any other value without complaining and it links nothing. Purchases made
before you set it cannot be linked afterwards, so set it before your first release that sells anything.

Using RevenueCat instead? Set the subscriber attribute `tapll_install_id` to `Tapll.installId`, and call
`Tapll.identify(userId:)` with the same id you give RevenueCat as `app_user_id`.

## Retention helpers

Report the facts that decide whether people come back, so the panel can split retention by them.
Values are your ids (`snake_case`), never a title or body.

```swift
// Asking for a review: decide with ReviewPolicy, ask with StoreKit, report it.
let reviews = ReviewPolicy(minSuccesses: 3, minDaysSinceFirstUse: 1)
reviews.recordSuccess()                       // wherever a "win" happens
if reviews.shouldAsk {
    requestReview()                           // SwiftUI's @Environment(\.requestReview)
    reviews.markAsked()
    Tapll.reviewRequested(source: "task_completed")
}

// Notification permission: the dialog's answer, and the current status on every foreground.
let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
Tapll.notificationPermission(granted ? .granted : .denied, prompted: true)
Tapll.notificationPermission(.granted, prompted: false)   // unchanged status sends nothing

// A notification was opened (from userNotificationCenter(_:didReceive:)).
Tapll.notificationOpened(kind: "due", action: "open")
```

`ReviewPolicy` keeps its counters on the device and answers yes at most once per app version. The SDK never
registers for push and never schedules notifications.

## Using Tapll from Flutter or React Native

Cross-platform apps should use the Tapll wrappers (`tapll` for Flutter, `@tapll/react-native` for React Native) rather than calling this package from Dart or JavaScript. The wrappers sit on top of this SDK and forward to it, so sessions, queueing, retries, privacy modes and crash files stay the native SDK's, and reports from a wrapped app carry the wrapper's name and version. You still add this package to the iOS side through the wrapper's own setup instructions.

## Privacy modes

| | `strictAnonymous` | `productAnalytics` |
|---|---|---|
| Identifier across sessions | none (`identity: {}`) | pseudonymous `install_id` (Keychain, this device only) + optional `user_id` |
| Panel capabilities | screens, events, versions, features per session | + journeys, retention, repeat usage, cohorts |
| App Privacy | Product Interaction (not linked) | Product Interaction, Device ID, User ID (linked, not tracking) |

Neither mode uses IDFA or requires ATT. IP addresses are truncated server-side before storage; location is coarse (country/region). Don't describe `productAnalytics` data as "fully anonymous".

`Tapll.optOut()` stops collection and wipes the local queue, identity and session; `optIn()` re-enables. `requestDataDeletion()` is currently `optOut()` — server-side deletion is requested from the panel.

## Delivery guarantees

Events are persisted to an NDJSON queue in Application Support (excluded from backup) and sent in batches (≤100 events / ≤256 KB) every 10 s, at 20 queued events, when the app goes to background, and on `flush()`. `await Tapll.flush()` returns once everything queued before the call has been sent (or the server or network refused it) — a call made during an automatic flush waits for it rather than returning early. Retries keep the same `event_id`, so the server deduplicates. Server responses: partial `400` drops only the rejected events; `401` stops the SDK for this launch; `403` / `429` pause (respecting `Retry-After`); network errors back off exponentially (max 5 min). Sessions end after 30 minutes of inactivity — the same rule the server applies.

## Privacy manifest

`PrivacyInfo.xcprivacy` ships with the package (Product Interaction, Device ID, User ID, Other Diagnostic Data — analytics purpose, no tracking; UserDefaults reason `CA92.1`). If you use `strictAnonymous`, remove the Device ID and User ID entries in your app's own manifest answers.

## Development

```
swift test            # runs on macOS host (UIKit parts are compiled out)
```

`Tests/TapllTests/Fixtures/event-batch.v1.json` is copied from the platform repo (`packages/contract/schema`); the schema-conformance test validates every encoded batch against it.
