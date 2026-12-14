/// A listening mode offered by the headphones.
public enum NoiseMode: String, Sendable, CaseIterable, Identifiable {
    case quiet
    case aware

    public var id: Self { self }
}

/// Spatial audio setting. Only some models have it.
public enum SpatialAudio: String, Sendable, CaseIterable, Identifiable {
    case off
    case still
    case motion

    public var id: Self { self }
}

/// A source device in the headphones' pairing list.
public struct PairedDevice: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable {
        case mac
        case phone
        case tablet
        case other
    }

    public let id: String
    public let name: String
    public let kind: Kind
    public let isThisMac: Bool
    public var isConnected: Bool

    public init(id: String, name: String, kind: Kind, isThisMac: Bool = false, isConnected: Bool = false) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isThisMac = isThisMac
        self.isConnected = isConnected
    }
}

/// Everything the UI shows. A `nil` or empty capability means the model lacks it.
public struct HeadphoneState: Sendable, Equatable {
    public var name: String
    public var batteryPercent: Int?
    public var noiseModes: [NoiseMode]
    public var noiseMode: NoiseMode?
    public var spatialAudio: SpatialAudio?
    public var volume: Double?
    public var maxConnections: Int
    public var devices: [PairedDevice]
    /// False while a driver has no tested way to do it.
    public var canSelectNoiseMode = true
    public var canManageDevices = true
}
