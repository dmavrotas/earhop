import EarHopCore
import SwiftUI

struct PopoverView: View {
    let store: HeadphoneStore
    var openSettings: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch store.phase {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            case .disconnected:
                DisconnectedView(store: store)
            case .ready(let state):
                HeaderView(state: state) {
                    Task { await store.disconnectFromThisMac() }
                }
                Divider()
                if !state.noiseModes.isEmpty {
                    NoiseControlView(store: store, state: state)
                        .disabled(!state.canSelectNoiseMode)
                }
                if let spatial = state.spatialAudio {
                    SpatialAudioView(store: store, selection: store.pendingSpatialAudio ?? spatial)
                }
                if let volume = store.volume {
                    VolumeView(store: store, volume: volume)
                }
                Divider()
                DevicesView(store: store, state: state)
                    .disabled(!state.canManageDevices)
                if !state.canManageDevices {
                    Label("Connecting devices is not supported yet.", systemImage: "eye")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            // The disconnected view words its own message.
            if store.state != nil, let message = store.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            FooterView(openSettings: openSettings)
        }
        .padding(14)
        .frame(width: 300)
        // Reopening the popover picks up anything a driver failed to announce.
        .task { await store.refresh() }
    }
}

private struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

private struct IconBadge: View {
    let symbol: String
    let isOn: Bool
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .medium))
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(width: size, height: size)
            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
    }
}

private struct HeaderView: View {
    let state: HeadphoneState
    let disconnect: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button(action: disconnect) {
                IconBadge(symbol: isHovering || isFocused ? "xmark" : "headphones", isOn: true, size: 38)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .focused($isFocused)
            .help("Disconnect from this Mac")
            .accessibilityLabel("Disconnect headphones from this Mac")
            VStack(alignment: .leading, spacing: 2) {
                Text(state.name)
                    .font(.headline)
                if let battery = state.batteryPercent {
                    Label("\(battery)%", systemImage: batterySymbol(battery))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Battery \(battery) percent")
                }
            }
        }
    }

    private func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

private struct NoiseControlView: View {
    let store: HeadphoneStore
    let state: HeadphoneState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Noise Control")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: min(state.noiseModes.count, 4))) {
                ForEach(state.noiseModes) { mode in
                    let selected = mode == (store.pendingNoiseMode ?? state.noiseMode)
                    Button {
                        Task { await store.select(mode) }
                    } label: {
                        VStack(spacing: 5) {
                            IconBadge(symbol: mode.symbol, isOn: selected, size: 40)
                            Text(mode.title)
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

private struct SpatialAudioView: View {
    let store: HeadphoneStore
    let selection: SpatialAudio

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Spatial Audio")
            Picker(
                "Spatial Audio",
                selection: Binding(get: { selection }, set: { new in Task { await store.select(new) } })
            ) {
                ForEach(SpatialAudio.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

private struct VolumeView: View {
    let store: HeadphoneStore
    let volume: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionTitle(text: "Volume")
            Slider(
                value: Binding(get: { volume }, set: { new in Task { await store.setVolume(new) } }),
                in: 0...1
            ) {
                Text("Volume")
            } minimumValueLabel: {
                Image(systemName: "speaker.fill")
            } maximumValueLabel: {
                Image(systemName: "speaker.wave.3.fill")
            }
            .labelsHidden()
            .foregroundStyle(.secondary)
        }
    }
}

private struct DevicesView: View {
    let store: HeadphoneStore
    let state: HeadphoneState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(text: "Devices")
                Spacer()
                Text("\(state.devices.filter(\.isConnected).count) of \(state.maxConnections) connected")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(state.devices) { device in
                DeviceRow(device: device, isBusy: store.busyDevices.contains(device.id)) {
                    Task { await store.toggle(device) }
                }
            }
            if store.pendingDisconnect != nil {
                ConfirmDisconnectView(store: store)
            }
        }
    }
}

private struct DeviceRow: View {
    let device: PairedDevice
    let isBusy: Bool
    let action: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                IconBadge(symbol: device.symbol, isOn: device.isConnected)
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name)
                    if let subtitle = device.subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                } else if isHovering || isFocused {
                    Text(device.isConnected ? "Disconnect" : "Connect")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(isHovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -6)
        .onHover { isHovering = $0 }
        .focused($isFocused)
        .disabled(isBusy)
        .accessibilityHint(device.isConnected ? "Disconnects this device" : "Connects this device")
    }
}

// Inline, because alerts and dialogs dismiss a menu bar window.
private struct ConfirmDisconnectView: View {
    let store: HeadphoneStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Disconnect this Mac? EarHop loses control of the headphones until you reconnect.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { store.cancelDisconnect() }
                    .keyboardShortcut(.cancelAction)
                Button("Disconnect", role: .destructive) { Task { await store.confirmDisconnect() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(10)
        .background(.quaternary, in: .rect(cornerRadius: 10))
    }
}

private struct DisconnectedView: View {
    let store: HeadphoneStore

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "headphones")
                .font(.system(size: 34))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            // A message means something other than absent headphones stopped us.
            Text(store.errorMessage == nil ? "Not Connected" : "Can't Reach Your Headphones")
                .font(.headline)
            Text(store.errorMessage ?? String(localized: "Turn on your headphones, then connect."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if store.known.isEmpty {
                Button("Try Again") { Task { await store.reconnect() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isReconnecting)
            } else {
                ForEach(store.known) { headphones in
                    Button("Connect \(headphones.name)") { Task { await store.reconnect(to: headphones.id) } }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isReconnecting)
                }
            }
            if store.isReconnecting {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}

private struct FooterView: View {
    let openSettings: () -> Void

    var body: some View {
        HStack {
            Button("Settings…", action: openSettings)
            .keyboardShortcut(",")
            Spacer()
            Button("Quit EarHop") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.plain)
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
