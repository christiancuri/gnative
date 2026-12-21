public struct Label: Hashable, Sendable, Codable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        case system
        case user
    }

    public enum ListVisibility: String, Sendable, Codable {
        case show
        case showIfUnread = "show_if_unread"
        case hide
    }

    public enum MessageListVisibility: String, Sendable, Codable {
        case show
        case hide
    }

    public var id: String
    public var accountID: AccountID
    public var name: String
    public var kind: Kind
    public var colorBackground: String?
    public var colorText: String?
    public var listVisibility: ListVisibility
    public var messageListVisibility: MessageListVisibility

    public init(
        id: String,
        accountID: AccountID,
        name: String,
        kind: Kind = .user,
        colorBackground: String? = nil,
        colorText: String? = nil,
        listVisibility: ListVisibility = .show,
        messageListVisibility: MessageListVisibility = .show
    ) {
        self.id = id
        self.accountID = accountID
        self.name = name
        self.kind = kind
        self.colorBackground = colorBackground
        self.colorText = colorText
        self.listVisibility = listVisibility
        self.messageListVisibility = messageListVisibility
    }
}
