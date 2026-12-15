import Foundation

extension BMAP {
    /// Decides what an incoming packet is: our answer, news from the device, or a repeat.
    public struct ReplyRouter: Sendable {
        public enum Route: Equatable, Sendable {
            case reply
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

            // An acknowledgement belongs to a write, never to a read.
            let isAcknowledgement = packet.operator == .processing || packet.operator == .result
            if let pending, pending.block == packet.block, pending.function == packet.function,
                !(pending.isRead && isAcknowledgement),
                !isDeviceInfo || address == pending.bytes.dropFirst(4)
            {
                self.pending = nil
                return .reply
            }
            return changed ? .news : .ignored
        }
    }
}
