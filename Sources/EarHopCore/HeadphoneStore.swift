import Observation

/// UI state and user intent. Views read it and call it; they never touch a driver.
@MainActor @Observable
public final class HeadphoneStore {
    public enum Phase: Equatable {
        case loading
        case disconnected
        case ready(HeadphoneState)
    }

    public private(set) var phase: Phase = .loading
    /// Offered for connecting while nothing is connected.
    public private(set) var known: [KnownHeadphones] = []
    /// Follows the slider at once, ahead of the device. `nil` if unsupported.
    public private(set) var volume: Double?
    /// Set while waiting for the user to confirm disconnecting this Mac.
    public private(set) var pendingDisconnect: PairedDevice?
    public private(set) var pendingNoiseMode: NoiseMode?
    public private(set) var pendingSpatialAudio: SpatialAudio?
    public private(set) var busyDevices: Set<PairedDevice.ID> = []
    public private(set) var isReconnecting = false

    private var actionError: String?
    private var refreshError: String?

    @ObservationIgnored private var driver: any HeadphoneDriver
    /// Bumped when the driver is replaced, so late replies can be discarded.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var needsRefresh = false
    @ObservationIgnored private var queuedVolume: Double?
    @ObservationIgnored private var isWritingVolume = false
    @ObservationIgnored private var isWritingMode = false

    public init(driver: any HeadphoneDriver) {
        self.driver = driver
    }

    public var state: HeadphoneState? {
        if case .ready(let state) = phase { state } else { nil }
    }

    public var errorMessage: String? { actionError ?? refreshError }

    /// Loads the state and keeps following the device's changes.
    public func start() async {
        let session = session
        let changes = await driver.changes()
        guard session == self.session else { return }
        listener?.cancel()
        listener = Task { [weak self] in
            for await _ in changes { await self?.refresh() }
        }
        await refresh()
    }

    public func use(_ driver: any HeadphoneDriver) async {
        session += 1
        self.driver = driver
        listener?.cancel()
        refreshTask?.cancel()
        refreshTask = nil
        phase = .loading
        known = []
        volume = nil
        queuedVolume = nil
        isWritingVolume = false
        isWritingMode = false
        pendingDisconnect = nil
        pendingNoiseMode = nil
        pendingSpatialAudio = nil
        busyDevices = []
        isReconnecting = false
        actionError = nil
        refreshError = nil
        await start()
    }

    /// Reads are serialised, so an older reply can never overwrite a newer one.
    /// Returns after a read that began no earlier than this call.
    public func refresh() async {
        needsRefresh = true
        if let refreshTask {
            await refreshTask.value
            return
        }
        let session = session
        let task = Task {
            while needsRefresh, session == self.session {
                needsRefresh = false
                await load()
            }
            if session == self.session { refreshTask = nil }
        }
        refreshTask = task
        await task.value
    }

    public func setVolume(_ volume: Double) async {
        let level = min(max(volume, 0), 1)
        self.volume = level
        queuedVolume = level
        // One writer at a time; it picks up whatever is latest.
        guard !isWritingVolume else { return }
        isWritingVolume = true
        let session = session
        actionError = nil
        while session == self.session, let next = queuedVolume {
            queuedVolume = nil
            do {
                try await driver.setVolume(next)
            } catch {
                if session == self.session { report(error) }
            }
        }
        guard session == self.session else { return }
        isWritingVolume = false
        await refresh()
    }

    public func select(_ mode: NoiseMode) async {
        pendingNoiseMode = mode
        // One writer at a time, or an earlier write would wait for a mode already replaced.
        guard !isWritingMode else { return }
        isWritingMode = true
        let session = session
        var written: NoiseMode?
        while session == self.session, let next = pendingNoiseMode, next != written {
            written = next
            await perform { try await $0.setNoiseMode(next) }
        }
        guard session == self.session else { return }
        isWritingMode = false
        pendingNoiseMode = nil
    }

    public func select(_ setting: SpatialAudio) async {
        let session = session
        pendingSpatialAudio = setting
        await perform { try await $0.setSpatialAudio(setting) }
        if session == self.session, pendingSpatialAudio == setting { pendingSpatialAudio = nil }
    }

    public func toggle(_ device: PairedDevice) async {
        guard !busyDevices.contains(device.id) else { return }
        pendingDisconnect = nil
        if device.isConnected, device.isThisMac {
            pendingDisconnect = device
        } else if device.isConnected {
            await withBusy(device) { try await $0.disconnect(deviceID: device.id) }
        } else {
            await withBusy(device) { try await $0.connect(deviceID: device.id) }
        }
    }

    public func confirmDisconnect() async {
        guard let device = pendingDisconnect else { return }
        pendingDisconnect = nil
        await withBusy(device) { try await $0.disconnect(deviceID: device.id) }
    }

    public func cancelDisconnect() {
        pendingDisconnect = nil
    }

    public func disconnectFromThisMac() async {
        pendingDisconnect = nil
        await perform {
            // Nothing connected means there is nothing left to do.
            do { try await $0.disconnectFromThisMac() } catch DriverError.notConnected {}
        }
    }

    public func reconnect(to id: KnownHeadphones.ID? = nil) async {
        guard !isReconnecting else { return }
        let session = session
        isReconnecting = true
        actionError = nil
        var failure: (any Error)?
        do {
            try await driver.reconnect(to: id)
        } catch {
            failure = error
        }
        guard session == self.session else { return }
        await refresh()
        guard session == self.session else { return }
        // Reported after the refresh, which would otherwise clear it.
        if let failure, state == nil { report(failure) }
        isReconnecting = false
    }

    private func withBusy(
        _ device: PairedDevice, _ action: (any HeadphoneDriver) async throws -> Void
    ) async {
        let session = session
        busyDevices.insert(device.id)
        await perform(action)
        if session == self.session { busyDevices.remove(device.id) }
    }

    private func perform(_ action: (any HeadphoneDriver) async throws -> Void) async {
        let session = session
        actionError = nil
        do {
            try await action(driver)
        } catch {
            if session == self.session { report(error) }
        }
        guard session == self.session else { return }
        await refresh()
    }

    private func report(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        actionError = error.localizedDescription
    }

    private func load() async {
        let session = session
        do {
            let state = try await driver.state()
            guard session == self.session else { return }
            // Whatever went wrong while there was nothing to show is over.
            if self.state == nil { actionError = nil }
            phase = .ready(state)
            refreshError = nil
            if !isWritingVolume { volume = state.volume }
        } catch {
            guard session == self.session, !(error is CancellationError) else { return }
            if error as? DriverError == .notConnected {
                phase = .disconnected
                refreshError = nil
                actionError = nil
            } else {
                // Keep what we last knew; a passing failure is not a disconnect.
                if phase == .loading { phase = .disconnected }
                refreshError = error.localizedDescription
            }
        }
        if phase == .disconnected {
            let remembered = await driver.knownHeadphones()
            if session == self.session { known = remembered }
        }
        dropStaleConfirmation()
    }

    private func dropStaleConfirmation() {
        guard let pending = pendingDisconnect else { return }
        if state?.devices.contains(where: { $0.id == pending.id && $0.isConnected }) != true {
            pendingDisconnect = nil
        }
    }
}
