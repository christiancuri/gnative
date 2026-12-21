import Foundation

public struct GmailDraft: Codable, Sendable, Equatable {
    public var id: String
    public var message: GmailMessage?
}

public struct DraftList: Decodable, Sendable, Equatable {
    public var drafts: [GmailDraft]
    public var nextPageToken: String?

    private enum CodingKeys: String, CodingKey { case drafts, nextPageToken }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        drafts = try container.decodeIfPresent([GmailDraft].self, forKey: .drafts) ?? []
        nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
    }
}

public enum HistoryType: String, Sendable, CaseIterable {
    case messageAdded, messageDeleted, labelAdded, labelRemoved
}

public struct HistoryMessage: Codable, Sendable, Equatable {
    public var message: MessageRef
}

public struct HistoryLabelChange: Codable, Sendable, Equatable {
    public var message: MessageRef
    public var labelIds: [String]?
}

public struct HistoryRecord: Codable, Sendable, Equatable {
    public var id: String
    public var messagesAdded: [HistoryMessage]?
    public var messagesDeleted: [HistoryMessage]?
    public var labelsAdded: [HistoryLabelChange]?
    public var labelsRemoved: [HistoryLabelChange]?
}

public struct HistoryPage: Decodable, Sendable, Equatable {
    public var history: [HistoryRecord]
    public var nextPageToken: String?
    public var historyId: String?

    private enum CodingKeys: String, CodingKey { case history, nextPageToken, historyId }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        history = try container.decodeIfPresent([HistoryRecord].self, forKey: .history) ?? []
        nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
        historyId = try container.decodeIfPresent(String.self, forKey: .historyId)
    }
}

public struct HistoryParams: Sendable, Equatable {
    public var maxResults: Int?
    public var pageToken: String?
    public var labelId: String?
    public var historyTypes: [HistoryType]

    public init(maxResults: Int? = nil, pageToken: String? = nil, labelId: String? = nil, historyTypes: [HistoryType] = []) {
        self.maxResults = maxResults
        self.pageToken = pageToken
        self.labelId = labelId
        self.historyTypes = historyTypes
    }

    /// 500 per page and all four record types, as the incremental sync asks.
    public static let forSync = HistoryParams(maxResults: 500, historyTypes: HistoryType.allCases)
}

public struct LabelColor: Codable, Sendable, Equatable {
    public var textColor: String
    public var backgroundColor: String

    public init(textColor: String, backgroundColor: String) {
        self.textColor = textColor
        self.backgroundColor = backgroundColor
    }
}

public struct GmailLabel: Codable, Sendable, Equatable {
    public var id: String?
    public var name: String
    public var type: String?
    public var messageListVisibility: String?
    public var labelListVisibility: String?
    public var color: LabelColor?
    public var messagesTotal: Int?
    public var messagesUnread: Int?
    public var threadsTotal: Int?
    public var threadsUnread: Int?

    public init(
        id: String? = nil,
        name: String,
        messageListVisibility: String? = nil,
        labelListVisibility: String? = nil,
        color: LabelColor? = nil
    ) {
        self.id = id
        self.name = name
        self.messageListVisibility = messageListVisibility
        self.labelListVisibility = labelListVisibility
        self.color = color
    }
}

struct LabelList: Decodable {
    var labels: [GmailLabel]

    private enum CodingKeys: String, CodingKey { case labels }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        labels = try container.decodeIfPresent([GmailLabel].self, forKey: .labels) ?? []
    }
}

public struct FilterCriteria: Codable, Sendable, Equatable {
    public var from: String?
    public var to: String?
    public var subject: String?
    public var query: String?
    public var negatedQuery: String?
    public var hasAttachment: Bool?
    public var size: Int?
    public var sizeComparison: String?

    public init(from: String? = nil, to: String? = nil, subject: String? = nil, query: String? = nil, negatedQuery: String? = nil) {
        self.from = from
        self.to = to
        self.subject = subject
        self.query = query
        self.negatedQuery = negatedQuery
    }
}

public struct FilterAction: Codable, Sendable, Equatable {
    public var addLabelIds: [String]?
    public var removeLabelIds: [String]?
    public var forward: String?

    public init(addLabelIds: [String]? = nil, removeLabelIds: [String]? = nil, forward: String? = nil) {
        self.addLabelIds = addLabelIds
        self.removeLabelIds = removeLabelIds
        self.forward = forward
    }
}

public struct GmailFilter: Codable, Sendable, Equatable {
    public var id: String?
    public var criteria: FilterCriteria?
    public var action: FilterAction?

    public init(id: String? = nil, criteria: FilterCriteria?, action: FilterAction?) {
        self.id = id
        self.criteria = criteria
        self.action = action
    }
}

struct FilterList: Decodable {
    var filter: [GmailFilter]

    private enum CodingKeys: String, CodingKey { case filter }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        filter = try container.decodeIfPresent([GmailFilter].self, forKey: .filter) ?? []
    }
}

public struct SendAs: Codable, Sendable, Equatable {
    public var sendAsEmail: String
    public var displayName: String?
    public var replyToAddress: String?
    public var signature: String?
    public var isPrimary: Bool?
    public var isDefault: Bool?
    public var verificationStatus: String?
}

struct SendAsList: Decodable {
    var sendAs: [SendAs]

    private enum CodingKeys: String, CodingKey { case sendAs }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sendAs = try container.decodeIfPresent([SendAs].self, forKey: .sendAs) ?? []
    }
}

public struct WatchRequest: Codable, Sendable, Equatable {
    public var topicName: String
    public var labelIds: [String]?
    public var labelFilterAction: String?

    public init(topicName: String, labelIds: [String]? = nil, labelFilterAction: String? = nil) {
        self.topicName = topicName
        self.labelIds = labelIds
        self.labelFilterAction = labelFilterAction
    }
}

public struct WatchResponse: Codable, Sendable, Equatable {
    public var historyId: String
    /// Milliseconds since the epoch, as a string on the wire.
    public var expiration: String?
}

public struct ContactName: Codable, Sendable, Equatable {
    public var displayName: String?
}

public struct ContactEmail: Codable, Sendable, Equatable {
    public var value: String?
}

public struct ContactPhoto: Codable, Sendable, Equatable {
    public var url: String?
}

public struct Contact: Codable, Sendable, Equatable {
    public var resourceName: String
    public var names: [ContactName]?
    public var emailAddresses: [ContactEmail]?
    public var photos: [ContactPhoto]?
}

public struct ContactsPage: Sendable, Equatable {
    public var contacts: [Contact]
    public var nextPageToken: String?
    public var nextSyncToken: String?
}
