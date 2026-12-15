import Testing

@testable import EarHopCore

@MainActor
struct StaleMessageTests {
    @Test func absentHeadphonesLeaveNoMessageBehind() async {
        let driver = FakeDriver()
        let store = HeadphoneStore(driver: driver)
        await store.start()
        await driver.failNextReconnect(DriverError.linkRefused)
        await store.reconnect()
        await driver.failNext(DriverError.notConnected)
        await store.refresh()

        #expect(store.errorMessage == nil)
    }

    @Test func recoveringClearsTheMessage() async {
        let driver = FakeDriver()
        let store = HeadphoneStore(driver: driver)
        await driver.failNext(DriverError.linkRefused)
        await store.start()
        #expect(store.state == nil)
        #expect(store.errorMessage == DriverError.linkRefused.errorDescription)

        await store.refresh()

        #expect(store.errorMessage == nil)
    }
}
