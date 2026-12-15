import CoreBluetooth
import EarHopCore
import IOBluetooth

/// The RFCOMM link to a connected Bose headset. IOBluetooth delivers on the main run loop.
@MainActor
public final class BoseLink: NSObject, BMAPTransport {
    private static let boseVendorID = 0x009E
    private static let fallbackChannels: [BluetoothRFCOMMChannelID] = [8, 2, 9]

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
                return try await perform(request)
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

    private func drop() {
        channel = nil
    }

    private func openChannel() async throws -> IOBluetoothRFCOMMChannel {
        if let channel, channel.raw.isOpen() { return channel.raw }
        drop()
        try await requirePermission()
        watchForConnections()
        let device = try await connectedBoseDevice()

        var ids = Self.fallbackChannels
        var advertised: BluetoothRFCOMMChannelID = 0
        if record(device, 0x1101)?.getRFCOMMChannelID(&advertised) == kIOReturnSuccess {
            // macOS can fail the first open after the session comes up, so try this one twice.
            ids = [advertised, advertised] + ids.filter { $0 != advertised }
        }
        for id in ids {
            try Task.checkCancellation()
            decoder = BMAP.Decoder()
            router = BMAP.ReplyRouter()
            do {
                try await opening.wait(for: .seconds(3)) {
                    var opened: IOBluetoothRFCOMMChannel?
                    let result = device.openRFCOMMChannelAsync(&opened, withChannelID: id, delegate: self)
                    openingChannel = opened
                    if result != kIOReturnSuccess { opening.finish(.failure(DriverError.notConnected)) }
                }
                if let openingChannel {
                    let handle = ChannelHandle(openingChannel)
                    channel = handle
                    self.openingChannel = nil
                    subscribe(handle.raw)
                    // A failed write drops the channel; don't hand back a closing one.
                    guard channel === handle else { throw DriverError.notConnected }
                    return handle.raw
                }
            } catch is DriverError {
                _ = openingChannel.map(ChannelHandle.init)
                openingChannel = nil
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        throw DriverError.notConnected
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
            // Give the headset a moment to offer its services.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                self?.notify()
            }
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
        drop()
        reply.finish(.failure(DriverError.notConnected))
        notify()
    }
}
