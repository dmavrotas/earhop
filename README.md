# EarHop

A native macOS menu bar app for headphones: noise control, volume, battery and multipoint device switching.

**Status:** early. The app reads battery, noise mode and paired devices from Bose QuietComfort Headphones. It can switch between Quiet and Aware; other controls are not supported yet. Demo data is available in Settings.

## Run

Needs macOS 15 or later and Xcode 16 or later.

```sh
swift test
./scripts/install.sh   # builds, copies to /Applications and opens it
```

## Scope

- First target: Bose QuietComfort, the only hardware available for testing.
- Sony and Sennheiser support will be marked untested until verified on real headsets.
- No network access, no analytics, no firmware writes.

See [docs/RESEARCH.md](docs/RESEARCH.md) for protocol findings and the plan.

## Disclaimer

Unofficial project, not affiliated with or endorsed by Bose, Sony or Sennheiser. It relies on reverse-engineered protocols that a firmware update can break.

## License

[MIT](LICENSE)
