# EarHop

A native macOS menu bar app for headphones: noise control, volume, battery and multipoint device switching.

**Status:** skeleton. The app runs with made-up data and does not talk to headphones yet.

## Run

Needs macOS 15 or later and Xcode 16 or later.

```sh
swift test
./scripts/build-app.sh && open build/EarHop.app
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
