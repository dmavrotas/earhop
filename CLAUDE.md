# EarHop

Open-source macOS menu bar app that controls headphones. Research notes are in `docs/RESEARCH.md`.

## Rules

- Swift 6 language mode, strict concurrency, macOS 15 or later. Swift Package, no Xcode project.
- `EarHopCore` holds models, drivers and state and imports no UI framework. `EarHop` holds SwiftUI views.
- Views talk to `HeadphoneStore` only; the store talks to `HeadphoneDriver` only.
- App Sandbox, no network access, no analytics, no firmware writes. No third-party dependency without a strong reason.
- Test-driven. Run `swift test`, then review Swift changes with the `swift-reviewer` agent.
