import EarHopCore
import SwiftUI

struct SettingsView: View {
    let store: HeadphoneStore

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Demo", systemImage: "wand.and.stars") { DemoSettings(store: store) }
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

private struct DemoSettings: View {
    let store: HeadphoneStore
    @AppStorage(MockScenario.storageKey) private var scenario = MockScenario.quietComfort

    var body: some View {
        Form {
            Picker("Simulated headphones", selection: $scenario) {
                ForEach(MockScenario.allCases) { Text($0.rawValue).tag($0) }
            }
            Text("This build uses made-up data and does not talk to real hardware.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .onChange(of: scenario) { _, new in
            Task { await store.use(MockDriver(scenario: new)) }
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
