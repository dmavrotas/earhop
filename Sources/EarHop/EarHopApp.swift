import AppKit
import EarHopCore

@main
enum EarHopApp {
    @MainActor
    static func main() {
        #if DEBUG
        Snapshot.runIfRequested()
        #endif
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        // `NSApplication.delegate` is weak.
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?
    private var signalSources: [any DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        quitCleanlyOnSignals()
        NSApp.mainMenu = Self.mainMenu()
        let store = HeadphoneStore(driver: HeadphoneSource.saved.makeDriver())
        statusItem = StatusItemController(store: store)
        // Start at launch so the menu bar is right before the popover opens.
        Task { await store.start() }
    }

    /// Never visible for a menu bar app, but it gives ⌘W and ⌘Q in Settings something to do.
    private static func mainMenu() -> NSMenu {
        let file = NSMenu()
        file.addItem(
            withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(
            withTitle: String(localized: "Quit EarHop"), action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = file
        let menu = NSMenu()
        menu.addItem(item)
        return menu
    }

    /// `pkill` and logout send signals that skip AppKit, which would leave the headphone
    /// channel open. Turn them into a normal quit.
    private func quitCleanlyOnSignals() {
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signalSources.append(source)
        }
    }
}
