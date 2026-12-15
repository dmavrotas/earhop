#if DEBUG
import AppKit
import EarHopCore
import SwiftUI

/// `EarHop --snapshot <dir>` renders the popover states to PNG files and exits.
enum Snapshot {
    @MainActor
    static func runIfRequested() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--snapshot"), arguments.indices.contains(flag + 1) else { return }
        let directory = URL(filePath: arguments[flag + 1], directoryHint: .isDirectory)
        _ = NSApplication.shared
        Task { @MainActor in
            do {
                try await render(into: directory)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("\(error)\n".utf8))
                exit(1)
            }
        }
        RunLoop.main.run()
    }

    @MainActor
    private static func render(into directory: URL) async throws {
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for scenario in MockScenario.allCases {
                let store = HeadphoneStore(driver: MockDriver(scenario: scenario))
                await store.start()
                let file = "\(scenario)-\(name).png"
                try await write(PopoverView(store: store), appearance: appearance, to: directory.appending(path: file))
            }
        }
    }

    @MainActor
    private static func write(_ view: some View, appearance: NSAppearance.Name, to url: URL) async throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }
}
#endif
