import EarHopCore
import Foundation

extension NoiseMode {
    var title: String {
        switch self {
        case .quiet: String(localized: "Quiet")
        case .aware: String(localized: "Aware")
        }
    }

    var symbol: String {
        switch self {
        case .quiet: "person.fill"
        case .aware: "person.wave.2.fill"
        }
    }
}

extension SpatialAudio {
    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .still: String(localized: "Still")
        case .motion: String(localized: "Motion")
        }
    }
}

extension PairedDevice {
    var symbol: String {
        switch kind {
        case .mac: "laptopcomputer"
        case .phone: "iphone"
        case .tablet: "ipad"
        case .other: "desktopcomputer"
        }
    }

    var subtitle: String? {
        switch (isThisMac, isConnected) {
        case (true, true): String(localized: "This Mac")
        case (false, true): String(localized: "Connected")
        default: nil
        }
    }
}
