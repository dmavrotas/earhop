import Foundation

extension BMAP {
    public struct DeviceList: Equatable, Sendable {
        /// Not yet understood well enough to interpret.
        public let flags: UInt8
        public let addresses: [MACAddress]
    }

    public struct DeviceInfo: Equatable, Sendable {
        public let address: MACAddress
        public let status: UInt8
        public let name: String
    }

    public static func battery(_ payload: Data) -> Int? {
        guard let percent = payload.first, percent <= 100 else { return nil }
        return Int(percent)
    }

    /// `[flags, address × n]`
    public static func pairedDevices(_ payload: Data) -> DeviceList? {
        let bytes = [UInt8](payload)
        guard !bytes.isEmpty, (bytes.count - 1).isMultiple(of: 6) else { return nil }
        let addresses = stride(from: 1, to: bytes.count, by: 6).compactMap { MACAddress(bytes[$0..<$0 + 6]) }
        return DeviceList(flags: bytes[0], addresses: addresses)
    }

    /// `[address × 6, status, unknown × 2, name…]`
    public static func deviceInfo(_ payload: Data) -> DeviceInfo? {
        let bytes = [UInt8](payload)
        guard bytes.count >= 9, let address = MACAddress(bytes[0..<6]) else { return nil }
        return DeviceInfo(address: address, status: bytes[6], name: String(decoding: bytes[9...], as: UTF8.self))
    }
}
