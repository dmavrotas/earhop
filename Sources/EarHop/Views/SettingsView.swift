import EarHopCore
import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @AppStorage("showBatteryInMenuBar") private var showBattery = false

    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Toggle("Launch at login", isOn: Binding(get: { launchesAtLogin }, set: setLaunchAtLogin))
            if let loginError {
                Text(loginError)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Toggle("Show battery percentage in the menu bar", isOn: $showBattery)
        }
        .formStyle(.grouped)
        // The user may have changed it in System Settings meanwhile.
        .onAppear { launchesAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct SourceSettings: View {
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

struct AboutSettings: View {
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
