import CryptoKit
import Foundation

/// A message from the relay (protocol v1, `gnative-server/docs/protocol.md`). Unknown fields are ignored.
public enum PushMessage: Sendable, Equatable {
    case ready(protocolVersion: Int)
    case changed(historyID: String)
    case testOK
    case error(code: String)
    /// A well-formed message of a type this client does not know.
    case unknown
}

public enum PushCodec {
    /// The protocol version this client speaks.
    public static let supportedProtocol = 1
    /// The only frame a client sends.
    public static let testFrame = "{\"type\":\"test\"}"

    private struct Envelope: Decodable {
        var type: String
        var protocolVersion: Int?
        var historyID: String?
        var code: String?

        private enum CodingKeys: String, CodingKey {
            case type, code, historyId, `protocol`
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = try container.decode(String.self, forKey: .type)
            protocolVersion = try container.decodeIfPresent(Int.self, forKey: .protocol)
            code = try container.decodeIfPresent(String.self, forKey: .code)
            // The relay sends the history id as decimal text; a bare number is accepted too.
            if let text = try? container.decodeIfPresent(String.self, forKey: .historyId) {
                historyID = text
            } else if let number = try? container.decodeIfPresent(UInt64.self, forKey: .historyId) {
                historyID = String(number)
            }
        }
    }

    /// `nil` when the frame is not a JSON object with a text `type`.
    public static func decode(_ text: String) -> PushMessage? {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: Data(text.utf8)) else { return nil }
        switch envelope.type {
        case "ready":
            return .ready(protocolVersion: envelope.protocolVersion ?? 0)
        case "gmail.changed":
            guard let id = envelope.historyID, !id.isEmpty else { return .unknown }
            return .changed(historyID: id)
        case "test.ok":
            return .testOK
        case "error":
            return .error(code: envelope.code ?? "")
        default:
            return .unknown
        }
    }
}

public enum PushAccount {
    /// `hex(sha256(utf8(lowercase(email))))`: the relay's account name. 64 lower-case hexadecimal characters.
    public static func hash(email: String) -> String {
        SHA256.hash(data: Data(email.lowercased().utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public struct PushEndpoint: Sendable, Equatable {
    public static let defaultHost = URL(string: "wss://gnative.copera.ai")! // swiftlint:disable:this force_unwrapping

    public var host: URL

    public init(host: URL = PushEndpoint.defaultHost) {
        self.host = host
    }

    /// `<host>/v1/push?account=<hash>&device=<uuid>`.
    public func url(accountHash: String, deviceID: String) -> URL {
        var components = URLComponents(url: host, resolvingAgainstBaseURL: false) ?? URLComponents()
        components.path = "/v1/push"
        components.queryItems = [URLQueryItem(name: "account", value: accountHash), URLQueryItem(name: "device", value: deviceID)]
        return components.url ?? host
    }
}

public enum DeviceIdentity {
    private static let key = "dev.christiancuri.gnative.push.deviceID"

    /// A UUID generated once per installation and reused on every reconnect (the relay keeps one connection per device).
    public static func stableID(defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: key), UUID(uuidString: existing) != nil { return existing }
        let fresh = UUID().uuidString.lowercased()
        defaults.set(fresh, forKey: key)
        return fresh
    }
}
