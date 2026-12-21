import Foundation

/// JSON that survives change: missing fields take the default, a field with an unknown or wrong value takes the default, and
/// corrupted data gives the default as a whole.
public enum TolerantCoding {
    public static func decode<T: Codable>(_ type: T.Type = T.self, default fallback: T, from data: Data?) -> T {
        guard let data, let stored = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let base = object(of: fallback) else { return fallback }
        let merged = deepMerge(base, stored)
        if let value = decoded(T.self, merged) { return value }
        // Some field is wrong: keep the fields that decode, one by one, over the defaults.
        var current = base
        for (key, value) in stored {
            var trial = current
            trial[key] = value
            if decoded(T.self, trial) != nil { current = trial }
        }
        return decoded(T.self, current) ?? fallback
    }

    public static func encode(_ value: some Encodable) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(value)
    }

    private static func object(of value: some Encodable) -> [String: Any]? {
        encode(value).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }

    private static func decoded<T: Decodable>(_ type: T.Type, _ object: [String: Any]) -> T? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func deepMerge(_ base: [String: Any], _ over: [String: Any]) -> [String: Any] {
        var result = base
        for (key, value) in over {
            if let inner = value as? [String: Any], let current = result[key] as? [String: Any] {
                result[key] = deepMerge(current, inner)
            } else {
                result[key] = value
            }
        }
        return result
    }
}
