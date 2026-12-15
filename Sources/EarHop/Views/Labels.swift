import EarHopCore
import Foundation

extension NoiseMode {
    var title: String {
        String(localized: String.LocalizationValue(name))
    }

    var symbol: String {
        switch name {
        case "Quiet": "person.fill"
        case "Aware": "person.wave.2.fill"
        case "Focus": "scope"
        case "Music": "music.note"
        case "Commute": "tram.fill"
        case "Work": "briefcase.fill"
        case "Home": "house.fill"
        case "Sleep": "moon.fill"
        default: "slider.horizontal.3"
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
