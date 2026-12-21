/// Failure while reading or building a message.
public enum MimeError: Error, Equatable, Sendable {
    /// The bytes are not an RFC 5322 message (no recognizable headers).
    case notAMessage
    /// The `raw` field or a part's `data` is not valid base64url.
    case invalidBase64
    /// The Gmail `payload` JSON does not have the expected shape.
    case invalidPayload(String)
    /// No part with this id (or the part is a container).
    case partNotFound(String)
    /// An e-mail address that cannot go in a header safely.
    case invalidAddress(String)
    /// The message to build lacks something essential.
    case incomplete(String)
}
