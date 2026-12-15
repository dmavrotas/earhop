import Foundation
import Testing

@testable import EarHopCore

struct BMAPTests {
    private let mac = MACAddress([0x0A, 0x1B, 0x2C, 0x3D, 0x4E, 0x5F])!

    @Test func everyReadRequestUsesTheGetOperator() {
        let requests: [BMAP.Request] = [
            .firmware, .productName, .battery, .noiseMode, .multipoint, .pairedDevices, .audioSource,
            .deviceInfo(mac),
        ]
        #expect(requests.allSatisfy { $0.bytes[2] == BMAP.Operator.get.rawValue })
    }

    @Test func encodesRequests() {
        #expect(Array(BMAP.Request.battery.bytes) == [0x02, 0x02, 0x01, 0x00])
        #expect(Array(BMAP.Request.noiseMode.bytes) == [0x1F, 0x03, 0x01, 0x00])
        #expect(Array(BMAP.Request.deviceInfo(mac).bytes) == [0x04, 0x05, 0x01, 0x06, 0x0A, 0x1B, 0x2C, 0x3D, 0x4E, 0x5F])
    }

    @Test func theOnlyWriteSwitchesBetweenPresetModes() {
        #expect(Array(BMAP.Request.selectMode(.quiet).bytes) == [0x1F, 0x03, 0x05, 0x02, 0x00, 0x01])
        #expect(Array(BMAP.Request.selectMode(.aware).bytes) == [0x1F, 0x03, 0x05, 0x02, 0x01, 0x01])
    }

    @Test func subscribesWithABigEndianBlockBitmap() {
        let request = BMAP.Request.subscribe(toBlocks: [1, 2, 4, 5, 31])
        #expect(Array(request.bytes) == [0x09, 0x02, 0x02, 0x05, 0x01, 0x80, 0x00, 0x00, 0x36])
        #expect(Array(BMAP.Request.allModes.bytes) == [0x1F, 0x01, 0x05, 0x00])
    }

    @Test func decodesPacketsSplitAcrossReads() {
        var decoder = BMAP.Decoder()
        #expect(decoder.append(Data([0x02, 0x02, 0x03])).isEmpty)
        #expect(decoder.append(Data([0x04, 0x50, 0xFF])).isEmpty)
        let packets = decoder.append(Data([0xFF, 0x00]))
        #expect(packets == [BMAP.Packet(block: 2, function: 2, operator: .status, payload: Data([0x50, 0xFF, 0xFF, 0x00]))])
    }

    @Test func decodesPacketsArrivingTogether() {
        var decoder = BMAP.Decoder()
        let packets = decoder.append(Data([0x1F, 0x03, 0x03, 0x01, 0x00, 0x02, 0x02, 0x04, 0x01, 0x05]))
        #expect(packets.map(\.operator) == [.status, .error])
    }

    @Test func dropsGarbageWithAnUnknownOperator() {
        var decoder = BMAP.Decoder()
        #expect(decoder.append(Data([0x00, 0x00, 0x0F, 0x00])).isEmpty)
        #expect(decoder.append(Data([0x02, 0x02, 0x03, 0x00])).count == 1)
    }

    @Test(arguments: [([0x50, 0xFF, 0xFF, 0x00], 80), ([0x64], 100)])
    func readsTheBattery(payload: [UInt8], percent: Int) {
        #expect(BMAP.battery(Data(payload)) == percent)
    }

    @Test(arguments: [[], [0xC8]] as [[UInt8]])
    func rejectsAnImpossibleBattery(payload: [UInt8]) {
        #expect(BMAP.battery(Data(payload)) == nil)
    }

    @Test func readsThePairedDeviceList() throws {
        let list = try #require(BMAP.pairedDevices(Data([0x01] + mac.bytes + mac.bytes)))
        #expect(list.flags == 0x01)
        #expect(list.addresses == [mac, mac])
    }

    @Test func rejectsATruncatedDeviceList() {
        #expect(BMAP.pairedDevices(Data([0x01, 0x0A, 0x1B])) == nil)
        #expect(BMAP.pairedDevices(Data()) == nil)
    }

    @Test func readsDeviceInfo() throws {
        let payload = Data(mac.bytes + [0x03, 0x00, 0x00] + Array("Test Mac".utf8))
        let info = try #require(BMAP.deviceInfo(payload))
        #expect(info.address == mac)
        #expect(info.status == 0x03)
        #expect(info.name == "Test Mac")
        #expect(BMAP.deviceInfo(payload.prefix(8)) == nil)
    }

    @Test func parsersAcceptSlicesOfALargerBuffer() {
        let buffer = Data([0xAA, 0xBB, 0x50])
        #expect(BMAP.battery(buffer.dropFirst(2)) == 80)
    }
}
