import Foundation

/// Carries requests to the headphones. Implementations time out and honour cancellation.
public protocol BMAPTransport: Sendable {
    func ask(_ request: BMAP.Request) async throws -> BMAP.Packet
    /// For requests answered by several packets: returns those before the final one.
    func askAll(_ request: BMAP.Request) async throws -> [BMAP.Packet]
    /// Yields when the headphones speak unprompted or the link drops.
    func changes() async -> AsyncStream<Void>
    /// Drops any wait left over from failed attempts.
    func retryNow() async
    func hangUp() async throws
    /// Connects a paired headset to this Mac, if it is not connected already.
    func connectHost(_ id: KnownHeadphones.ID?) async throws
    func knownHeadsets() async -> [KnownHeadphones]
}

extension BMAPTransport {
    public func retryNow() async {}
    public func hangUp() async throws { throw DriverError.unsupported }
    public func connectHost(_ id: KnownHeadphones.ID?) async throws {}
    public func knownHeadsets() async -> [KnownHeadphones] { [] }
}

/// Writes are added one at a time, after each is tried on hardware.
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
        let modes = try await modes()
        let slot = try await currentSlot()
        return HeadphoneState(
            name: name ?? "Bose Headphones",
            batteryPercent: try await read(.battery, BMAP.battery),
            noiseModes: modes,
            noiseMode: modes.first { $0.id == slot },
            spatialAudio: nil,
            volume: nil,
            maxConnections: 2,
            devices: devices,
            canManageDevices: false
        )
    }

    public func setVolume(_ volume: Double) async throws { throw DriverError.unsupported }
    public func setNoiseMode(_ mode: NoiseMode) async throws {
        // Only slots the headphones themselves list may be written.
        guard try await modes().contains(where: { $0.id == mode.id }) else { throw DriverError.unsupported }
        let reply = try await transport.ask(.selectMode(mode))
        guard reply.operator != .error else { throw DriverError.unsupported }
        // The headphones only acknowledge, then apply it a moment later.
        for _ in 0..<10 {
            if try await currentSlot() == mode.id { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw DriverError.timeout
    }
    public func setSpatialAudio(_ setting: SpatialAudio) async throws { throw DriverError.unsupported }
    public func connect(deviceID: PairedDevice.ID) async throws { throw DriverError.unsupported }
    public func disconnect(deviceID: PairedDevice.ID) async throws { throw DriverError.unsupported }

    public func disconnectFromThisMac() async throws {
        try await transport.hangUp()
    }

    public func knownHeadphones() async -> [KnownHeadphones] {
        await transport.knownHeadsets()
    }

    public func reconnect(to id: KnownHeadphones.ID?) async throws {
        await transport.retryNow()
        // Reading is left to the caller's refresh, once the headset has settled.
        try await transport.connectHost(id)
    }

    private func modes() async throws -> [NoiseMode] {
        let slots = try await transport.askAll(.allModes).compactMap { BMAP.modeSlot($0.payload) }
        // A slot can arrive twice if it changes during the dump; the later one wins.
        let bySlot = Dictionary(slots.map { ($0.mode.id, $0) }, uniquingKeysWith: { _, newer in newer })
        let modes = bySlot.values.filter(\.isInUse).map(\.mode).sorted { $0.id < $1.id }
        return modes.isEmpty ? [.quiet, .aware] : modes
    }

    private func currentSlot() async throws -> UInt8? {
        try await read(.noiseMode) { $0.first }
    }

    /// `nil` when the headphones decline or send something we can't parse.
    private func read<Value>(_ request: BMAP.Request, _ parse: (Data) -> Value?) async throws -> Value? {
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
