// Hardware probe, for Bose devices only. It reads, unless run with `--mode-test`.
import AppKit
import CoreBluetooth
import EarHopBluetooth
import EarHopCore
import IOBluetooth

let boseVendorID = 0x009E

func say(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

func hex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined(separator: " ")
}

/// Runs the main run loop until `done` or the deadline. IOBluetooth delivers its events there.
@MainActor
func pump(for seconds: TimeInterval, until done: () -> Bool) -> Bool {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while !done() {
        guard Date() < deadline else { return false }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    return true
}

final class Link: NSObject, IOBluetoothRFCOMMChannelDelegate {
    private var decoder = BMAP.Decoder()
    private(set) var inbox: [BMAP.Packet] = []
    var channel: IOBluetoothRFCOMMChannel?

    func rfcommChannelData(
        _ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int
    ) {
        inbox += decoder.append(Data(bytes: dataPointer, count: dataLength))
    }

    /// Sends a request and keeps everything that arrives for a while.
    @MainActor
    func collect(_ request: BMAP.Request?, for seconds: TimeInterval, each: (BMAP.Packet) -> Void) {
        var shown = 0
        inbox.removeAll()
        if let request, let channel {
            var bytes = [UInt8](request.bytes)
            _ = channel.writeSync(&bytes, length: UInt16(bytes.count))
        }
        _ = pump(for: seconds) {
            while shown < inbox.count {
                each(inbox[shown])
                shown += 1
            }
            return false
        }
    }

    @MainActor
    func ask(_ request: BMAP.Request) -> BMAP.Packet? {
        guard let channel else { return nil }
        inbox.removeAll()
        var bytes = [UInt8](request.bytes)
        let result = channel.writeSync(&bytes, length: UInt16(bytes.count))
        guard result == kIOReturnSuccess else {
            say("  write failed: \(result)")
            return nil
        }
        func reply() -> BMAP.Packet? {
            inbox.first { $0.block == request.block && $0.function == request.function }
        }
        _ = pump(for: 2) { reply() != nil }
        return reply()
    }
}

func serviceRecord(_ device: IOBluetoothDevice, uuid: UInt16) -> IOBluetoothSDPServiceRecord? {
    device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: uuid))
}

func vendorID(_ device: IOBluetoothDevice) -> Int? {
    // Device ID profile, VendorID attribute.
    serviceRecord(device, uuid: 0x1200)?.getAttributeDataElement(0x0201)?.getNumberValue()?.intValue
}

@MainActor
func open(_ device: IOBluetoothDevice, channel id: BluetoothRFCOMMChannelID) -> Link? {
    // macOS can fail the first open after the session comes up, so try again.
    for attempt in 1...3 {
        let link = Link()
        var channel: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelSync(&channel, withChannelID: id, delegate: link)
        if result == kIOReturnSuccess {
            link.channel = channel
            return link
        }
        say("  channel \(id) attempt \(attempt): error \(String(format: "0x%08x", UInt32(bitPattern: result)))")
        _ = pump(for: 0.5) { false }
    }
    return nil
}

@MainActor
func probe() -> Int32 {
    // Creating a manager makes macOS ask for Bluetooth permission.
    let manager = CBCentralManager()
    _ = manager
    guard pump(for: 60, until: { CBManager.authorization != .notDetermined }),
        CBManager.authorization == .allowedAlways
    else {
        say("Bluetooth permission was not granted (state \(CBManager.authorization.rawValue)).")
        return 1
    }
    say("Bluetooth permission: granted")

    let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
    say("Paired devices visible to the sandbox: \(paired.count)")
    let connected = paired.filter { $0.isConnected() }
    for device in connected where vendorID(device) == nil {
        device.performSDPQuery(nil)
        _ = pump(for: 5) { vendorID(device) != nil }
    }
    guard let device = connected.first(where: { vendorID($0) == boseVendorID }) else {
        say("No connected Bose device found among \(connected.count) connected.")
        return 1
    }
    say("Found Bose device")

    var channels: [BluetoothRFCOMMChannelID] = []
    var advertised: BluetoothRFCOMMChannelID = 0
    if serviceRecord(device, uuid: 0x1101)?.getRFCOMMChannelID(&advertised) == kIOReturnSuccess {
        say("Serial port service advertises channel \(advertised)")
        channels = [advertised]
    }

    for id in channels {
        guard let link = open(device, channel: id) else { continue }
        defer { _ = link.channel?.close() }
        guard let firmware = link.ask(.firmware), firmware.operator == .status else {
            say("Channel \(id) is open but does not answer BMAP")
            continue
        }
        say("Channel \(id) speaks BMAP")
        if CommandLine.arguments.contains("--listen") {
            listen(link)
            return 0
        }
        report(link, firmware: firmware)
        _ = link.channel?.close()
        return checkDriver()
    }
    say("No channel answered.")
    return 1
}

/// Lists the listening modes, then prints what the headphones say unprompted.
@MainActor
func listen(_ link: Link) {
    link.collect(.allModes, for: 4) { packet in
        if packet.block == 31, packet.function == 6, packet.payload.count >= 47 {
            let bytes = [UInt8](packet.payload)
            let name = String(decoding: bytes[6..<38].prefix { $0 != 0 }, as: UTF8.self)
            say("slot \(bytes[0]) prompt \(bytes[1]),\(bytes[2]) editable \(bytes[3]) configured \(bytes[4]) name \(name)")
        } else {
            say("modes: [\(packet.block).\(packet.function)] \(packet.operator) [\(hex(packet.payload))]")
        }
    }
    let began = Date()
    func show(_ packet: BMAP.Packet) {
        say(String(format: "%5.1fs ", Date().timeIntervalSince(began))
            + "[\(packet.block).\(packet.function)] \(packet.operator) [\(hex(packet.payload))]")
    }
    say("subscribing")
    link.collect(.subscribe(toBlocks: [1, 2, 4, 5, 31]), for: 1, each: show)
    say("listening: press the mode button now")
    link.collect(nil, for: 45, each: show)
}

/// Exercises the same driver the app uses.
@MainActor
func checkDriver() -> Int32 {
    let link = BoseLink()
    defer { link.close() }
    var outcome: Result<HeadphoneState, any Error>?
    let began = Date()
    Task {
        do {
            outcome = .success(try await BoseDriver(transport: link).state())
        } catch {
            outcome = .failure(error)
        }
    }
    _ = pump(for: 30) { outcome != nil }
    say(String(format: "driver: read took %.1fs", Date().timeIntervalSince(began)))
    switch outcome {
    case .success(let state):
        say("driver: \(state.name), battery \(state.batteryPercent ?? -1)%, mode \(state.noiseMode?.name ?? "custom")")
        for device in state.devices {
            say("driver: \(device.name) connected=\(device.isConnected) thisMac=\(device.isThisMac) kind=\(device.kind)")
        }
        return 0
    case .failure(let error):
        say("driver failed: \(error)")
        return 1
    case nil:
        say("driver timed out")
        return 1
    }
}

@MainActor
func report(_ link: Link, firmware: BMAP.Packet) {
    say("firmware      \(String(decoding: firmware.payload, as: UTF8.self))")
    let requests: [(String, BMAP.Request)] = [
        ("product name", .productName), ("battery", .battery), ("noise mode", .noiseMode),
        ("multipoint", .multipoint), ("audio source", .audioSource), ("device list", .pairedDevices),
    ]
    var devices: BMAP.DeviceList?
    for (label, request) in requests {
        guard let reply = link.ask(request) else {
            say("\(label): no reply")
            continue
        }
        say("\(label): \(reply.operator) [\(hex(reply.payload))]")
        if label == "battery", let percent = BMAP.battery(reply.payload) { say("  -> \(percent)%") }
        if label == "device list", reply.operator == .status { devices = BMAP.pairedDevices(reply.payload) }
    }
    for address in devices?.addresses ?? [] {
        guard let reply = link.ask(.deviceInfo(address)) else {
            say("device \(address): no reply")
            continue
        }
        if reply.operator == .status, let info = BMAP.deviceInfo(reply.payload) {
            say("device \(address): status \(info.status) name \(info.name) [\(hex(reply.payload.prefix(9).suffix(3)))]")
        } else {
            say("device \(address): \(reply.operator) [\(hex(reply.payload))]")
        }
    }
}

/// Switches to the other preset and back, so the headphones end as they started.
@MainActor
func testModeSwitch() -> Int32 {
    var outcome: Int32?
    let link = BoseLink()
    defer { link.close() }
    let driver = BoseDriver(transport: link)
    Task {
        do {
            guard let original = try await driver.state().noiseMode else {
                say("mode test: a custom mode is active; choose Quiet or Aware first")
                outcome = 1
                return
            }
            let other: NoiseMode = original == .quiet ? .aware : .quiet
            say("mode test: now \(original.name), switching to \(other.name)")
            try await driver.setNoiseMode(other)
            say("mode test: headphones report \(try await driver.state().noiseMode?.name ?? "custom")")
            try await Task.sleep(for: .seconds(5))
            try await driver.setNoiseMode(original)
            say("mode test: restored, headphones report \(try await driver.state().noiseMode?.name ?? "custom")")
            outcome = 0
        } catch {
            say("mode test failed: \(error)")
            outcome = 1
        }
    }
    _ = pump(for: 90) { outcome != nil }
    return outcome ?? 1
}

_ = NSApplication.shared
exit(CommandLine.arguments.contains("--mode-test") ? testModeSwitch() : probe())
