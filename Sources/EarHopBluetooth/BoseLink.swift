import AppKit
import CoreBluetooth
import EarHopCore
import IOBluetooth
import OSLog

/// The RFCOMM link to a connected Bose headset. IOBluetooth delivers on the main run loop.
@MainActor
public final class BoseLink: NSObject, BMAPTransport {
    private static let boseVendorID = 0x009E
    private static let log = Logger(subsystem: "io.github.dmavrotas.earhop", category: "link")

    private var channel: ChannelHandle?
    private var decoder = BMAP.Decoder()
    private var router = BMAP.ReplyRouter()
    private var parts: [BMAP.Packet] = []
    private let reply = Waiter<BMAP.Packet>()
    private let opening = Waiter<Void>()
    private var openingChannel: IOBluetoothRFCOMMChannel?
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var lastExchange: Task<Void, Never>?
    private var permission: CBCentralManager?
    private var connectWatch: ConnectWatch?
    /// Set while quitting or asleep, so that pending work cannot open a channel again.
    private var isSuspended = false
    private var gate = OpenGate()
    private var departure: DepartureWatch?
    /// Whether the open channel has ever replied. An open alone proves nothing.
    private var hasAnswered = false
    /// Counts calls to `close()`, to tell an abandoned open from a refused one.
    private var closures = 0
    private var retry: Task<Void, Never>?
    /// Set from hanging up until the headset has left, so nothing reconnects it meanwhile.
    private var isHangingUp = false
    private let connecting = Waiter<Void>()
    /// The headset being connected, until macOS says how that went.
    private var connectingTo: String?
    /// A headset we just connected is not ready for a channel before this.
    private var readyAt: ContinuousClock.Instant?

    public override init() {
        super.init()
        // Never leave the channel for macOS to clean up: close it before quitting or sleeping.
        NotificationCenter.default.addObserver(
            self, selector: #selector(suspend), name: NSApplication.willTerminateNotification, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(suspend), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(resume), name: NSWorkspace.didWakeNotification, object: nil)
    }

    /// Closes the channel now, including one still opening. The next request opens a new one.
    public func close() {
        closures += 1
        opening.finish(.failure(DriverError.notConnected))
        reply.finish(.failure(DriverError.notConnected))
        openingChannel.map(ChannelHandle.init)?.close()
        openingChannel = nil
        drop()
    }

    @objc private func suspend() {
        isSuspended = true
        connecting.finish(.failure(DriverError.connectFailed))
        close()
    }

    @objc private func resume() {
        isSuspended = false
        resetGate()
        notifyOnceSettled()
    }

    /// For an attempt the user asks for, which should not wait.
    public func hangUp() async throws {
        let device = try await connectedBoseDevice()
        watchForDeparture(of: device)
        isHangingUp = true
        close()
        guard device.closeConnection() == kIOReturnSuccess else {
            isHangingUp = false
            throw DriverError.disconnectFailed
        }
        notifyOnceSettled()
    }

    public func knownHeadsets() async -> [KnownHeadphones] {
        guard CBManager.authorization == .allowedAlways else { return [] }
        return pairedBoseDevices().map { KnownHeadphones(id: $0.addressString, name: $0.name ?? "Bose") }
    }

    public func connectHost(_ id: KnownHeadphones.ID?) async throws {
        try await requirePermission()
        watchForConnections()
        let paired = pairedBoseDevices()
        guard let bose = paired.first(where: { id == nil || $0.addressString == id }) else {
            throw DriverError.notConnected
        }
        guard !bose.isConnected() else { return }
        connectingTo = bose.addressString
        defer { connectingTo = nil }
        do {
            // macOS itself gives up on an unreachable headset after about 16 seconds.
            try await connecting.wait(for: .seconds(25)) {
                if bose.openConnection(self) != kIOReturnSuccess {
                    connecting.finish(.failure(DriverError.connectFailed))
                }
            }
        } catch {
            // The headset may have connected by itself while we were asking.
            guard bose.isConnected() else { throw DriverError.connectFailed }
        }
        settle()
    }

    /// Called by IOBluetooth when `openConnection` finishes.
    @objc func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) {
        // A late answer to an attempt that was given up must not finish a newer one.
        guard device.addressString == connectingTo else { return }
        connecting.finish(status == kIOReturnSuccess ? .success(()) : .failure(DriverError.connectFailed))
    }

    public func retryNow() {
        isHangingUp = false
        resetGate()
    }

    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        return stream
    }

    public func ask(_ request: BMAP.Request) async throws -> BMAP.Packet {
        try await exchange(request).reply
    }

    public func askAll(_ request: BMAP.Request) async throws -> [BMAP.Packet] {
        try await exchange(request).parts
    }

    /// One request is on the wire at a time.
    private func exchange(_ request: BMAP.Request) async throws -> Answer {
        let previous = lastExchange
        let exchange = Task {
            await previous?.value
            do {
                return try await perform(request)
            } catch DriverError.timeout {
                // Just after a close, macOS can report a channel as open that never answers.
                // Resending is safe only because every write sets an absolute value. A toggle
                // added later must not be retried.
                drop()
                try await Task.sleep(for: .milliseconds(500))
                do {
                    return try await perform(request)
                } catch DriverError.timeout {
                    // Twice silent. If it never replied, that counts against reopening.
                    if !hasAnswered { linkFailed() }
                    drop()
                    throw DriverError.timeout
                }
            }
        }
        lastExchange = Task { _ = try? await exchange.value }
        return try await withTaskCancellationHandler {
            try await exchange.value
        } onCancel: {
            exchange.cancel()
        }
    }

    private func perform(_ request: BMAP.Request) async throws -> Answer {
        try Task.checkCancellation()
        let channel = try await openChannel()
        defer { router.abandon() }
        let final = try await reply.wait(for: .seconds(2)) {
            parts = []
            router.expect(request)
            write(request.bytes, to: channel)
        }
        hasAnswered = true
        resetGate()
        return Answer(reply: final, parts: parts)
    }

    private func write(_ data: Data, to channel: IOBluetoothRFCOMMChannel) {
        // The buffer must outlive the call; the completion callback frees it.
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: data.count, alignment: 1)
        buffer.copyBytes(from: data)
        let result = channel.writeAsync(
            buffer.baseAddress, length: UInt16(data.count), refcon: buffer.baseAddress)
        if result != kIOReturnSuccess {
            buffer.deallocate()
            drop()
            reply.finish(.failure(DriverError.notConnected))
        }
    }

    /// So that changes made on the headphones are reported. Only the blocks the app
    /// shows (battery, devices, listening modes), so it is not woken for anything else.
    private func subscribe(_ channel: IOBluetoothRFCOMMChannel) {
        write(BMAP.Request.subscribe(toBlocks: [2, 4, 31]).bytes, to: channel)
    }

    /// Closes at once: a quit may follow before a deferred close would run.
    private func drop() {
        channel?.close()
        channel = nil
    }

    private func openChannel() async throws -> IOBluetoothRFCOMMChannel {
        if let channel, channel.raw.isOpen() { return channel.raw }
        drop()
        try await requirePermission()
        watchForConnections()
        // The link can be up before the headset is ready for a channel.
        guard connectingTo == nil else { throw DriverError.notConnected }
        if let readyAt, readyAt > .now { try await Task.sleep(until: readyAt, clock: .continuous) }
        let device: IOBluetoothDevice
        do {
            device = try await connectedBoseDevice()
        } catch {
            // The headset has left, so the next arrival is a fresh start.
            isHangingUp = false
            resetGate()
            throw error
        }
        watchForDeparture(of: device)
        // Opening a channel to a headset that has left would connect it again.
        guard !isSuspended, !isHangingUp, device.isConnected() else { throw DriverError.notConnected }
        guard gate.allows(at: .now) else { throw DriverError.linkRefused }
        let closuresBefore = closures
        do {
            return try await open(device)
        } catch {
            // Closed by us (departure, sleep, quit): not the headset refusing.
            guard closures == closuresBefore else { throw DriverError.notConnected }
            linkFailed()
            Self.log.notice("Channel not opened: \(error, privacy: .public)")
            throw DriverError.linkRefused
        }
    }

    /// One attempt, with time to finish: abandoning a half-open channel, or asking again at
    /// once, can leave macOS refusing it until the headset reconnects.
    private func open(_ device: IOBluetoothDevice) async throws -> IOBluetoothRFCOMMChannel {
        // Only the serial port service the headphones advertise. Guessing channel numbers
        // could open the ones used for calls.
        var advertised: BluetoothRFCOMMChannelID = 0
        guard record(device, 0x1101)?.getRFCOMMChannelID(&advertised) == kIOReturnSuccess else {
            _ = device.performSDPQuery(nil)
            throw DriverError.notConnected
        }
        decoder = BMAP.Decoder()
        router = BMAP.ReplyRouter()
        defer {
            openingChannel.map(ChannelHandle.init)?.close()
            openingChannel = nil
        }
        try await opening.wait(for: .seconds(10)) {
            var opened: IOBluetoothRFCOMMChannel?
            let result = device.openRFCOMMChannelAsync(&opened, withChannelID: advertised, delegate: self)
            openingChannel = opened
            if result != kIOReturnSuccess { opening.finish(.failure(DriverError.notConnected)) }
        }
        guard let openingChannel else { throw DriverError.notConnected }
        let handle = ChannelHandle(openingChannel)
        channel = handle
        self.openingChannel = nil
        subscribe(handle.raw)
        // A failed write drops the channel; don't hand back a closing one.
        guard channel === handle else { throw DriverError.notConnected }
        hasAnswered = false
        Self.log.notice("Channel open")
        return handle.raw
    }

    private func requirePermission() async throws {
        if CBManager.authorization == .notDetermined {
            // Creating a manager makes macOS ask.
            permission = CBCentralManager()
            let deadline = ContinuousClock.now + .seconds(60)
            while CBManager.authorization == .notDetermined, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        guard CBManager.authorization == .allowedAlways else { throw DriverError.permissionDenied }
    }

    private func watchForConnections() {
        guard connectWatch == nil else { return }
        connectWatch = ConnectWatch { [weak self] in
            // Also when it connects by itself.
            self?.settle()
            // Give the headset a moment to offer its services.
            self?.notifyOnceSettled()
        }
    }

    private func linkFailed() {
        gate.failed(at: .now)
        retry?.cancel()
        guard let pause = gate.nextPause else { return }
        // Connect alerts arrive too early to drive this, so ask again ourselves.
        retry = Task { [weak self] in
            guard (try? await Task.sleep(for: pause)) != nil else { return }
            self?.notify()
        }
    }

    private func resetGate() {
        retry?.cancel()
        gate.reset()
    }

    private func watchForDeparture(of device: IOBluetoothDevice) {
        guard departure == nil else { return }
        departure = DepartureWatch(device) { [weak self] in self?.headsetLeft() }
    }

    private func headsetLeft() {
        departure = nil
        isHangingUp = false
        resetGate()
        close()
        notifyOnceSettled()
    }

    /// Holds back the channel while the headset's other profiles connect.
    private func settle() {
        readyAt = .now + .seconds(3)
    }

    /// macOS takes a moment to agree that a headset arrived or left.
    private func notifyOnceSettled() {
        Task { [weak self] in
            // Its other profiles are still connecting for the first couple of seconds.
            try? await Task.sleep(for: .seconds(3))
            self?.notify()
        }
    }

    /// Nothing is ever sent to a device whose vendor is not Bose.
    private func connectedBoseDevice() async throws -> IOBluetoothDevice {
        let connected = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
            .filter { $0.isConnected() }
        let unknown = connected.filter { vendorID($0) == nil }
        if !unknown.isEmpty, !connected.contains(where: { vendorID($0) == Self.boseVendorID }) {
            // Services are not cached yet, so ask for them.
            unknown.forEach { _ = $0.performSDPQuery(nil) }
            for _ in 0..<25 where unknown.contains(where: { vendorID($0) == nil }) {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        guard let bose = connected.first(where: { vendorID($0) == Self.boseVendorID }) else {
            throw DriverError.notConnected
        }
        return bose
    }

    /// macOS keeps the pairing and its services, so this works with the headset off.
    private func pairedBoseDevices() -> [IOBluetoothDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
            .filter { vendorID($0) == Self.boseVendorID }
    }

    private func vendorID(_ device: IOBluetoothDevice) -> Int? {
        // Device ID profile, VendorID attribute.
        record(device, 0x1200)?.getAttributeDataElement(0x0201)?.getNumberValue()?.intValue
    }

    private func record(_ device: IOBluetoothDevice, _ uuid: UInt16) -> IOBluetoothSDPServiceRecord? {
        device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: uuid))
    }

    private func notify() {
        listeners.values.forEach { $0.yield() }
    }
}

private struct Answer: Sendable {
    let reply: BMAP.Packet
    let parts: [BMAP.Packet]
}

extension BoseLink: @preconcurrency IOBluetoothRFCOMMChannelDelegate {
    public func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        guard rfcommChannel === openingChannel else { return }
        opening.finish(error == kIOReturnSuccess ? .success(()) : .failure(DriverError.notConnected))
    }

    public func rfcommChannelData(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int
    ) {
        guard rfcommChannel === channel?.raw else { return }
        for packet in decoder.append(Data(bytes: dataPointer, count: dataLength)) {
            switch router.route(packet) {
            case .reply: reply.finish(.success(packet))
            case .part: parts.append(packet)
            case .news: notify()
            case .ignored: break
            }
        }
    }

    public func rfcommChannelWriteComplete(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!, status error: IOReturn
    ) {
        refcon?.deallocate()
        guard error != kIOReturnSuccess, rfcommChannel === channel?.raw else { return }
        drop()
        reply.finish(.failure(DriverError.notConnected))
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        guard rfcommChannel === channel?.raw else { return }
        if !hasAnswered { linkFailed() }
        drop()
        reply.finish(.failure(DriverError.notConnected))
        notifyOnceSettled()
    }
}
