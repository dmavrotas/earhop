import Foundation

public enum DriverError: Error, Equatable, LocalizedError {
    case notConnected
    /// The headset is connected, but the system would not open the control channel.
    case linkRefused
    case disconnectFailed
    case connectFailed
    case timeout
    case connectionLimitReached(Int)
    case unknownDevice
    case unsupported
    case unexpectedReply
    case permissionDenied

    public var errorDescription: String? {
        switch self {
        case .notConnected: String(localized: "The headphones are not connected.")
        case .linkRefused: String(localized: "Turn your headphones off and on again.")
        case .disconnectFailed: String(localized: "Could not disconnect. Use the Bluetooth menu instead.")
        case .connectFailed: String(localized: "Could not connect. Check the headphones are on and nearby.")
        case .timeout: String(localized: "The headphones did not answer in time.")
        case .connectionLimitReached(let limit):
            String(localized: "Only \(limit) devices can be connected. Disconnect one first.")
        case .unknownDevice: String(localized: "That device is no longer paired.")
        case .unsupported: String(localized: "These headphones don't support that.")
        case .unexpectedReply: String(localized: "The headphones sent an unexpected reply.")
        case .permissionDenied:
            String(localized: "Allow EarHop to use Bluetooth in System Settings > Privacy & Security.")
        }
    }
}

/// One implementation per vendor protocol. The UI depends only on this.
///
/// Every call must honour cancellation and give up with ``DriverError/timeout``
/// rather than wait forever. A driver releases its link when deallocated.
public protocol HeadphoneDriver: Sendable {
    /// Yields whenever the device changes by itself: battery, mode, sources or link.
    func changes() async -> AsyncStream<Void>
    func state() async throws -> HeadphoneState
    func setVolume(_ volume: Double) async throws
    func setNoiseMode(_ mode: NoiseMode) async throws
    func setSpatialAudio(_ setting: SpatialAudio) async throws
    func connect(deviceID: PairedDevice.ID) async throws
    /// Disconnecting this Mac may drop the link before any reply; that is success.
    func disconnect(deviceID: PairedDevice.ID) async throws
    /// Drops the headphones from this Mac, as the Bluetooth menu would.
    func disconnectFromThisMac() async throws
    /// Re-establishes the link between this Mac and the headphones.
    /// `nil` picks the first of ``knownHeadphones()``.
    func reconnect(to id: KnownHeadphones.ID?) async throws
    /// What can be connected, as the system remembers it.
    func knownHeadphones() async -> [KnownHeadphones]
}
