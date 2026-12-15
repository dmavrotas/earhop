/// Limits attempts to open the link. Retrying a refused channel can leave the system's
/// Bluetooth stack stuck, and can feed itself through connection alerts.
public struct OpenGate: Sendable {
    private let pauses: [Duration]
    private var failures = 0
    private var lastFailure: ContinuousClock.Instant?

    /// One retry follows each pause; after the last, only ``reset()`` allows another.
    public init(pauses: [Duration] = [.seconds(10), .seconds(30)]) {
        self.pauses = pauses
    }

    public func allows(at now: ContinuousClock.Instant) -> Bool {
        guard let lastFailure else { return true }
        return failures <= pauses.count && now - lastFailure >= pauses[failures - 1]
    }

    /// How long after the latest failure another attempt is due, if one still is.
    public var nextPause: Duration? {
        failures > 0 && failures <= pauses.count ? pauses[failures - 1] : nil
    }

    public mutating func failed(at now: ContinuousClock.Instant) {
        failures += 1
        lastFailure = now
    }

    public mutating func reset() {
        failures = 0
        lastFailure = nil
    }
}
