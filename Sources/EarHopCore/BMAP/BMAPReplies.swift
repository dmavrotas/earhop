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

    public struct ModeSlot: Equatable, Sendable {
        public let mode: NoiseMode
        /// False for an empty custom slot.
        public let isInUse: Bool
    }

    /// Names for the spoken prompts, used when the user has not named a mode.
    private static let promptNames = [
        1: "Quiet", 2: "Aware", 3: "Transparent", 4: "Transparency", 5: "Masking", 6: "Comfort", 7: "Commute",
        8: "Outdoor", 9: "Workout", 10: "Home", 11: "Work", 12: "Music", 13: "Focus", 14: "Relax", 15: "Flight",
        16: "Airport", 17: "Driving", 18: "Training", 19: "Gym", 20: "Run", 21: "Walk", 22: "Hike", 23: "Talk",
        24: "Call", 25: "Whisper", 26: "Hearing", 27: "Learn", 28: "Podcast", 29: "Audiobook", 30: "Calm",
        31: "Sleep", 32: "Meditate", 33: "Yoga", 34: "Immersion", 35: "Stereo", 36: "Cinema",
    ]

    /// `[slot, prompt × 2, editable, configured, ?, name × 32, …]`
    public static func modeSlot(_ payload: Data) -> ModeSlot? {
        let bytes = [UInt8](payload)
        guard bytes.count >= 38 else { return nil }
        let given = String(decoding: bytes[6..<38].prefix { $0 != 0 }, as: UTF8.self)
        let name = given.isEmpty ? promptNames[Int(bytes[2])] ?? "Mode \(bytes[0])" : given
        let isBuiltIn = bytes[3] == 0
        return ModeSlot(mode: NoiseMode(id: bytes[0], name: name), isInUse: isBuiltIn || bytes[4] != 0)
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
