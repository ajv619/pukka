# Pukka iOS

Sneaker authentication companion app for the Pukka device (Raspberry Pi scanner). Scans a shoe, sends it to the Pi for verification, returns a genuine/counterfeit verdict with confidence score. Buyers can also browse what local consignment shops have listed, with Pukka-verified pairs surfaced as the trust anchor.

## Status

- All UI flows run against a `MockPiClient` so the app is fully usable with no hardware.
- Real Pi networking (`LANPiClient`) is **implemented** — HTTP + WebSocket against `pi/server`. A `RoutingPiClient` uses the real Pi when a scanner address is set in Settings (Account → Scanner) and falls back to the mock when it's blank, so there's no rebuild to switch. Validated end-to-end against the FastAPI server.
- v0.2 ships three things on top of the original scan flow:
  1. **Image capture beyond the box** — multi-category photo capture (top / side / sole / toe / heel / insole / box tag / receipt / free-form), camera + photo library import.
  2. **Network platform / Shop tab** — browse listings from local consignment shops with Pukka-verified pairs called out. Browse-only today; in-app checkout is a later phase.
  3. **Refreshed design system** — Pukka green `#24c16d`, Poppins for display, Times New Roman for body, italic Times New Roman reserved for actionable prompts ("do this next" lines).
- **Shoe database (v0.3)** — resellers register authenticated pairs into a real
  catalog via a guided Add-Shoe flow. Each registration issues an **Authenticity
  Certificate** (the insurance: coverage up to declared value + a verification
  hash) and counts toward the shop's **contribution tier** (the incentive).
  Browse the database in the new **Registry** tab. Backed by a dockerized FastAPI
  + Postgres service (`backend/`); the app falls back to an in-memory mock when no
  database address is set, so it stays runnable with no backend.
- No external app dependencies. Stock SwiftUI + AVFoundation + CoreHaptics + PhotosUI.

## Running it

### Option A — XcodeGen (recommended)

```bash
brew install xcodegen
cd Pukka
xcodegen generate
open Pukka.xcodeproj
```

### Option B — Manual Xcode project

1. In Xcode: File → New → Project → iOS App → SwiftUI, Swift, iOS 17.0 minimum.
2. Name it `Pukka`, bundle ID `com.pukka.app` (or whatever).
3. Delete the stub `ContentView.swift` and `PukkaApp.swift` Xcode generated.
4. Drag the contents of `Pukka/` into the project. Check "Copy items if needed" and "Create groups".
5. Replace `Info.plist` with the one in this folder (adds camera + local network usage strings, Bonjour service declaration).
6. Build and run. Everything uses the mock client by default.

## Architecture

```
Pukka/
  PukkaApp.swift                 — app entry, top-level state, font registration
  Core/
    Theme.swift                  — brand color, radii, verdict palette
    Fonts.swift                  — Poppins + Times New Roman type tokens,
                                    actionablePrompt() modifier (italic Times)
    Components.swift             — StateBadge, PulsingRing, VerdictIcon, ScanRowView, glassCard
    Haptics.swift                — CoreHaptics + UINotificationFeedbackGenerator wrapper
    AudioFeedback.swift          — synthesized success/fail/capture tones (AVAudioEngine)
    PiClient.swift               — protocol + MockPiClient + LANPiClient stub + Bonjour browser
    Models.swift                 — ScanResult, ScanRecord, User, ScanPhase
    ScanCoordinator.swift        — state machine driving the scan flow
    ScanStore.swift              — persists scan history to disk (JSON in Documents)
    AuthService.swift            — sign-in / session token (local only; swap for OAuth later)
    PhotoCapture.swift           — PhotoCategory enum, CapturedPhoto, PhotoSessionStore,
                                    CameraPicker (UIImagePickerController wrapper)
    MarketplaceModels.swift      — Shop + Listing
    MarketplaceStore.swift       — mock-seeded marketplace data; swap for backend later
    CatalogModels.swift          — ShoeEntry, Certificate, ShoeDraft, CatalogStats
    CatalogClient.swift          — protocol + LANCatalogClient + MockCatalogClient + router
    CatalogStore.swift           — @Observable registry state (shoes + stats)
  Views/
    OnboardingView.swift         — 3-card welcome
    SignInView.swift             — email sign in (mock)
    HomeView.swift               — big Scan CTA, secondary tiles (capture / shop), recent scans
    ScanFlowView.swift           — capturing → authenticating → result, one container view
    LogView.swift                — scan history list + detail
    ProfileView.swift            — identity, device, settings
    ImageCaptureView.swift       — multi-category photo capture (camera + library)
    MarketplaceView.swift        — Shop tab: featured carousel + shops + all listings
    MarketplaceDetailViews.swift — ShopDetailView + ListingDetailView
    RegistryView.swift           — Registry tab: the shoe database + "Add a shoe"
    AddShoeView.swift            — guided multi-step registration flow
    ShoeDetailView.swift         — registered pair detail + CertificateCardView
  Resources/
    Fonts/                       — Poppins TTFs (drop in per FONTS_README.md)
  Info.plist
  Assets.xcassets/
```

## Design system (v0.2)

- **Color.** Pukka green is `#24c16d` — one value across light and dark. Verdict colors stay green / soft-red / amber as before. Glass gets the brand tint, not a flat fill.
- **Type.**
  - `Font.pukkaDisplay(_:weight:)` → Poppins. Headlines, buttons, section titles.
  - `Font.pukkaBody(_:weight:)` → Times New Roman. Descriptions, captions, paragraph text.
  - `Font.pukkaActionable(_:)` → italic Times New Roman. Reserved for **actionable prompts only** — lines that ask the user to do something next. Pair with `.actionablePrompt()` for the full style (italic + brand tint).
- **Letter spacing.** Canva's "-44" → ~-4.4% of font size. Use `.canvaTracking()` on Text where the spec calls for it. Display headlines usually look better without it.
- **Concentric radii.** `Radius.small (12)`, `medium (20)`, `large (28)`, `hero (36)`. Outer container minus padding equals inner radius — keeps shapes nested cleanly.

### Why a state machine for the scan?

`ScanCoordinator` is an `@Observable` that exposes a single `phase: ScanPhase` enum (`idle`, `capturing`, `authenticating`, `result(ScanResult)`, `failed(Error)`). Views observe the phase and render the matching screen. This keeps the scan flow as a linear progression rather than a pile of nested booleans, and makes it trivial to add new states (e.g. `connecting`, `calibrating`) later.

### Why Bonjour / mDNS for Pi discovery?

The Pi will advertise itself as `_pukka._tcp` on the LAN. The phone browses for that service, grabs the first result's host/port, and hits it over HTTP. No hard-coded IPs, no QR pairing, works across subnets the user is already on. When you set up the Pi, install `avahi-daemon` and publish a service file — that's it.

### Audio feedback without sound files

`AudioFeedback` synthesizes short tones with `AVAudioEngine` and an `AVAudioSourceNode` that writes a sine wave with an ADSR envelope. Three tones: capture click, success chord (C5 + E5), fail chord (E4 + Ab4, minor third — subtly wrong). Zero asset weight, zero load time, guaranteed in sync with the haptic that fires alongside.

### Accessibility decisions

- Dynamic Type uses `.font(.system(.title, design: .rounded))` style declarations — text scales properly.
- `@Environment(\.accessibilityReduceMotion)` in `PulsingRing` and page transitions. Under reduce motion, the ring stays static and transitions crossfade instead of slide.
- Every button has `accessibilityLabel` + `accessibilityHint`. Large controls have 44×44pt hit targets.
- VoiceOver gets `AccessibilityNotification.Announcement` fired when the authentication result arrives so blind users hear the verdict even if their finger is off-screen.
- Audio feedback is always on for state changes regardless of the user's "sound effects" toggle in Settings, because for hearing users who use VoiceOver the audio tone often arrives before the spoken announcement — I've kept both.

## Using the real Pi scanner

No code change needed — it's a runtime switch:

1. Start the server (`pi/server/main.py`) on the Pi or your laptop. See `pi/README.md`.
2. In the app: **Account → Scanner → Scanner address**, enter the server's
   address (`pukka-pi.local`, an IP like `192.168.1.50`, or `host:port`; use
   `localhost` from the iOS Simulator). Tap **Test connection**.
3. Run a scan. `RoutingPiClient` now routes to `LANPiClient` instead of the mock.

Clear the address to go back to the mock. The full HTTP + WebSocket contract the
client speaks is documented in `pi/README.md` (JSON contract reference).

## Using the shoe database (catalog)

The Registry tab and Add-Shoe flow run on the mock catalog by default. To use the
real dockerized database:

1. Start the backend:
   ```bash
   cd backend && docker compose up --build      # API on http://localhost:8000
   ```
2. In the app: **Account → Database → Database address**, enter the backend's
   address (`localhost:8000` from the simulator, or the laptop/Pi's LAN address).
   Tap **Test connection**.
3. Open **Registry → Add a shoe**, walk the steps, and register a pair — it's
   written to Postgres and gets an Authenticity Certificate.

Full backend docs, endpoints, and the JSON contract are in `backend/README.md`.
Catalog (Docker, port 8000) and the Pi capture server (`pi/server`, port 8080)
are separate services with separate addresses.

## What's missing (intentionally)

- Real auth backend — `AuthService` is local-only. Drop in Sign In with Apple or Firebase when ready.
- On-device ML for offline pre-screening. Your 140B timeline doesn't need this for demo day but it's the obvious next step.
- Push notifications for remote scans.
