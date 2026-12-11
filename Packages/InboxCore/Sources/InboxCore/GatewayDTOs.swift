import Foundation

/// Request and reply bodies of the relay (`docs/GATEWAY-API.md` section 2).

public struct PairRequest: Codable, Sendable, Equatable {
    public var code: String
    public var deviceId: String
    public var deviceName: String

    public init(code: String, deviceId: String, deviceName: String) {
        self.code = code; self.deviceId = deviceId; self.deviceName = deviceName
    }
}

public struct PairReply: Codable, Sendable, Equatable {
    public var deviceId: String
    public var token: String
    public var allowedTopics: [String]?
}

public struct AppleRegistration: Codable, Sendable, Equatable {
    public var token: String
    public var environment: String

    public init(token: String, environment: String) {
        self.token = token; self.environment = environment
    }
}

public struct SealingRegistration: Codable, Sendable, Equatable {
    public var key: String
    public var keyId: String

    public init(key: String, keyId: String) {
        self.key = key; self.keyId = keyId
    }
}

/// `PUT /devices/{id}`: the whole registration.
public struct DeviceRegistration: Codable, Sendable, Equatable {
    public var revision: Int
    public var appVersion: String
    public var bundleId: String
    public var name: String?
    public var apple: AppleRegistration?
    public var permissions: Permissions
    public var sealing: SealingRegistration
    public var ntfyOrigin: String
    public var topics: [String]
    public var rules: RuleTable

    public init(
        revision: Int, appVersion: String, bundleId: String, name: String?, apple: AppleRegistration?,
        permissions: Permissions, sealing: SealingRegistration, ntfyOrigin: String, topics: [String], rules: RuleTable
    ) {
        self.revision = revision; self.appVersion = appVersion; self.bundleId = bundleId; self.name = name
        self.apple = apple; self.permissions = permissions; self.sealing = sealing; self.ntfyOrigin = ntfyOrigin
        self.topics = topics; self.rules = rules
    }

    private enum CodingKeys: String, CodingKey {
        case revision, appVersion, bundleId, name, apple, permissions, sealing, ntfyOrigin, topics, rules
    }

    /// `apple` is written as null when there is no token: the contract says so.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(revision, forKey: .revision)
        try c.encode(appVersion, forKey: .appVersion)
        try c.encode(bundleId, forKey: .bundleId)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encode(apple, forKey: .apple)
        try c.encode(permissions, forKey: .permissions)
        try c.encode(sealing, forKey: .sealing)
        try c.encode(ntfyOrigin, forKey: .ntfyOrigin)
        try c.encode(topics, forKey: .topics)
        try c.encode(rules, forKey: .rules)
    }
}

public struct RejectedTopic: Codable, Sendable, Equatable {
    public var topic: String
    public var reason: String
}

public struct RegistrationReply: Codable, Sendable, Equatable {
    public var applied: Bool
    public var revision: Int
    public var accepted: [String]
    public var rejected: [RejectedTopic]
    public var highSeq: Int?
    public var serverTime: Int?
}

public struct JournalEntry: Codable, Sendable, Equatable {
    public var s: Int
    public var e: String
    public var d: String
    public var st: String
    public var k: String
    public var v: Int
    public var n: String
    public var c: String

    public var envelope: PushEnvelope { PushEnvelope(v: v, s: s, k: k, n: n, c: c) }
}

public struct JournalReply: Codable, Sendable, Equatable {
    public var entries: [JournalEntry]
    public var highSeq: Int
    public var oldestSeq: Int?
    public var more: Bool
    public var serverTime: Int?
}

public struct ReceiptsRequest: Codable, Sendable, Equatable {
    public var contiguous: Int
    public var items: [ReceiptFile]

    public init(contiguous: Int, items: [ReceiptFile]) {
        self.contiguous = contiguous; self.items = items
    }
}

public struct TestRequest: Codable, Sendable, Equatable {
    public var level: String?
    public var title: String?
    public var message: String?

    public init(level: String? = nil, title: String? = nil, message: String? = nil) {
        self.level = level; self.title = title; self.message = message
    }
}

public struct TestReply: Codable, Sendable, Equatable {
    public var queued: Bool
    public var seq: Int?
}

public struct DeviceStatusReply: Codable, Sendable, Equatable {
    public struct Device: Codable, Sendable, Equatable {
        public var id: String
        public var name: String?
        public var state: String
        public var topics: Int?
        public var highSeq: Int?
        public var ackedSeq: Int?
        public var queued: Int?
        public var lastError: String?
    }

    public var enabled: Bool
    public var serverTime: Int?
    public var ntfyConnected: Bool?
    public var device: Device?
}

public struct RelayErrorBody: Codable, Sendable, Equatable {
    public struct Detail: Codable, Sendable, Equatable {
        public var code: String
        public var message: String?
        public var reason: String?
    }

    public var error: Detail
}
