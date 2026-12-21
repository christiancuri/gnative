/// A mailbox: an address with an optional display name.
public struct EmailAddress: Hashable, Sendable, Codable {
    public var name: String?
    public var email: String

    public init(name: String? = nil, email: String) {
        self.name = name
        self.email = email
    }
}
