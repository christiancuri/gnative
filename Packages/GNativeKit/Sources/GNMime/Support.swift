import Foundation

/// UTF-8 bytes to text, replacing invalid sequences with U+FFFD. Hostile or truncated input is the normal case in a mail reader,
/// so a lossy conversion is the intended behavior and a failable one would only push the same fallback to every caller.
func lossyUTF8(_ bytes: some Collection<UInt8>) -> String {
    // swiftlint:disable:next optional_data_string_conversion
    String(decoding: bytes, as: UTF8.self)
}
