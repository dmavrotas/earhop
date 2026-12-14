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

    /// Everything the app can send. The private initialiser keeps this an allowlist:
    /// reads, plus only those writes that have been tried on hardware.
    public struct Request: Sendable {
        public let block: UInt8
        public let function: UInt8
        private let op: Operator
        private let payload: [UInt8]

        private init(_ block: UInt8, _ function: UInt8, _ payload: [UInt8] = [], op: Operator = .get) {
            self.block = block
            self.function = function
            self.payload = payload
            self.op = op
        }

        public static let firmware = Request(0, 5)
        public static let productName = Request(1, 2)
        public static let multipoint = Request(1, 10)
        public static let battery = Request(2, 2)
        public static let pairedDevices = Request(4, 4)
        public static let audioSource = Request(5, 1)
        public static let noiseMode = Request(31, 3)

        public static func deviceInfo(_ address: MACAddress) -> Request {
            Request(4, 5, address.bytes)
        }

        /// Asks for the settings of every listening mode; one reply arrives per mode.
        public static let allModes = Request(31, 1, op: .start)

        /// Asks the headphones to report changes in these blocks, for this connection only.
        public static func subscribe(toBlocks blocks: [UInt8]) -> Request {
            let bitmap = blocks.reduce(UInt32(0)) { $0 | 1 << UInt32($1) }
            return Request(9, 2, [1] + withUnsafeBytes(of: bitmap.bigEndian, Array.init), op: .setGet)
        }

        /// Switches to a listening mode, with the headphones' voice announcement.
        public static func selectMode(_ mode: NoiseMode) -> Request {
            Request(31, 3, [mode.id, 1], op: .start)
        }

        var isRead: Bool { op == .get }
        /// Answered by many packets, ending with a result.
        var isDump: Bool { block == 31 && function == 1 }

        public var bytes: Data {
            Data([block, function, op.rawValue, UInt8(payload.count)] + payload)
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
