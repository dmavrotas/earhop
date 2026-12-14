# Native macOS headphone control app: research

Date: 2026-12-13. Sources are READMEs, search summaries and law-firm commentary. Nothing here has been tested on hardware.

## Competition

| Project | Brands | Notes |
|---|---|---|
| [TuningMac](https://tuningmac.com/) (paid, $5 launch / $14) | Sony, Bose, AirPods, B&W, realme/OPPO | Noise control, system EQ, per-app volume via Core Audio taps. No Sennheiser. |
| [HeadphoneBar](https://github.com/michaeldeby/HeadphoneBar) (MIT) | Sennheiser, Sony, Bose | Preview, not notarized, Sony/Bose not hardware-validated |
| [sbtfix](https://github.com/htsecurity/sbtfix), [hush](https://github.com/ismoilovdevml/hush), [open-sound-connect](https://github.com/serpean/open-sound-connect), [soundconnect-mac](https://github.com/swhelan123/soundconnect-mac) | Sony | Many free menu bar apps |
| [BoseBuddy](https://github.com/anmolsdua/BoseBuddy), [bosectl-mac](https://github.com/krishbinpaudel/bosectl-mac) | Bose | |
| [momentum-menu](https://github.com/andr3-santos/momentum-menu), [earl](https://github.com/cskartikey/earl) | Sennheiser MOMENTUM 4 | |
| [sony-head-tracker](https://github.com/NicholasSlattery/sony-head-tracker) (MIT) | Sony | Head tracking for games, macOS 14+ |

## Protocols

| Brand | Transport | Reference | License |
|---|---|---|---|
| Sony (v1 and v2 generations) | Bluetooth Classic RFCOMM | [SonyHeadphonesClient](https://github.com/mos9527/SonyHeadphonesClient) | MIT (v1-compat branch checked) |
| Sony v2 | RFCOMM | Gadgetbridge | AGPL: do not copy code into a closed app |
| Bose (BMAP) | RFCOMM; BLE on some Ultra models | [bosectl](https://github.com/aaronsb/bosectl) | MIT |
| Sennheiser (GAIA v3, vendor 0x0495) | RFCOMM | [momentum-menu](https://github.com/andr3-santos/momentum-menu) | MIT |

- All unofficial. Firmware updates can break them.
- Bose: SET needs cloud-mediated auth; SETGET and START work without it on Settings and AudioModes (per bosectl).
- Sennheiser: some command IDs erase pairings or take the headset offline. Allowlist only, never sweep.

## Head tracking

Sony XM5, XM6, WF-1000XM5/XM6, ULT WEAR and LinkBuds S expose the Android Head Tracker HID protocol (usage 0x0020:0x00E1).

- Needs the Input Monitoring permission.
- On macOS, sony-head-tracker has only been validated on ULT WEAR.
- About 25 Hz measured on XM5 under Windows. Bluetooth A2DP adds roughly 150-250 ms (secondhand figure). Head-tracked audio may feel laggy.
- Nothing found for Bose or Sennheiser.

## Spatial audio

Possible path: Core Audio process tap (macOS 14.2+) into an HRTF renderer (AVAudioEnvironmentNode or PHASE). Virtualizes stereo; it is not Atmos decoding. To verify: added latency, A/V sync, protected content.

## Safety

- Software: Swift 6 strict concurrency, App Sandbox + `com.apple.security.device.bluetooth`, hardened runtime, notarization, no network or analytics, bounds-checked and fuzzed parsers, command allowlist, no firmware writes. Sandbox compatibility with RFCOMM and HID is unverified.
- Hearing: [WHO-ITU H.870](https://www.itu.int/en/ITU-D/Digital-Inclusion/Documents/Safe_listening_standard.pdf) reference dose is 1.6 Pa²h per 7 days for adults. Without per-model calibration any dose figure is an estimate. EQ and spatial processing need headroom and a limiter.
- Legal (if sold in the EU): Cyber Resilience Act vulnerability reporting applies from 2026-09-11, the rest from 2027-12-11. Non-monetised open source is outside it. Check the regulation text.

## Decisions (2026-12-13)

- Free and open source. No sales, so the CRA's non-monetised open-source exclusion should apply.
- Test hardware: one Bose QuietComfort (exact model unknown until paired).
- "Channels" means multipoint: manage connected devices like the Bose iPhone app.

## Bose multipoint commands

BMAP function block 4 (DeviceManagement):

| Action | Function / operator | Evidence |
|---|---|---|
| List paired devices | [4.4] GET | [based-connect](https://github.com/Denton-L/based-connect) (QC35) |
| Device info | [4.5] GET | based-connect |
| Connect | [4.1] START, `00` + MAC | based-connect |
| Disconnect | [4.2] START, MAC | based-connect |
| Remove pairing | [4.3] START, MAC | based-connect. Destructive: leave out of v1 |
| Switch active audio | [4.12] START | [bosectl](https://github.com/aaronsb/bosectl): in its QC Ultra 2 and QC Earbuds configs only |

- START needs no cloud auth on the blocks bosectl tested. Not yet verified on the user's model.
- based-connect is GPL-3.0: use the wire format facts, copy no code, if this app is MIT.
- Never let the UI disconnect this Mac without warning: it drops the app's own control link.

## Plan

Bose first. Sony and Sennheiser adapters stay marked untested until a contributor verifies them on hardware. Head-tracked spatial audio is deferred (needs Sony hardware).

1. Spike: identify the model, open RFCOMM from a sandboxed Swift app, read battery, list devices.
2. Core: `HeadphoneDriver` protocol, capability model, BMAP codec, tests against recorded frames and a fake device.
3. UI: SwiftUI `MenuBarExtra`: connected devices (connect/disconnect), noise modes, battery, volume.
4. Release: MIT license, signed and notarized builds, name without vendor trademarks.

## Probe results (2026-12-15)

QuietComfort Headphones (`0x4075`, firmware 1.0.6-80+f5f219b), read with `scripts/probe.sh`.

- RFCOMM works from a sandboxed app with `com.apple.security.device.bluetooth`. The serial port service advertised channel 9.
- Vendor ID `0x009E` is in the Device ID SDP record (`0x1200`, attribute `0x0201`).
- Battery `[2.2]`: first byte is the percentage. Noise mode `[31.3]`: 0 = Quiet, 1 = Aware, higher slots are custom modes.
- Device list `[4.4]`: flags byte (`03` with two connected), then 6-byte addresses.
- Device info `[4.5]`: address, status, 2 unknown bytes, name. Status bit 0 = connected, bit 1 = the device asking.
- Audio source `[5.1]`: bytes 0-1 supported sources, byte 2 active type (1 = Bluetooth), then the address.
- Noise mode switch `[31.3]` START `[slot, 1]` works without authentication (tested 2026-12-15, Quiet to Aware and back). It is acknowledged first and applied a moment later, so read the mode back.
- `[31.1]` START dumps every mode as `[31.6]` status packets, ending with a `[31.1]` result. Custom slots have `configured` set; an unnamed one takes its name from the voice prompt ID (13 = Focus). The headphones' button cycled Quiet, Aware, Focus.
- Subscribing with `[9.2]` SETGET `[1, block bitmap]` is accepted. Not yet confirmed that a button press is then announced.
- Not tested yet: connect and disconnect.
- Reopening a channel just after closing it can succeed but never deliver data. The driver drops it after 2 s and retries. A read takes about 0.6 s normally and 3.8 s in that case.

## Battery use (2026-12-15)

Installed app, popover closed: between 0.1 s and 0.5 s of CPU per minute after launch, energy impact 0.1 to 0.8 in `top`, no sleep assertions. No polling; the app waits for notifications. Not measured: the effect on the headphones' battery of keeping the RFCOMM channel open.
