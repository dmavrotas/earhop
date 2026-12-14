import Foundation

extension BMAP {
    /// Decides what an incoming packet is: our answer, news from the device, or a repeat.
    public struct ReplyRouter: Sendable {
        public enum Route: Equatable, Sendable {
            case reply
            /// One of several packets that precede the reply.
            case part
            case news
            case ignored
        }

        private var pending: Request?
        /// Last payload per subject. Repeats must not count as news, or a refresh would loop.
        private var seen: [Data: Data] = [:]

        public init() {}

        public mutating func expect(_ request: Request) { pending = request }

        public mutating func abandon() { pending = nil }

        public mutating func route(_ packet: Packet) -> Route {
            // Device info is about one address, carried in the first six bytes.
            let isDeviceInfo = packet.block == 4 && packet.function == 5 && packet.operator == .status
            let address = isDeviceInfo ? Data(packet.payload.prefix(6)) : Data()
            let subject = Data([packet.block, packet.function]) + address
            let changed = seen.updateValue(packet.payload, forKey: subject) != packet.payload

            if let pending, pending.isDump, pending.block == packet.block {
                let isEnd = packet.operator == .result || packet.operator == .error
                if packet.function == pending.function, isEnd {
                    self.pending = nil
                    return .reply
                }
                if packet.function == 6, packet.operator == .status { return .part }
                if packet.function == pending.function || packet.function == 6 { return .ignored }
            }

            // An acknowledgement belongs to a write, never to a read.
            let isAcknowledgement = packet.operator == .processing || packet.operator == .result
            if let pending, pending.block == packet.block, pending.function == packet.function,
                !(pending.isRead && isAcknowledgement),
                !isDeviceInfo || address == pending.bytes.dropFirst(4)
            {
                self.pending = nil
                return .reply
            }
            return changed && Self.isShown(packet) ? .news : .ignored
        }

        /// Only what is on screen is worth a reload: battery, devices and listening modes.
        private static func isShown(_ packet: Packet) -> Bool {
            switch (packet.block, packet.function) {
            case (2, 2), (4, _), (31, 3), (31, 6): true
            default: false
            }
        }
    }
}
