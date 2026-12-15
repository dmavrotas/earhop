import EarHopCore
import IOBluetooth

/// One callback-based operation awaited at a time, with a deadline.
@MainActor
final class Waiter<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, any Error>?
    private var timeout: Task<Void, Never>?

    func wait(for limit: Duration, start: () -> Void) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            timeout = Task {
                // A cancelled timer must not fail the operation that follows it.
                guard (try? await Task.sleep(for: limit)) != nil, !Task.isCancelled else { return }
                finish(.failure(DriverError.timeout))
            }
            start()
        }
    }

    func finish(_ result: Result<Value, any Error>) {
        timeout?.cancel()
        let waiting = continuation
        continuation = nil
        waiting?.resume(with: result)
    }
}

/// Closes the channel when released.
final class ChannelHandle {
    let raw: IOBluetoothRFCOMMChannel
    private var isClosed = false

    init(_ raw: IOBluetoothRFCOMMChannel) {
        self.raw = raw
    }

    func close() {
        isClosed = true
        raw.setDelegate(nil)
        _ = raw.close()
    }

    deinit {
        guard !isClosed else { return }
        // SAFETY: nothing else refers to the channel once its handle is gone.
        nonisolated(unsafe) let channel = raw
        DispatchQueue.main.async {
            channel.setDelegate(nil)
            _ = channel.close()
        }
    }
}

/// Calls `action` whenever a Bluetooth device connects, until released.
final class ConnectWatch {
    private let relay: Relay
    private let registration: IOBluetoothUserNotification?

    init(action: @escaping () -> Void) {
        relay = Relay(action: action)
        registration = IOBluetoothDevice.register(
            forConnectNotifications: relay, selector: #selector(Relay.connected(_:device:)))
    }

    deinit {
        registration?.unregister()
    }

    /// The registration may retain its target, so the target is not the owner.
    private final class Relay: NSObject {
        let action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
            action()
        }
    }
}

/// Calls `action` when the device disconnects, until released.
final class DepartureWatch {
    private let relay: Relay
    private let registration: IOBluetoothUserNotification?

    init(_ device: IOBluetoothDevice, action: @escaping () -> Void) {
        relay = Relay(action: action)
        registration = device.register(
            forDisconnectNotification: relay, selector: #selector(Relay.disconnected(_:device:)))
    }

    deinit {
        registration?.unregister()
    }

    /// The registration may retain its target, so the target is not the owner.
    private final class Relay: NSObject {
        let action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
            action()
        }
    }
}
