import Foundation

public struct MessageHeader: Codable, Sendable, Equatable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct MessagePartBody: Codable, Sendable, Equatable {
    public var attachmentId: String?
    public var size: Int?
    /// base64url, as Google sends it.
    public var data: String?

    public init(attachmentId: String? = nil, size: Int? = nil, data: String? = nil) {
        self.attachmentId = attachmentId
        self.size = size
        self.data = data
    }

    /// The bytes behind `data`.
    public var decodedData: Data? { data.flatMap(Base64URL.decode) }
}

public struct MessagePart: Codable, Sendable, Equatable {
    public var partId: String?
    public var mimeType: String?
    public var filename: String?
    public var headers: [MessageHeader]?
    public var body: MessagePartBody?
    public var parts: [MessagePart]?

    public func header(_ name: String) -> String? {
        headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

public struct GmailMessage: Codable, Sendable, Equatable {
    public var id: String
    public var threadId: String?
    public var labelIds: [String]?
    public var snippet: String?
    public var historyId: String?
    /// Milliseconds since the epoch.
    public var internalDate: Int64?
    public var sizeEstimate: Int?
    public var payload: MessagePart?
    /// base64url RFC 822 source (`format=raw`).
    public var raw: String?

    private enum CodingKeys: String, CodingKey {
        case id, threadId, labelIds, snippet, historyId, internalDate, sizeEstimate, payload, raw
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        threadId = try container.decodeIfPresent(String.self, forKey: .threadId)
        labelIds = try container.decodeIfPresent([String].self, forKey: .labelIds)
        snippet = try container.decodeIfPresent(String.self, forKey: .snippet)
        historyId = try container.decodeIfPresent(String.self, forKey: .historyId)
        if let text = try? container.decodeIfPresent(String.self, forKey: .internalDate) {
            internalDate = Int64(text)
        } else {
            internalDate = try container.decodeIfPresent(Int64.self, forKey: .internalDate)
        }
        sizeEstimate = try container.decodeIfPresent(Int.self, forKey: .sizeEstimate)
        payload = try container.decodeIfPresent(MessagePart.self, forKey: .payload)
        raw = try container.decodeIfPresent(String.self, forKey: .raw)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(threadId, forKey: .threadId)
        try container.encodeIfPresent(labelIds, forKey: .labelIds)
        try container.encodeIfPresent(snippet, forKey: .snippet)
        try container.encodeIfPresent(historyId, forKey: .historyId)
        try container.encodeIfPresent(internalDate.map(String.init), forKey: .internalDate)
        try container.encodeIfPresent(sizeEstimate, forKey: .sizeEstimate)
        try container.encodeIfPresent(payload, forKey: .payload)
        try container.encodeIfPresent(raw, forKey: .raw)
    }

    public var rawData: Data? { raw.flatMap(Base64URL.decode) }
}

public struct MessageRef: Codable, Sendable, Equatable {
    public var id: String
    public var threadId: String?
}

public struct MessageList: Decodable, Sendable, Equatable {
    public var messages: [MessageRef]
    public var nextPageToken: String?
    public var resultSizeEstimate: Int?

    private enum CodingKeys: String, CodingKey { case messages, nextPageToken, resultSizeEstimate }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        messages = try container.decodeIfPresent([MessageRef].self, forKey: .messages) ?? []
        nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
        resultSizeEstimate = try container.decodeIfPresent(Int.self, forKey: .resultSizeEstimate)
    }
}

public struct ThreadSummary: Codable, Sendable, Equatable {
    public var id: String
    public var snippet: String?
    public var historyId: String?
}

public struct ThreadList: Decodable, Sendable, Equatable {
    public var threads: [ThreadSummary]
    public var nextPageToken: String?
    public var resultSizeEstimate: Int?

    private enum CodingKeys: String, CodingKey { case threads, nextPageToken, resultSizeEstimate }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        threads = try container.decodeIfPresent([ThreadSummary].self, forKey: .threads) ?? []
        nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
        resultSizeEstimate = try container.decodeIfPresent(Int.self, forKey: .resultSizeEstimate)
    }
}

public struct GmailThread: Codable, Sendable, Equatable {
    public var id: String
    public var historyId: String?
    public var messages: [GmailMessage]?
}

public struct ModifyLabels: Codable, Sendable, Equatable {
    public var addLabelIds: [String]
    public var removeLabelIds: [String]

    public init(add: [String] = [], remove: [String] = []) {
        addLabelIds = add
        removeLabelIds = remove
    }
}

public struct GmailProfile: Codable, Sendable, Equatable {
    public var emailAddress: String
    public var messagesTotal: Int?
    public var threadsTotal: Int?
    public var historyId: String?
}

public enum MessageFormat: String, Sendable {
    case minimal, full, raw, metadata

    /// `full` and `raw` carry the bodies, and cost three times as much quota.
    var isHeavy: Bool { self == .full || self == .raw }
}

/// Parameters shared by `messages.list` and `threads.list`.
public struct ListParams: Sendable, Equatable {
    public var query: String?
    public var labelIds: [String]
    public var maxResults: Int?
    public var pageToken: String?
    public var includeSpamTrash: Bool

    public init(query: String? = nil, labelIds: [String] = [], maxResults: Int? = nil, pageToken: String? = nil, includeSpamTrash: Bool = false) {
        self.query = query
        self.labelIds = labelIds
        self.maxResults = maxResults
        self.pageToken = pageToken
        self.includeSpamTrash = includeSpamTrash
    }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let query { items.append(URLQueryItem(name: "q", value: query)) }
        items += labelIds.map { URLQueryItem(name: "labelIds", value: $0) }
        if let maxResults { items.append(URLQueryItem(name: "maxResults", value: String(maxResults))) }
        if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        if includeSpamTrash { items.append(URLQueryItem(name: "includeSpamTrash", value: "true")) }
        return items
    }
}
