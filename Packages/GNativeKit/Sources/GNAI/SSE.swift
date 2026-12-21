import Foundation

struct SSEEvent: Equatable, Sendable {
    var event: String?
    var data: String
}

/// Incremental Server-Sent Events reader (only the `event` and `data` fields).
struct SSEParser {
    private var line: [UInt8] = []
    private var event: String?
    private var data: [String] = []

    /// Feeds bytes (cut anywhere, even in the middle of a UTF-8 character) and returns the complete events.
    mutating func push(_ bytes: some Sequence<UInt8>) -> [SSEEvent] {
        var out: [SSEEvent] = []
        for byte in bytes {
            if byte == 0x0A {
                if line.last == 0x0D { line.removeLast() }
                handle(line, &out)
                line.removeAll(keepingCapacity: true)
            } else {
                line.append(byte)
            }
        }
        return out
    }

    private static func text(_ bytes: ArraySlice<UInt8>) -> String {
        String(bytes: bytes, encoding: .utf8) ?? String(bytes.map { Character(UnicodeScalar($0)) })
    }

    private mutating func handle(_ line: [UInt8], _ out: inout [SSEEvent]) {
        if line.isEmpty {
            if !data.isEmpty || event != nil {
                out.append(SSEEvent(event: event, data: data.joined(separator: "\n")))
                event = nil
                data.removeAll()
            }
            return
        }
        if line[0] == 0x3A { return }
        var field = line[...]
        var value: ArraySlice<UInt8> = []
        if let colon = line.firstIndex(of: 0x3A) {
            field = line[..<colon]
            value = line[(colon + 1)...]
            if value.first == 0x20 { value = value.dropFirst() }
        }
        switch Self.text(field) {
        case "event": event = Self.text(value)
        case "data": data.append(Self.text(value))
        default: break
        }
    }
}

/// Turns each SSE event into zero or more chunks. Stateful parsers (the OpenAI one remembers it already reported the model) are
/// value types used by a single task.
protocol SSEEventParser: Sendable {
    mutating func parse(_ event: SSEEvent) throws(AIError) -> [AIChunk]
}

/// Dictionary navigation for the provider JSON.
typealias JSONObject = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String? { self[key] as? String }
    func object(_ key: String) -> JSONObject? { self[key] as? JSONObject }
    func array(_ key: String) -> [Any]? { self[key] as? [Any] }
    func bool(_ key: String) -> Bool? { self[key] as? Bool }
}

func parseJSONObject(_ text: String) -> JSONObject? {
    (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSONObject
}
