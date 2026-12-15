import Foundation
import Testing

@testable import EarHopCore

/// Replies shaped like a QuietComfort Headphones unit, with made-up names and addresses.
private actor FakeTransport: BMAPTransport {
    static let mac: [UInt8] = [2, 0, 0, 0, 0, 1]
    static let phone: [UInt8] = [2, 0, 0, 0, 0, 2]

    var replies: [[UInt8]: [UInt8]] = [
        [1, 2]: [0x00] + Array("Test QC".utf8),
        [2, 2]: [0x50, 0xFF, 0xFF, 0x00],
        [31, 3]: [0x00],
        [4, 4]: [0x01] + mac + phone,
        [4, 5] + mac: mac + [0x03, 0x00, 0x01] + Array("Desk Mac".utf8),
        [4, 5] + phone: phone + [0x00, 0x00, 0x00] + Array("AlexPhone16".utf8),
    ]

    var failingKey: [UInt8]?
    var rejectsWrites = false
    var ignoresWrites = false
    private(set) var writes: [[UInt8]] = []

    /// A 47-byte mode description as sent by this model.
    static func mode(_ slot: UInt8, prompt: UInt8, configured: Bool, name: String = "") -> [UInt8] {
        let padded = Array(name.utf8) + Array(repeating: 0, count: 32 - name.utf8.count)
        let editable: UInt8 = slot > 1 ? 1 : 0
        return [slot, 0, prompt, editable, configured ? 1 : 0, 0] + padded + Array(repeating: 0, count: 9)
    }

    var modes = [
        mode(0, prompt: 1, configured: false, name: "Quiet"),
        mode(1, prompt: 2, configured: false, name: "Aware"),
        mode(2, prompt: 13, configured: true),
        mode(3, prompt: 0, configured: false),
    ]

    func setModes(_ modes: [[UInt8]]) { self.modes = modes }

    func askAll(_ request: BMAP.Request) throws -> [BMAP.Packet] {
        modes.map { BMAP.Packet(block: 31, function: 6, operator: .status, payload: Data($0)) }
    }

    func rejectWrites() { rejectsWrites = true }
    func ignoreWrites() { ignoresWrites = true }

    func set(_ key: [UInt8], to payload: [UInt8]?) { replies[key] = payload }
    func failLink(at key: [UInt8]) { failingKey = key }

    func ask(_ request: BMAP.Request) throws -> BMAP.Packet {
        let key = [request.block, request.function] + request.bytes.dropFirst(4)
        if key == failingKey { throw DriverError.notConnected }
        if request.bytes[2] == BMAP.Operator.start.rawValue {
            writes.append(Array(request.bytes))
            if !rejectsWrites, !ignoresWrites { replies[[31, 3]] = [request.bytes[4]] }
            return BMAP.Packet(
                block: request.block, function: request.function,
                operator: rejectsWrites ? .error : .processing, payload: Data(rejectsWrites ? [0x05] : []))
        }
        let payload = replies[key]
        return BMAP.Packet(
            block: request.block, function: request.function,
            operator: payload == nil ? .error : .status, payload: Data(payload ?? [0x04]))
    }

    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

struct BoseDriverTests {
    private let transport = FakeTransport()
    private var driver: BoseDriver { BoseDriver(transport: transport) }

    @Test func assemblesTheState() async throws {
        let state = try await driver.state()
        #expect(state.name == "Test QC")
        #expect(state.batteryPercent == 80)
        #expect(state.noiseMode == .quiet)
        #expect(state.noiseModes.map(\.name) == ["Quiet", "Aware", "Focus"])
        #expect(state.volume == nil)
        #expect(state.canSelectNoiseMode)
        #expect(!state.canManageDevices)
    }

    @Test func readsWhichDevicesAreConnectedAndWhichIsThisMac() async throws {
        let devices = try await driver.state().devices
        #expect(devices.map(\.name) == ["Desk Mac", "AlexPhone16"])
        #expect(devices.map(\.isConnected) == [true, false])
        #expect(devices.map(\.isThisMac) == [true, false])
        #expect(devices.map(\.kind) == [.mac, .phone])
    }

    @Test func aCustomModeIsSelectedByItsSlot() async throws {
        await transport.set([31, 3], to: [0x02])
        #expect(try await driver.state().noiseMode?.name == "Focus")
    }

    @Test func aModeOutsideTheListSelectsNothing() async throws {
        await transport.set([31, 3], to: [0x07])
        #expect(try await driver.state().noiseMode == nil)
    }

    @Test func theUsersOwnNameWins() async throws {
        await transport.setModes([FakeTransport.mode(2, prompt: 13, configured: true, name: "Deep work")])
        #expect(try await driver.state().noiseModes.map(\.name) == ["Deep work"])
    }

    @Test func aRepeatedSlotAppearsOnce() async throws {
        await transport.setModes([
            FakeTransport.mode(2, prompt: 13, configured: true),
            FakeTransport.mode(0, prompt: 1, configured: false),
            FakeTransport.mode(2, prompt: 12, configured: true),
        ])
        #expect(try await driver.state().noiseModes.map(\.name) == ["Quiet", "Music"])
    }

    @Test func fallsBackToTheTwoBuiltInModes() async throws {
        await transport.setModes([])
        #expect(try await driver.state().noiseModes == [.quiet, .aware])
    }

    @Test func switchesToACustomMode() async throws {
        let focus = try #require(try await driver.state().noiseModes.last)
        try await driver.setNoiseMode(focus)
        #expect(await transport.writes == [[0x1F, 0x03, 0x05, 0x02, 0x02, 0x01]])
    }

    @Test func neverSwitchesToASlotTheHeadphonesDidNotList() async {
        await #expect(throws: DriverError.unsupported) {
            try await driver.setNoiseMode(NoiseMode(id: 3, name: "Empty slot"))
        }
        #expect(await transport.writes.isEmpty)
    }

    @Test func survivesOptionalRepliesFailing() async throws {
        await transport.set([2, 2], to: nil)
        await transport.set([4, 5] + FakeTransport.phone, to: nil)
        let state = try await driver.state()
        #expect(state.batteryPercent == nil)
        #expect(state.devices.map(\.name) == ["Desk Mac"])
    }

    @Test func failsWithoutADeviceList() async {
        await transport.set([4, 4], to: nil)
        await #expect(throws: DriverError.unexpectedReply) { try await driver.state() }
    }

    @Test func aLinkLostPartwayIsNotAHalfState() async {
        await transport.failLink(at: [31, 3])
        await #expect(throws: DriverError.notConnected) { try await driver.state() }
    }

    @Test func switchesTheNoiseMode() async throws {
        try await driver.setNoiseMode(.aware)
        #expect(await transport.writes == [[0x1F, 0x03, 0x05, 0x02, 0x01, 0x01]])
        #expect(try await driver.state().noiseMode == .aware)
    }

    @Test func reportsARejectedSwitch() async {
        await transport.rejectWrites()
        await #expect(throws: DriverError.unsupported) { try await driver.setNoiseMode(.aware) }
    }

    @Test func reportsASwitchThatNeverTakesEffect() async {
        await transport.ignoreWrites()
        await #expect(throws: DriverError.timeout) { try await driver.setNoiseMode(.aware) }
    }

    @Test func stillRefusesEveryOtherChange() async {
        await #expect(throws: DriverError.unsupported) { try await driver.setSpatialAudio(.still) }
        await #expect(throws: DriverError.unsupported) { try await driver.connect(deviceID: "x") }
        await #expect(throws: DriverError.unsupported) { try await driver.disconnect(deviceID: "x") }
        #expect(await transport.writes.isEmpty)
    }
}
