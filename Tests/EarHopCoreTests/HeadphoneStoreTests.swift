import Testing

@testable import EarHopCore

@MainActor
struct HeadphoneStoreTests {
    private func store(_ scenario: MockScenario = .quietComfort) async -> HeadphoneStore {
        let store = HeadphoneStore(driver: MockDriver(scenario: scenario))
        await store.start()
        return store
    }

    private func device(_ name: String, in store: HeadphoneStore) throws -> PairedDevice {
        try #require(store.state?.devices.first { $0.name == name })
    }

    @Test func loadsTheHeadphoneState() async throws {
        let store = await store()
        let state = try #require(store.state)
        #expect(state.noiseModes.map(\.name) == ["Quiet", "Aware", "Focus"])
        #expect(state.devices.filter(\.isConnected).count == 2)
    }

    @Test func spatialAudioIsOfferedOnlyWhereSupported() async {
        #expect(await store(.quietComfort).state?.spatialAudio == nil)
        #expect(await store(.quietComfortUltra).state?.spatialAudio == .off)
    }

    @Test func changesTheNoiseMode() async {
        let store = await store()
        await store.select(NoiseMode.aware)
        #expect(store.state?.noiseMode == .aware)
    }

    @Test func rejectsAThirdConnection() async throws {
        let store = await store()
        await store.toggle(try device("iPad", in: store))
        #expect(store.errorMessage == DriverError.connectionLimitReached(2).errorDescription)
        #expect(try device("iPad", in: store).isConnected == false)
    }

    @Test func swapsOneDeviceForAnother() async throws {
        let store = await store()
        await store.toggle(try device("iPhone", in: store))
        await store.toggle(try device("iPad", in: store))
        #expect(try device("iPad", in: store).isConnected)
        #expect(try device("iPhone", in: store).isConnected == false)
        #expect(store.errorMessage == nil)
    }

    @Test func asksBeforeDisconnectingThisMac() async throws {
        let store = await store()
        let mac = try device("MacBook Pro", in: store)
        await store.toggle(mac)
        #expect(store.pendingDisconnect == mac)
        #expect(try device("MacBook Pro", in: store).isConnected)
    }

    @Test func keepsThisMacWhenCancelled() async throws {
        let store = await store()
        await store.toggle(try device("MacBook Pro", in: store))
        store.cancelDisconnect()
        #expect(store.pendingDisconnect == nil)
        #expect(store.state != nil)
    }

    @Test func confirmingDisconnectsAndReconnectRestores() async throws {
        let store = await store()
        await store.toggle(try device("MacBook Pro", in: store))
        await store.confirmDisconnect()
        #expect(store.phase == .disconnected)
        await store.reconnect()
        #expect(store.state != nil)
    }

    @Test func reportsNoHeadphones() async {
        #expect(await store(.disconnected).phase == .disconnected)
    }

    @Test(arguments: [(-0.5, 0.0), (0.4, 0.4), (1.7, 1.0)])
    func clampsTheVolume(requested: Double, expected: Double) async {
        let store = await store()
        await store.setVolume(requested)
        #expect(store.volume == expected)
    }
}
