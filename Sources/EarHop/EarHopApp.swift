import EarHopCore
import SwiftUI

@main
struct EarHopApp: App {
    @State private var store: HeadphoneStore
    @AppStorage("showBatteryInMenuBar") private var showBattery = false

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store)
        } label: {
            Image(systemName: "headphones")
                .accessibilityLabel("EarHop")
            if showBattery, let battery = store.state?.batteryPercent {
                Text("\(battery)%")
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store)
        }
    }

    init() {
        #if DEBUG
        Snapshot.runIfRequested()
        #endif
        let store = HeadphoneStore(driver: HeadphoneSource.saved.makeDriver())
        _store = State(initialValue: store)
        // Start at launch so the menu bar is right before the popover opens.
        Task { await store.start() }
    }
}
