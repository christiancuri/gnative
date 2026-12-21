import Foundation
@testable import GNMime
import Testing

enum Fixtures {
    static func data(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.resourceURL).appendingPathComponent("Fixtures").appendingPathComponent(name)
        return [UInt8](try Data(contentsOf: url))
    }

    static func text(_ name: String) throws -> String {
        try #require(String(bytes: data(name), encoding: .utf8))
    }

    static func parse(_ name: String) throws -> MessageContent {
        try MessageReader.parseRaw(data(name))
    }

    static let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
}

extension [UInt8] {
    func starts(with text: String) -> Bool { starts(with: Array(text.utf8)) }
}

func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }
