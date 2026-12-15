import Foundation

/// Carries read requests to the headphones. Implementations time out and honour cancellation.
public protocol BMAPTransport: Sendable {
    func ask(_ request: BMAP.ReadRequest) async throws -> BMAP.Packet
    /// Yields when the headphones speak unprompted or the link drops.
    func changes() async -> AsyncStream<Void>
}

/// Read-only so far: controls arrive once each write has been tested on hardware.
public struct BoseDriver: HeadphoneDriver {
    private let transport: any BMAPTransport

    public init(transport: any BMAPTransport) {
        self.transport = transport
    }

    public func changes() async -> AsyncStream<Void> {
        await transport.changes()
    }

    public func state() async throws -> HeadphoneState {
        guard let list = try await read(.pairedDevices, BMAP.pairedDevices) else {
            throw DriverError.unexpectedReply
        }
        var devices: [PairedDevice] = []
        for address in list.addresses {
            guard let info = try await read(.deviceInfo(address), BMAP.deviceInfo) else { continue }
            devices.append(PairedDevice(info))
        }
        let name = try await read(.productName) { String(decoding: $0.dropFirst(), as: UTF8.self) }
        let mode = try await read(.noiseMode) { $0.first }
        return HeadphoneState(
            name: name ?? "Bose Headphones",
            batteryPercent: try await read(.battery, BMAP.battery),
            noiseModes: [.quiet, .aware],
            noiseMode: mode == 0 ? .quiet : mode == 1 ? .aware : nil,
            spatialAudio: nil,
            volume: nil,
            maxConnections: 2,
            devices: devices,
            canControl: false
        )
    }

    public func setVolume(_ volume: Double) async throws { throw DriverError.unsupported }
    public func setNoiseMode(_ mode: NoiseMode) async throws { throw DriverError.unsupported }
    public func setSpatialAudio(_ setting: SpatialAudio) async throws { throw DriverError.unsupported }
    public func connect(deviceID: PairedDevice.ID) async throws { throw DriverError.unsupported }
    public func disconnect(deviceID: PairedDevice.ID) async throws { throw DriverError.unsupported }

    public func reconnect() async throws {
        _ = try await transport.ask(.battery)
    }

    /// `nil` when the headphones decline or send something we can't parse.
    private func read<Value>(_ request: BMAP.ReadRequest, _ parse: (Data) -> Value?) async throws -> Value? {
        let reply = try await transport.ask(request)
        return reply.operator == .status ? parse(reply.payload) : nil
    }
}

extension PairedDevice {
    fileprivate init(_ info: BMAP.DeviceInfo) {
        let isThisMac = info.status & 0x02 != 0
        // The protocol has no known device type, so go by the name.
        let kind: Kind =
            if info.name.localizedCaseInsensitiveContains("phone") {
                .phone
            } else if info.name.localizedCaseInsensitiveContains("iPad") {
                .tablet
            } else if isThisMac || info.name.localizedCaseInsensitiveContains("Mac") {
                .mac
            } else {
                .other
            }
        self.init(
            id: info.address.description, name: info.name, kind: kind,
            isThisMac: isThisMac, isConnected: info.status & 0x01 != 0)
    }
}
