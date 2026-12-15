import Foundation

/// A Bluetooth device address.
public struct MACAddress: Hashable, Sendable, CustomStringConvertible {
    public let bytes: [UInt8]

    public init?(_ bytes: some Collection<UInt8>) {
        guard bytes.count == 6 else { return nil }
        self.bytes = Array(bytes)
    }

    public var description: String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}

/// Bose's messaging protocol: `[block, function, operator, length, payload…]`.
public enum BMAP {
    public enum Operator: UInt8, Sendable {
        case set, get, setGet, status, error, start, result, processing
    }

    public struct Packet: Equatable, Sendable {
        public var block: UInt8
        public var function: UInt8
        public var `operator`: Operator
        public var payload: Data

        public init(block: UInt8, function: UInt8, operator: Operator, payload: Data) {
            self.block = block
            self.function = function
            self.operator = `operator`
            self.payload = payload
        }
    }

    /// A request that only reads. There is deliberately no way to build one that writes.
    public struct ReadRequest: Sendable {
        public let block: UInt8
        public let function: UInt8
        private let payload: [UInt8]

        private init(_ block: UInt8, _ function: UInt8, _ payload: [UInt8] = []) {
            self.block = block
            self.function = function
            self.payload = payload
        }

        public static let firmware = ReadRequest(0, 5)
        public static let productName = ReadRequest(1, 2)
        public static let multipoint = ReadRequest(1, 10)
        public static let battery = ReadRequest(2, 2)
        public static let pairedDevices = ReadRequest(4, 4)
        public static let audioSource = ReadRequest(5, 1)
        public static let noiseMode = ReadRequest(31, 3)

        public static func deviceInfo(_ address: MACAddress) -> ReadRequest {
            ReadRequest(4, 5, address.bytes)
        }

        public var bytes: Data {
            Data([block, function, Operator.get.rawValue, UInt8(payload.count)] + payload)
        }
    }

    /// Reassembles packets from a byte stream.
    public struct Decoder: Sendable {
        private var buffer: [UInt8] = []

        public init() {}

        public mutating func append(_ data: Data) -> [Packet] {
            buffer.append(contentsOf: data)
            var packets: [Packet] = []
            while buffer.count >= 4 {
                // An unknown operator means we lost framing; there is no marker to resync on.
                guard let op = Operator(rawValue: buffer[2] & 0x0F) else {
                    buffer.removeAll()
                    break
                }
                let end = 4 + Int(buffer[3])
                guard buffer.count >= end else { break }
                packets.append(
                    Packet(block: buffer[0], function: buffer[1], operator: op, payload: Data(buffer[4..<end])))
                buffer.removeFirst(end)
            }
            return packets
        }
    }
}
