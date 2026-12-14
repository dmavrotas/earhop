import Testing

@testable import EarHopCore

/// Behaviour that only shows with a slow, failing or chatty device.
@MainActor
struct SlowDeviceTests {
    private let driver = FakeDriver()

    private func startedStore() async -> HeadphoneStore {
        let store = HeadphoneStore(driver: driver)
        await store.start()
        return store
    }

    @Test func anOlderReadNeverOverwritesANewerOne() async throws {
        let store = await startedStore()
        await driver.holdNext()
        let first = Task { await store.refresh() }
        await driver.waitUntilHeld()
        try await driver.change { $0.name = "Renamed" }
        let second = Task { await store.refresh() }
        await driver.release()
        await first.value
        await second.value
        #expect(store.state?.name == "Renamed")
    }

    @Test func dropsRepliesFromAReplacedDriver() async {
        let store = await startedStore()
        await driver.holdNext()
        let stale = Task { await store.refresh() }
        await driver.waitUntilHeld()
        await store.use(MockDriver(scenario: .quietComfortUltra))
        await driver.release()
        await stale.value
        #expect(store.state?.name == "Bose QuietComfort Ultra")
    }

    @Test func showsChangesPushedByTheDevice() async throws {
        let store = await startedStore()
        try await driver.change { $0.batteryPercent = 5 }
        while store.state?.batteryPercent != 5 { await Task.yield() }
        #expect(store.state?.batteryPercent == 5)
    }

    @Test func aTransientErrorKeepsTheLastStateAndClearsOnSuccess() async {
        let store = await startedStore()
        await driver.failNext(DriverError.timeout)
        await store.refresh()
        #expect(store.state != nil)
        #expect(store.errorMessage == DriverError.timeout.errorDescription)
        await store.refresh()
        #expect(store.errorMessage == nil)
    }

    @Test func cancellationIsNotAnError() async {
        let store = await startedStore()
        await driver.failNext(CancellationError())
        await store.refresh()
        #expect(store.state != nil)
        #expect(store.errorMessage == nil)
    }

    @Test func sendsOnlyTheLatestVolumeWhileBusy() async {
        let store = await startedStore()
        await driver.holdNext()
        let first = Task { await store.setVolume(0.1) }
        await driver.waitUntilHeld()
        await store.setVolume(0.2)
        await store.setVolume(0.9)
        await store.refresh()
        #expect(store.volume == 0.9)
        await driver.release()
        await first.value
        #expect(await driver.volumeWrites == [0.1, 0.9])
        #expect(store.volume == 0.9)
    }

    @Test func showsTheChosenModeWhileTheDeviceIsBusy() async {
        let store = await startedStore()
        await driver.holdNext()
        let task = Task { await store.select(NoiseMode.aware) }
        await driver.waitUntilHeld()
        #expect(store.pendingNoiseMode == .aware)
        await driver.release()
        await task.value
        #expect(store.pendingNoiseMode == nil)
        #expect(store.state?.noiseMode == .aware)
    }

    @Test func quickModeChangesAreWrittenOneAtATimeAndTheLastWins() async {
        let store = await startedStore()
        await driver.holdNext()
        let first = Task { await store.select(NoiseMode.aware) }
        await driver.waitUntilHeld()
        await store.select(NoiseMode.quiet)
        await store.select(NoiseMode.aware)
        await store.select(NoiseMode.quiet)
        #expect(await driver.modeWrites == [.aware])
        #expect(store.pendingNoiseMode == .quiet)
        await driver.release()
        await first.value
        #expect(await driver.modeWrites == [.aware, .quiet])
        #expect(store.state?.noiseMode == .quiet)
        #expect(store.pendingNoiseMode == nil)
        #expect(store.errorMessage == nil)
    }

    @Test func ignoresRepeatClicksOnABusyDevice() async throws {
        let store = await startedStore()
        try await driver.change { $0.devices[1].isConnected = false }
        await store.refresh()
        let tablet = try #require(store.state?.devices.last)
        await driver.holdNext()
        let task = Task { await store.toggle(tablet) }
        await driver.waitUntilHeld()
        #expect(store.busyDevices == [tablet.id])
        await store.toggle(tablet)
        await driver.release()
        await task.value
        #expect(await driver.connectCalls == 1)
        #expect(store.busyDevices.isEmpty)
    }

    @Test func dropsTheConfirmationWhenTheMacDisconnectsElsewhere() async throws {
        let store = await startedStore()
        let mac = try #require(store.state?.devices.first)
        await store.toggle(mac)
        try await driver.change { $0.devices[0].isConnected = false }
        await store.refresh()
        #expect(store.pendingDisconnect == nil)
    }
}
