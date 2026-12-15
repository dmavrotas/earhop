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

    func set(_ key: [UInt8], to payload: [UInt8]?) { replies[key] = payload }
    func failLink(at key: [UInt8]) { failingKey = key }

    func ask(_ request: BMAP.ReadRequest) throws -> BMAP.Packet {
        let key = [request.block, request.function] + request.bytes.dropFirst(4)
        if key == failingKey { throw DriverError.notConnected }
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
        #expect(state.noiseModes == [.quiet, .aware])
        #expect(state.volume == nil)
        #expect(state.canControl == false)
    }

    @Test func readsWhichDevicesAreConnectedAndWhichIsThisMac() async throws {
        let devices = try await driver.state().devices
        #expect(devices.map(\.name) == ["Desk Mac", "AlexPhone16"])
        #expect(devices.map(\.isConnected) == [true, false])
        #expect(devices.map(\.isThisMac) == [true, false])
        #expect(devices.map(\.kind) == [.mac, .phone])
    }

    @Test func aCustomModeSelectsNeitherPreset() async throws {
        await transport.set([31, 3], to: [0x02])
        #expect(try await driver.state().noiseMode == nil)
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

    @Test func refusesToChangeAnything() async {
        await #expect(throws: DriverError.unsupported) { try await driver.setNoiseMode(.aware) }
        await #expect(throws: DriverError.unsupported) { try await driver.connect(deviceID: "x") }
        await #expect(throws: DriverError.unsupported) { try await driver.disconnect(deviceID: "x") }
    }
}
