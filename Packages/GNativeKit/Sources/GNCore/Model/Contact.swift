import Foundation

public enum ContactSource: String, Sendable, Codable {
    case contacts
    case otherContacts = "other_contacts"
    case directory
    /// Only in suggestions: someone the user already wrote to.
    case sent
}

/// A People API contact.
public struct Contact: Hashable, Sendable, Codable {
    public var resourceName: String
    public var source: ContactSource
    public var displayName: String?
    public var givenName: String?
    public var familyName: String?
    public var photoURL: String?
    public var emails: [String]

    public init(
        resourceName: String,
        source: ContactSource = .contacts,
        displayName: String? = nil,
        givenName: String? = nil,
        familyName: String? = nil,
        photoURL: String? = nil,
        emails: [String] = []
    ) {
        self.resourceName = resourceName
        self.source = source
        self.displayName = displayName
        self.givenName = givenName
        self.familyName = familyName
        self.photoURL = photoURL
        self.emails = emails
    }
}

/// An autocomplete candidate; higher `score` is better.
public struct ContactSuggestion: Hashable, Sendable {
    public var name: String?
    public var email: String
    public var source: ContactSource
    public var score: Int64

    public init(name: String?, email: String, source: ContactSource, score: Int64) {
        self.name = name
        self.email = email
        self.source = source
        self.score = score
    }
}
