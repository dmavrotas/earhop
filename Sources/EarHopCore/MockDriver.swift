import Foundation

/// Demo data. Stands in for real hardware until the Bluetooth driver exists.
public enum MockScenario: String, Sendable, CaseIterable, Identifiable {
    case quietComfort = "QuietComfort"
    case quietComfortUltra = "QuietComfort Ultra"
    case disconnected = "No headphones"

    public var id: Self { self }
}

public actor MockDriver: HeadphoneDriver {
    private var current: HeadphoneState?
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(scenario: MockScenario = .quietComfort) {
        guard scenario != .disconnected else { return }
        current = HeadphoneState(
            name: "Bose \(scenario.rawValue)",
            batteryPercent: 72,
            noiseModes: [.quiet, .aware, NoiseMode(id: 2, name: "Focus")],
            noiseMode: .quiet,
            spatialAudio: scenario == .quietComfortUltra ? .off : nil,
            volume: 0.55,
            maxConnections: 2,
            devices: [
                PairedDevice(id: "mac", name: "MacBook Pro", kind: .mac, isThisMac: true, isConnected: true),
                PairedDevice(id: "phone", name: "iPhone", kind: .phone, isConnected: true),
                PairedDevice(id: "tablet", name: "iPad", kind: .tablet),
            ]
        )
    }

    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeListener(id) }
        }
        return stream
    }

    public func state() throws -> HeadphoneState {
        let state = try known()
        guard state.devices.contains(where: { $0.isThisMac && $0.isConnected }) else {
            throw DriverError.notConnected
        }
        return state
    }

    public func setVolume(_ volume: Double) throws {
        var state = try state()
        state.volume = min(max(volume, 0), 1)
        update(state)
    }

    public func setNoiseMode(_ mode: NoiseMode) throws {
        var state = try state()
        guard state.noiseModes.contains(mode) else { throw DriverError.unsupported }
        state.noiseMode = mode
        update(state)
    }

    public func setSpatialAudio(_ setting: SpatialAudio) throws {
        var state = try state()
        guard state.spatialAudio != nil else { throw DriverError.unsupported }
        state.spatialAudio = setting
        update(state)
    }

    public func connect(deviceID: PairedDevice.ID) throws {
        var state = try state()
        let index = try index(of: deviceID, in: state)
        guard !state.devices[index].isConnected else { return }
        guard state.devices.filter(\.isConnected).count < state.maxConnections else {
            throw DriverError.connectionLimitReached(state.maxConnections)
        }
        state.devices[index].isConnected = true
        update(state)
    }

    public func disconnect(deviceID: PairedDevice.ID) throws {
        var state = try state()
        state.devices[try index(of: deviceID, in: state)].isConnected = false
        update(state)
    }

    public func disconnectFromThisMac() throws {
        let mac = try state().devices.first(where: \.isThisMac)
        guard let mac else { throw DriverError.unknownDevice }
        try disconnect(deviceID: mac.id)
    }

    public func knownHeadphones() -> [KnownHeadphones] {
        current.map { [KnownHeadphones(id: $0.name, name: $0.name)] } ?? []
    }

    public func reconnect(to id: KnownHeadphones.ID?) throws {
        var state = try known()
        guard let index = state.devices.firstIndex(where: \.isThisMac) else {
            throw DriverError.unknownDevice
        }
        state.devices[index].isConnected = true
        update(state)
    }

    private func update(_ state: HeadphoneState) {
        current = state
        listeners.values.forEach { $0.yield() }
    }

    private func removeListener(_ id: UUID) {
        listeners[id] = nil
    }

    private func known() throws -> HeadphoneState {
        guard let current else { throw DriverError.notConnected }
        return current
    }

    private func index(of id: PairedDevice.ID, in state: HeadphoneState) throws -> Int {
        guard let index = state.devices.firstIndex(where: { $0.id == id }) else {
            throw DriverError.unknownDevice
        }
        return index
    }
}
