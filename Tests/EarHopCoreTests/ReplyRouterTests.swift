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

    @Test func nothingIsAReplyAfterGivingUp() {
        var router = BMAP.ReplyRouter()
        router.expect(.battery)
        router.abandon()
        #expect(router.route(status(2, 2, [80])) == .news)
    }
}
