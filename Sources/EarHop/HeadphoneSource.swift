import EarHopBluetooth
import EarHopCore
import Foundation

/// Where the app gets its headphones from: real hardware or demo data.
enum HeadphoneSource: String, CaseIterable, Identifiable {
    case bluetooth
    case demoQuietComfort
    case demoQuietComfortUltra
    case demoDisconnected

    static let storageKey = "headphoneSource"

    var id: Self { self }

    static var saved: HeadphoneSource {
        UserDefaults.standard.string(forKey: storageKey).flatMap(HeadphoneSource.init) ?? .bluetooth
    }

    var title: String {
        switch self {
        case .bluetooth: String(localized: "My headphones")
        case .demoQuietComfort: String(localized: "Demo: QuietComfort")
        case .demoQuietComfortUltra: String(localized: "Demo: QuietComfort Ultra")
        case .demoDisconnected: String(localized: "Demo: no headphones")
        }
    }

    @MainActor
    func makeDriver() -> any HeadphoneDriver {
        switch self {
        case .bluetooth: BoseDriver(transport: BoseLink())
        case .demoQuietComfort: MockDriver(scenario: .quietComfort)
        case .demoQuietComfortUltra: MockDriver(scenario: .quietComfortUltra)
        case .demoDisconnected: MockDriver(scenario: .disconnected)
        }
    }
}
