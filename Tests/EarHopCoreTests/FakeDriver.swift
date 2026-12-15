@testable import EarHopCore

/// A driver that can stall, fail and push changes, like a real device.
actor FakeDriver: HeadphoneDriver {
    private let base = MockDriver()
    private var override: HeadphoneState?
    private var nextError: (any Error)?
    private var shouldHold = false
    private var held: CheckedContinuation<Void, Never>?
    private(set) var volumeWrites: [Double] = []
    private(set) var modeWrites: [NoiseMode] = []
    private(set) var connectCalls = 0
    private var listeners: [AsyncStream<Void>.Continuation] = []

    /// Makes the next call wait until `release()`.
    func holdNext() { shouldHold = true }

    func waitUntilHeld() async {
        while held == nil { await Task.yield() }
    }

    func release() {
        held?.resume()
        held = nil
    }

    func failNext(_ error: any Error) { nextError = error }

    /// Changes the device behind the app's back and announces it.
    func change(_ edit: @Sendable (inout HeadphoneState) -> Void) async throws {
        var state: HeadphoneState
        if let override { state = override } else { state = try await base.state() }
        edit(&state)
        override = state
        listeners.forEach { $0.yield() }
    }

    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        listeners.append(continuation)
        return stream
    }

    func state() async throws -> HeadphoneState {
        if let error = nextError {
            nextError = nil
            throw error
        }
        let snapshot: HeadphoneState
        if let override { snapshot = override } else { snapshot = try await base.state() }
        await gate()
        return snapshot
    }

    func setVolume(_ volume: Double) async throws {
        volumeWrites.append(volume)
        await gate()
        try await base.setVolume(volume)
    }

    func setNoiseMode(_ mode: NoiseMode) async throws {
        modeWrites.append(mode)
        await gate()
        try await base.setNoiseMode(mode)
    }

    func setSpatialAudio(_ setting: SpatialAudio) async throws {
        try await base.setSpatialAudio(setting)
    }

    func connect(deviceID: PairedDevice.ID) async throws {
        connectCalls += 1
        await gate()
        try await base.connect(deviceID: deviceID)
    }

    func disconnect(deviceID: PairedDevice.ID) async throws {
        try await base.disconnect(deviceID: deviceID)
    }

    private var disconnectError: (any Error)?

    func failNextDisconnect(_ error: any Error) { disconnectError = error }

    func disconnectFromThisMac() async throws {
        if let error = disconnectError {
            disconnectError = nil
            throw error
        }
        try await base.disconnectFromThisMac()
    }

    private var reconnectError: (any Error)?

    func failNextReconnect(_ error: any Error) { reconnectError = error }

    func knownHeadphones() async -> [KnownHeadphones] { await base.knownHeadphones() }

    func reconnect(to id: KnownHeadphones.ID?) async throws {
        if let error = reconnectError {
            reconnectError = nil
            throw error
        }
        try await base.reconnect(to: id)
    }

    private func gate() async {
        guard shouldHold else { return }
        shouldHold = false
        await withCheckedContinuation { held = $0 }
    }
}
