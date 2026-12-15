import Testing

@testable import EarHopCore

private actor HangUpTransport: BMAPTransport {
    private(set) var hangUps = 0
    private(set) var requests = 0

    func ask(_ request: BMAP.Request) throws -> BMAP.Packet {
        requests += 1
        throw DriverError.linkRefused
    }

    func askAll(_ request: BMAP.Request) throws -> [BMAP.Packet] {
        requests += 1
        throw DriverError.linkRefused
    }

    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    func hangUp() { hangUps += 1 }
}

@MainActor
struct DisconnectTests {
    @Test func disconnectingNeedsNothingFromTheControlChannel() async throws {
        let transport = HangUpTransport()

        try await BoseDriver(transport: transport).disconnectFromThisMac()

        #expect(await transport.hangUps == 1)
        #expect(await transport.requests == 0)
    }

    @Test func theStoreShowsTheHeadphonesGoneAfterwards() async {
        let store = HeadphoneStore(driver: MockDriver(scenario: .quietComfort))
        await store.start()

        await store.disconnectFromThisMac()

        #expect(store.state == nil)
        #expect(store.errorMessage == nil)
    }
}

@MainActor
struct DisconnectWithNothingConnectedTests {
    @Test func isNotReportedAsAnError() async {
        let driver = FakeDriver()
        let store = HeadphoneStore(driver: driver)
        await driver.failNext(DriverError.permissionDenied)
        await store.start()
        await driver.failNextDisconnect(DriverError.notConnected)
        await driver.failNext(DriverError.permissionDenied)

        await store.disconnectFromThisMac()

        #expect(store.errorMessage == DriverError.permissionDenied.errorDescription)
    }
}

private actor ConnectTransport: BMAPTransport {
    private(set) var connects = 0
    private(set) var requests = 0

    func ask(_ request: BMAP.Request) throws -> BMAP.Packet {
        requests += 1
        throw DriverError.notConnected
    }

    func askAll(_ request: BMAP.Request) throws -> [BMAP.Packet] {
        requests += 1
        throw DriverError.notConnected
    }

    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
    private(set) var chosen: String?

    func connectHost(_ id: KnownHeadphones.ID?) {
        connects += 1
        chosen = id
    }

    func knownHeadsets() -> [KnownHeadphones] { [KnownHeadphones(id: "one", name: "Test QC")] }
}

@MainActor
struct ReconnectTests {
    @Test func connectsTheHeadsetWithoutSendingAnythingYet() async throws {
        let transport = ConnectTransport()

        try await BoseDriver(transport: transport).reconnect(to: "one")

        #expect(await transport.connects == 1)
        #expect(await transport.requests == 0)
        #expect(await transport.chosen == "one")
    }

    @Test func remembersTheHeadphonesOnceTheyAreGone() async {
        let store = HeadphoneStore(driver: MockDriver(scenario: .quietComfort))
        await store.start()

        await store.disconnectFromThisMac()

        #expect(store.known.map(\.name) == ["Bose QuietComfort"])
    }

    @Test func aFailedConnectIsReported() async {
        let driver = FakeDriver()
        let store = HeadphoneStore(driver: driver)
        await driver.failNext(DriverError.notConnected)
        await store.start()
        await driver.failNextReconnect(DriverError.connectFailed)
        await driver.failNext(DriverError.notConnected)

        await store.reconnect()

        #expect(store.errorMessage == DriverError.connectFailed.errorDescription)
    }
}
