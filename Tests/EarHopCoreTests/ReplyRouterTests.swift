import Foundation
import Testing

@testable import EarHopCore

struct ReplyRouterTests {
    private let first = MACAddress([2, 0, 0, 0, 0, 1])!
    private let second = MACAddress([2, 0, 0, 0, 0, 2])!

    private func status(_ block: UInt8, _ function: UInt8, _ payload: [UInt8]) -> BMAP.Packet {
        BMAP.Packet(block: block, function: function, operator: .status, payload: Data(payload))
    }

    @Test func answersTheWaitingRequest() {
        var router = BMAP.ReplyRouter()
        router.expect(.battery)
        #expect(router.route(status(2, 2, [80])) == .reply)
    }

    @Test func aLaterChangeIsNewsButARepeatIsNot() {
        var router = BMAP.ReplyRouter()
        router.expect(.battery)
        _ = router.route(status(2, 2, [80]))
        #expect(router.route(status(2, 2, [80])) == .ignored)
        #expect(router.route(status(2, 2, [70])) == .news)
    }

    @Test func anotherDevicesInfoDoesNotAnswerTheRequest() {
        var router = BMAP.ReplyRouter()
        router.expect(.deviceInfo(first))
        _ = router.route(status(4, 5, first.bytes + [1, 0, 0]))
        router.expect(.deviceInfo(second))
        #expect(router.route(status(4, 5, first.bytes + [1, 0, 0])) == .ignored)
        #expect(router.route(status(4, 5, second.bytes + [0, 0, 0])) == .reply)
    }

    @Test func anErrorAnswersTheRequestThatCausedIt() {
        var router = BMAP.ReplyRouter()
        router.expect(.deviceInfo(first))
        let error = BMAP.Packet(block: 4, function: 5, operator: .error, payload: Data([4]))
        #expect(router.route(error) == .reply)
    }

    @Test func aLateAcknowledgementDoesNotAnswerARead() {
        var router = BMAP.ReplyRouter()
        router.expect(.noiseMode)
        let ack = BMAP.Packet(block: 31, function: 3, operator: .processing, payload: Data())
        #expect(router.route(ack) != .reply)
        #expect(router.route(status(31, 3, [1])) == .reply)
    }

    @Test func anAcknowledgementAnswersAWrite() {
        var router = BMAP.ReplyRouter()
        router.expect(.selectMode(.aware))
        let ack = BMAP.Packet(block: 31, function: 3, operator: .processing, payload: Data())
        #expect(router.route(ack) == .reply)
    }

    @Test func aModeDumpCollectsPartsUntilTheResult() {
        var router = BMAP.ReplyRouter()
        router.expect(.allModes)
        func packet(_ function: UInt8, _ op: BMAP.Operator) -> BMAP.Packet {
            BMAP.Packet(block: 31, function: function, operator: op, payload: Data())
        }
        #expect(router.route(packet(1, .processing)) == .ignored)
        #expect(router.route(packet(6, .processing)) == .ignored)
        #expect(router.route(packet(6, .status)) == .part)
        #expect(router.route(packet(6, .status)) == .part)
        #expect(router.route(packet(6, .result)) == .ignored)
        #expect(router.route(packet(1, .result)) == .reply)
    }

    /// Each of these used to reload everything, and our own subscribe reply could do so forever.
    @Test(arguments: [(9, 2), (5, 1), (1, 7), (31, 8)] as [(UInt8, UInt8)])
    func whatTheAppDoesNotShowIsNotNews(block: UInt8, function: UInt8) {
        var router = BMAP.ReplyRouter()
        #expect(router.route(status(block, function, [1])) == .ignored)
    }

    @Test func nothingIsAReplyAfterGivingUp() {
        var router = BMAP.ReplyRouter()
        router.expect(.battery)
        router.abandon()
        #expect(router.route(status(2, 2, [80])) == .news)
    }
}
