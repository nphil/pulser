import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// The sealed fields of a push as the phone receives them (`docs/GATEWAY-API.md` section 4).
public struct PushEnvelope: Sendable, Equatable {
    public var v: Int
    public var s: Int
    public var k: String
    public var n: String
    public var c: String

    public init(v: Int = 1, s: Int, k: String, n: String, c: String) {
        self.v = v; self.s = s; self.k = k; self.n = n; self.c = c
    }

    /// Reads `v`, `s`, `k`, `n`, `c` from a notification's `userInfo`; nil when one is missing.
    public init?(userInfo: [AnyHashable: Any]) {
        guard let v = userInfo["v"] as? Int, let s = userInfo["s"] as? Int,
              let k = userInfo["k"] as? String, let n = userInfo["n"] as? String, let c = userInfo["c"] as? String
        else { return nil }
        self.init(v: v, s: s, k: k, n: n, c: c)
    }
}

/// The decrypted content of a push (the plaintext table in section 4). Unknown keys are ignored.
public struct SealedEvent: Codable, Sendable, Equatable {
    public var e: String
    public var t: String
    public var l: String
    public var ts: Int
    public var ti: String?
    public var m: String?
    public var p: Int
    public var tg: [String]?
    public var cl: String?
    public var ic: String?
    public var ct: String?
    public var ac: [NtfyAction]?
    public var at: NtfyAttachment?
    public var x: Int?
    public var lv: AlertLevel
    public var la: Bool?
    public var tr: Bool?
    public var ev: String?

    public init(
        e: String, t: String, l: String, ts: Int, ti: String? = nil, m: String? = nil, p: Int = 3, tg: [String]? = nil,
        cl: String? = nil, ic: String? = nil, ct: String? = nil, ac: [NtfyAction]? = nil, at: NtfyAttachment? = nil,
        x: Int? = nil, lv: AlertLevel = .passive, la: Bool? = nil, tr: Bool? = nil, ev: String? = nil
    ) {
        self.e = e; self.t = t; self.l = l; self.ts = ts; self.ti = ti; self.m = m; self.p = p; self.tg = tg
        self.cl = cl; self.ic = ic; self.ct = ct; self.ac = ac; self.at = at; self.x = x; self.lv = lv
        self.la = la; self.tr = tr; self.ev = ev
    }

    private enum CodingKeys: String, CodingKey { case e, t, l, ts, ti, m, p, tg, cl, ic, ct, ac, at, x, lv, la, tr, ev }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        e = try c.decode(String.self, forKey: .e)
        t = try c.decode(String.self, forKey: .t)
        l = c.lenient(String.self, .l) ?? e
        ts = c.lenientInt(.ts) ?? 0
        ti = c.lenient(String.self, .ti)
        m = c.lenient(String.self, .m)
        p = RuleTable.normalisedPriority(c.lenientInt(.p))
        tg = c.lenient([String].self, .tg)
        cl = c.lenient(String.self, .cl)
        ic = c.lenient(String.self, .ic)
        ct = c.lenient(String.self, .ct)
        ac = c.lenient([NtfyAction].self, .ac)
        at = c.lenient(NtfyAttachment.self, .at)
        x = c.lenientInt(.x)
        lv = c.lenient(AlertLevel.self, .lv) ?? .passive
        la = c.lenient(Bool.self, .la)
        tr = c.lenient(Bool.self, .tr)
        ev = c.lenient(String.self, .ev)
    }

    /// Builds the plaintext of a message the way the relay does, before the size loop.
    public init(event: NtfyEvent, level: AlertLevel, late: Bool, expires: Int?, truncated: Bool = false) {
        let kind: String? = switch event.kind {
        case .delete: "delete"
        case .clear: "clear"
        default: nil
        }
        self.init(
            e: event.id, t: event.topic, l: event.logicalId, ts: event.time,
            ti: event.title.flatMap { $0.isEmpty ? nil : $0 }, m: event.message.flatMap { $0.isEmpty ? nil : $0 },
            p: event.priority ?? 3, tg: event.tags.flatMap { $0.isEmpty ? nil : $0 },
            cl: event.click.flatMap { $0.isEmpty ? nil : $0 }, ic: event.icon.flatMap { $0.isEmpty ? nil : $0 },
            ct: event.contentType.flatMap { $0.isEmpty ? nil : $0 }, ac: event.actions.flatMap { $0.isEmpty ? nil : $0 },
            at: event.attachment, x: expires, lv: level, la: late ? true : nil, tr: truncated ? true : nil, ev: kind)
    }

    /// Compact JSON in the contract's key order (used by tests and by anything that must match the relay byte for byte).
    public func plaintextJSON() -> String {
        var pairs: [(String, String)] = [
            ("e", JSONWriter.string(e)), ("t", JSONWriter.string(t)), ("l", JSONWriter.string(l)), ("ts", String(ts)),
        ]
        if let ti, !ti.isEmpty { pairs.append(("ti", JSONWriter.string(ti))) }
        if let m, !m.isEmpty { pairs.append(("m", JSONWriter.string(m))) }
        pairs.append(("p", String(p)))
        if let tg, !tg.isEmpty { pairs.append(("tg", JSONWriter.array(tg.map(JSONWriter.string)))) }
        if let cl, !cl.isEmpty { pairs.append(("cl", JSONWriter.string(cl))) }
        if let ic, !ic.isEmpty { pairs.append(("ic", JSONWriter.string(ic))) }
        if let ct, !ct.isEmpty { pairs.append(("ct", JSONWriter.string(ct))) }
        if let ac, !ac.isEmpty { pairs.append(("ac", JSONWriter.array(ac.map(Self.actionJSON)))) }
        if let at { pairs.append(("at", Self.attachmentJSON(at))) }
        if let x { pairs.append(("x", String(x))) }
        pairs.append(("lv", JSONWriter.string(lv.rawValue)))
        if la == true { pairs.append(("la", "true")) }
        if tr == true { pairs.append(("tr", "true")) }
        if let ev { pairs.append(("ev", JSONWriter.string(ev))) }
        return JSONWriter.object(pairs)
    }

    private static func actionJSON(_ a: NtfyAction) -> String {
        var pairs: [(String, String)] = []
        if let id = a.id { pairs.append(("id", JSONWriter.string(id))) }
        pairs.append(("action", JSONWriter.string(a.action)))
        pairs.append(("label", JSONWriter.string(a.label)))
        if let url = a.url { pairs.append(("url", JSONWriter.string(url))) }
        if let method = a.method { pairs.append(("method", JSONWriter.string(method))) }
        if let headers = a.headers {
            pairs.append(("headers", JSONWriter.object(headers.sorted { $0.key < $1.key }.map { ($0.key, JSONWriter.string($0.value)) })))
        }
        if let body = a.body { pairs.append(("body", JSONWriter.string(body))) }
        if let clear = a.clear { pairs.append(("clear", clear ? "true" : "false")) }
        if let intent = a.intent { pairs.append(("intent", JSONWriter.string(intent))) }
        if let extras = a.extras {
            pairs.append(("extras", JSONWriter.object(extras.sorted { $0.key < $1.key }.map { ($0.key, JSONWriter.string($0.value)) })))
        }
        return JSONWriter.object(pairs)
    }

    private static func attachmentJSON(_ a: NtfyAttachment) -> String {
        var pairs: [(String, String)] = []
        if let name = a.name { pairs.append(("name", JSONWriter.string(name))) }
        if let type = a.type { pairs.append(("type", JSONWriter.string(type))) }
        if let size = a.size { pairs.append(("size", String(size))) }
        if let expires = a.expires { pairs.append(("expires", String(expires))) }
        if let url = a.url { pairs.append(("url", JSONWriter.string(url))) }
        return JSONWriter.object(pairs)
    }
}

/// Sealed push version 1: AES-256-GCM, 12-byte nonce, 16-byte tag appended, authenticated data `1|<device>|<seq>|<key id>`.
public enum SealedPush {
    public enum SealError: Error, Equatable {
        case unsupportedVersion, badEncoding, badKey, authenticationFailed, badPlaintext
    }

    public static func aad(deviceId: String, seq: Int, keyId: String) -> String { "1|\(deviceId)|\(seq)|\(keyId)" }

    /// Decrypts to the raw plaintext bytes. `key` is the 32 raw bytes.
    public static func openPlaintext(_ envelope: PushEnvelope, key: Data, deviceId: String) throws -> Data {
        try openPlaintext(v: envelope.v, s: envelope.s, k: envelope.k, n: envelope.n, c: envelope.c, key: key, deviceId: deviceId)
    }

    public static func openPlaintext(v: Int, s: Int, k: String, n: String, c: String, key: Data, deviceId: String) throws -> Data {
        guard v == 1 else { throw SealError.unsupportedVersion }
        guard key.count == 32 else { throw SealError.badKey }
        guard let nonceBytes = Base64URL.decode(n), nonceBytes.count == 12, let sealed = Base64URL.decode(c), sealed.count >= 16
        else { throw SealError.badEncoding }
        do {
            let box = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: nonceBytes), ciphertext: sealed.dropLast(16), tag: sealed.suffix(16))
            return try AES.GCM.open(
                box, using: SymmetricKey(data: key), authenticating: Data(aad(deviceId: deviceId, seq: s, keyId: k).utf8))
        } catch {
            throw SealError.authenticationFailed
        }
    }

    public static func open(_ envelope: PushEnvelope, key: Data, deviceId: String) throws -> SealedEvent {
        let plaintext = try openPlaintext(envelope, key: key, deviceId: deviceId)
        guard let event = try? JSONDecoder().decode(SealedEvent.self, from: plaintext) else { throw SealError.badPlaintext }
        return event
    }

    /// For tests and the app's own self-checks; the relay does the real sealing.
    public static func seal(plaintext: Data, key: Data, nonce: Data, deviceId: String, seq: Int, keyId: String) throws
        -> (n: String, c: String)
    {
        guard key.count == 32 else { throw SealError.badKey }
        let box = try AES.GCM.seal(
            plaintext, using: SymmetricKey(data: key), nonce: AES.GCM.Nonce(data: nonce),
            authenticating: Data(aad(deviceId: deviceId, seq: seq, keyId: keyId).utf8))
        return (Base64URL.encode(nonce), Base64URL.encode(box.ciphertext + box.tag))
    }

    /// The `aps` dictionary of the contract, serialised in its fixed order.
    public static func apsJSON(kind: String, level: AlertLevel, sound: String?, thread: String) -> String {
        guard kind == "message" else { return "{\"content-available\":1}" }
        let interruption: String
        let relevance: String
        switch level {
        case .passive: (interruption, relevance) = ("passive", "0")
        case .active: (interruption, relevance) = ("active", "0.5")
        case .timeSensitive: (interruption, relevance) = ("time-sensitive", "1")
        case .critical: (interruption, relevance) = ("critical", "1")
        }
        var pairs: [(String, String)] = [
            ("alert", "{\"body\":\"New notification\"}"), ("mutable-content", "1"),
            ("interruption-level", JSONWriter.string(interruption)), ("relevance-score", relevance),
            ("thread-id", JSONWriter.string(thread)),
        ]
        if let sound {
            pairs.append(("sound", level == .critical
                ? "{\"critical\":1,\"name\":\(JSONWriter.string(sound)),\"volume\":1}" : JSONWriter.string(sound)))
        }
        return JSONWriter.object(pairs)
    }

    /// The HTTP/2 body sent to Apple.
    public static func pushBody(aps: String, seq: Int, keyId: String, n: String, c: String) -> String {
        "{\"aps\":\(aps),\"v\":1,\"s\":\(seq),\"k\":\(JSONWriter.string(keyId)),\"n\":\"\(n)\",\"c\":\"\(c)\"}"
    }
}
