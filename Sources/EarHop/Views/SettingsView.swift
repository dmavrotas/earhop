import EarHopCore
import SwiftUI

struct SettingsView: View {
    let store: HeadphoneStore

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Headphones", systemImage: "headphones") { SourceSettings(store: store) }
            Tab("About", systemImage: "info.circle") { AboutSettings() }
        }
        .frame(width: 440, height: 240)
    }
}

private struct GeneralSettings: View {
    @AppStorage("showBatteryInMenuBar") private var showBattery = false

    var body: some View {
        Form {
            Toggle("Show battery percentage in the menu bar", isOn: $showBattery)
        }
        .formStyle(.grouped)
    }
}

private struct SourceSettings: View {
    let store: HeadphoneStore
    @AppStorage(HeadphoneSource.storageKey) private var source = HeadphoneSource.bluetooth

    var body: some View {
        Form {
            Picker("Show", selection: $source) {
                ForEach(HeadphoneSource.allCases) { Text($0.title).tag($0) }
            }
            Text("Demo entries use made-up data and do not touch any hardware.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .onChange(of: source) { _, new in
            Task { await store.use(new.makeDriver()) }
        }
    }
}

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "headphones")
                .font(.system(size: 40))
                .foregroundStyle(.tint)
            Text("EarHop")
                .font(.title2.bold())
            Text("Free and open source. No network access, no analytics.")
            Text("Unofficial. Not affiliated with Bose, Sony or Sennheiser.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link("Source code", destination: URL(string: "https://github.com/dmavrotas/earhop")!)
        }
        .multilineTextAlignment(.center)
        .padding()
    }
}
