import AppKit
import EarHopCore
import SwiftUI

/// The menu bar item: click for the popover, right-click for a menu.
///
/// AppKit rather than `MenuBarExtra`, which has no right-click and leaves its window at the
/// old height when the content shrinks.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let store: HeadphoneStore
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?

    init(store: HeadphoneStore) {
        self.store = store
        super.init()
        popover.behavior = .transient
        popover.delegate = self

        item.button?.image = MenuBarIcon.make()
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseDown])

        // Defaults can change on any thread, so hop to the main queue.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateTitle() }
        }
        trackBattery()
    }

    private func trackBattery() {
        withObservationTracking {
            updateTitle()
            // Read even while hidden, so that a later change is still noticed.
            _ = store.state?.batteryPercent
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackBattery() }
        }
    }

    private func updateTitle() {
        let shown = UserDefaults.standard.bool(forKey: "showBatteryInMenuBar")
        let battery = shown ? store.state?.batteryPercent : nil
        item.button?.title = battery.map { "\($0)%" } ?? ""
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard !popover.isShown else { return popover.performClose(nil) }
        guard let button = item.button else { return }
        // A fresh view each time: it takes its size from what it shows now.
        let host = NSHostingController(
            rootView: PopoverView(store: store) { [weak self] in self?.showSettings() })
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        host.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    private func showMenu() {
        guard let button = item.button else { return }
        popover.performClose(nil)

        let menu = NSMenu()
        menu.autoenablesItems = false
        let disconnect = entry("Disconnect Headphones", #selector(disconnectHeadphones))
        // A message without state means they are there but unreachable.
        disconnect.isEnabled = store.state != nil || store.errorMessage != nil
        menu.addItem(disconnect)
        menu.addItem(.separator())
        menu.addItem(entry("Settings…", #selector(showSettings), key: ","))
        menu.addItem(entry("Quit EarHop", #selector(quit), key: "q"))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 5), in: button)
    }

    private func entry(_ title: String.LocalizationValue, _ action: Selector, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: String(localized: title), action: action, keyEquivalent: key)
        entry.target = self
        return entry
    }

    @objc private func disconnectHeadphones() {
        Task { await store.disconnectFromThisMac() }
    }

    @objc private func showSettings() {
        popover.performClose(nil)
        let window = settingsWindow ?? SettingsWindow.make(store: store)
        settingsWindow = window
        // A menu bar app is not active, so its window would open behind others.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
