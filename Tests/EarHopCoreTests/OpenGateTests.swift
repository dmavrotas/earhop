import Testing

@testable import EarHopCore

@Suite struct OpenGateTests {
    private let start = ContinuousClock.now

    private func gate(failures: Int) -> OpenGate {
        var gate = OpenGate(pauses: [.seconds(10), .seconds(30)])
        for _ in 0..<failures { gate.failed(at: start) }
        return gate
    }

    @Test func allowsTheFirstAttempt() {
        #expect(gate(failures: 0).allows(at: start))
    }

    @Test(arguments: [(1, 10), (2, 30)])
    func waitsLongerAfterEachFailure(failures: Int, pause: Int) {
        let gate = gate(failures: failures)

        #expect(!gate.allows(at: start + .seconds(pause - 1)))
        #expect(gate.allows(at: start + .seconds(pause)))
    }

    @Test func saysHowLongToWaitBeforeTheNextAttempt() {
        #expect(gate(failures: 0).nextPause == nil)
        #expect(gate(failures: 1).nextPause == .seconds(10))
        #expect(gate(failures: 2).nextPause == .seconds(30))
        #expect(gate(failures: 3).nextPause == nil)
    }

    @Test func givesUpOnceThePausesRunOut() {
        #expect(!gate(failures: 3).allows(at: start + .seconds(86_400)))
    }

    @Test func resettingStartsOver() {
        var gate = gate(failures: 3)
        gate.reset()

        #expect(gate.allows(at: start))
    }
}
