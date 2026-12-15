import AppKit
import EarHopCore
import SwiftUI

/// The standard toolbar-tab settings window.
enum SettingsWindow {
    @MainActor
    static func make(store: HeadphoneStore) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(tab("General", symbol: "gearshape", view: GeneralSettings()))
        tabs.addTabViewItem(tab("Headphones", symbol: "headphones", view: SourceSettings(store: store)))
        tabs.addTabViewItem(tab("About", symbol: "info.circle", view: AboutSettings()))

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    @MainActor
    private static func tab(_ title: String.LocalizationValue, symbol: String, view: some View) -> NSTabViewItem {
        let title = String(localized: title)
        let controller = NSHostingController(rootView: view.frame(width: 440, height: 240))
        controller.title = title
        controller.sizingOptions = .preferredContentSize
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }
}
