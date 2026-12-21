import Foundation

private struct RawMessageBody: Encodable {
    var raw: String
    var threadId: String?
    var labelIds: [String]?
}

private struct DraftBody: Encodable {
    var message: RawMessageBody
}

private struct DraftSendBody: Encodable {
    var id: String
}

private struct BatchModifyBody: Encodable {
    var ids: [String]
    var addLabelIds: [String]
    var removeLabelIds: [String]
}

extension GmailClient {
    // MARK: - Profile

    public func getProfile() async throws -> GmailProfile {
        try await fetch(GmailProfile.self, .gmail("users.getProfile", "GET", "/profile", cost: GmailCost.getProfile))
    }

    // MARK: - Threads

    public func listThreads(_ params: ListParams = ListParams()) async throws -> ThreadList {
        try await fetch(ThreadList.self, .gmail("users.threads.list", "GET", "/threads", cost: GmailCost.threadsList, query: params.queryItems))
    }

    /// `headers`: with `.metadata`, only these headers come back (all of them when empty).
    public func getThread(id: String, format: MessageFormat = .full, headers: [String] = []) async throws -> GmailThread {
        try await fetch(GmailThread.self, Self.getThreadCall(id: id, format: format, headers: headers))
    }

    public func modifyThread(id: String, _ change: ModifyLabels) async throws -> GmailThread {
        let call = Call.gmail(
            "users.threads.modify", "POST", "/threads/\(Self.segment(id))/modify",
            cost: GmailCost.threadsModify, body: try encode(change)
        )
        return try await fetch(GmailThread.self, call)
    }

    // MARK: - Messages

    public func listMessages(_ params: ListParams = ListParams()) async throws -> MessageList {
        try await fetch(
            MessageList.self,
            .gmail("users.messages.list", "GET", "/messages", cost: GmailCost.messagesList, query: params.queryItems)
        )
    }

    public func getMessage(id: String, format: MessageFormat = .full) async throws -> GmailMessage {
        try await fetch(GmailMessage.self, Self.getMessageCall(id: id, format: format))
    }

    public func modifyMessage(id: String, _ change: ModifyLabels) async throws -> GmailMessage {
        try await fetch(GmailMessage.self, Self.modifyMessageCall(id: id, change: change))
    }

    /// Up to 1,000 ids per call.
    public func batchModifyMessages(ids: [String], _ change: ModifyLabels) async throws {
        guard !ids.isEmpty, ids.count <= 1_000 else {
            throw GmailError.invalidArgument("batchModify takes 1 to 1000 ids")
        }
        let body = BatchModifyBody(ids: ids, addLabelIds: change.addLabelIds, removeLabelIds: change.removeLabelIds)
        _ = try await perform(.gmail(
            "users.messages.batchModify", "POST", "/messages/batchModify",
            cost: GmailCost.messagesBatchModify, body: try encode(body)
        ))
    }

    /// Sends an RFC 822 message. Never retried on an API answer: the sync decides after looking for `rfc822msgid:`.
    public func sendMessage(rfc822 data: Data, threadId: String? = nil) async throws -> GmailMessage {
        let body = RawMessageBody(raw: Base64URL.encode(data), threadId: threadId)
        let call = Call.gmail(
            "users.messages.send", "POST", "/messages/send",
            cost: GmailCost.messagesSend, retry: .send, body: try encode(body)
        )
        return try await fetch(GmailMessage.self, call)
    }

    public func insertMessage(rfc822 data: Data, labelIds: [String] = [], internalDateSource: String? = nil) async throws -> GmailMessage {
        let body = RawMessageBody(raw: Base64URL.encode(data), threadId: nil, labelIds: labelIds.isEmpty ? nil : labelIds)
        var query: [URLQueryItem] = []
        if let internalDateSource { query.append(URLQueryItem(name: "internalDateSource", value: internalDateSource)) }
        let call = Call.gmail(
            "users.messages.insert", "POST", "/messages/insert",
            cost: GmailCost.messagesInsert, retry: .create, query: query, body: try encode(body)
        )
        return try await fetch(GmailMessage.self, call)
    }

    public func trashMessage(id: String) async throws -> GmailMessage {
        try await fetch(GmailMessage.self, Self.trashMessageCall(id: id))
    }

    public func untrashMessage(id: String) async throws -> GmailMessage {
        try await fetch(GmailMessage.self, Self.untrashMessageCall(id: id))
    }

    public func getAttachment(messageId: String, attachmentId: String) async throws -> MessagePartBody {
        try await fetch(MessagePartBody.self, Self.attachmentCall(messageId: messageId, attachmentId: attachmentId))
    }

    // MARK: - Drafts

    public func listDrafts(maxResults: Int? = nil, pageToken: String? = nil) async throws -> DraftList {
        var query: [URLQueryItem] = []
        if let maxResults { query.append(URLQueryItem(name: "maxResults", value: String(maxResults))) }
        if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        return try await fetch(DraftList.self, .gmail("users.drafts.list", "GET", "/drafts", cost: GmailCost.draftsList, query: query))
    }

    public func getDraft(id: String, format: MessageFormat = .full) async throws -> GmailDraft {
        let call = Call.gmail(
            "users.drafts.get", "GET", "/drafts/\(Self.segment(id))",
            cost: GmailCost.draftsGet(format: format), query: [URLQueryItem(name: "format", value: format.rawValue)]
        )
        return try await fetch(GmailDraft.self, call)
    }

    public func createDraft(rfc822 data: Data, threadId: String? = nil) async throws -> GmailDraft {
        let body = DraftBody(message: RawMessageBody(raw: Base64URL.encode(data), threadId: threadId))
        let call = Call.gmail("users.drafts.create", "POST", "/drafts", cost: GmailCost.draftsCreate, retry: .create, body: try encode(body))
        return try await fetch(GmailDraft.self, call)
    }

    public func updateDraft(id: String, rfc822 data: Data, threadId: String? = nil) async throws -> GmailDraft {
        let body = DraftBody(message: RawMessageBody(raw: Base64URL.encode(data), threadId: threadId))
        let call = Call.gmail(
            "users.drafts.update", "PUT", "/drafts/\(Self.segment(id))",
            cost: GmailCost.draftsUpdate, body: try encode(body)
        )
        return try await fetch(GmailDraft.self, call)
    }

    public func sendDraft(id: String) async throws -> GmailMessage {
        let call = Call.gmail(
            "users.drafts.send", "POST", "/drafts/send",
            cost: GmailCost.draftsSend, retry: .send, body: try encode(DraftSendBody(id: id))
        )
        return try await fetch(GmailMessage.self, call)
    }

    public func deleteDraft(id: String) async throws {
        _ = try await perform(.gmail("users.drafts.delete", "DELETE", "/drafts/\(Self.segment(id))", cost: GmailCost.draftsDelete))
    }

    // MARK: - History

    /// Throws `GmailError.historyExpired` on 404: `startHistoryId` is too old and the caller must resync.
    public func listHistory(startHistoryId: String, _ params: HistoryParams = .forSync) async throws -> HistoryPage {
        if let max = params.maxResults, !(1...500).contains(max) {
            throw GmailError.invalidArgument("history maxResults must be 1...500")
        }
        var query = [URLQueryItem(name: "startHistoryId", value: startHistoryId)]
        if let max = params.maxResults { query.append(URLQueryItem(name: "maxResults", value: String(max))) }
        if let token = params.pageToken { query.append(URLQueryItem(name: "pageToken", value: token)) }
        if let label = params.labelId { query.append(URLQueryItem(name: "labelId", value: label)) }
        query += params.historyTypes.map { URLQueryItem(name: "historyTypes", value: $0.rawValue) }
        do {
            return try await fetch(HistoryPage.self, .gmail("users.history.list", "GET", "/history", cost: GmailCost.historyList, query: query))
        } catch GmailError.api(let error) where error.status == 404 {
            throw GmailError.historyExpired
        }
    }

    // MARK: - Labels

    public func listLabels() async throws -> [GmailLabel] {
        try await fetch(LabelList.self, .gmail("users.labels.list", "GET", "/labels", cost: GmailCost.labelsList)).labels
    }

    public func getLabel(id: String) async throws -> GmailLabel {
        try await fetch(GmailLabel.self, .gmail("users.labels.get", "GET", "/labels/\(Self.segment(id))", cost: GmailCost.labelsGet))
    }

    public func createLabel(_ label: GmailLabel) async throws -> GmailLabel {
        let call = Call.gmail("users.labels.create", "POST", "/labels", cost: GmailCost.labelsWrite, retry: .create, body: try encode(label))
        return try await fetch(GmailLabel.self, call)
    }

    public func updateLabel(_ label: GmailLabel) async throws -> GmailLabel {
        guard let id = label.id else { throw GmailError.invalidArgument("updateLabel needs a label id") }
        let call = Call.gmail(
            "users.labels.update", "PUT", "/labels/\(Self.segment(id))",
            cost: GmailCost.labelsWrite, body: try encode(label)
        )
        return try await fetch(GmailLabel.self, call)
    }

    public func deleteLabel(id: String) async throws {
        _ = try await perform(.gmail("users.labels.delete", "DELETE", "/labels/\(Self.segment(id))", cost: GmailCost.labelsWrite))
    }

    // MARK: - Settings

    public func listFilters() async throws -> [GmailFilter] {
        try await fetch(
            FilterList.self,
            .gmail("users.settings.filters.list", "GET", "/settings/filters", cost: GmailCost.filtersList)
        ).filter
    }

    public func createFilter(_ filter: GmailFilter) async throws -> GmailFilter {
        let call = Call.gmail(
            "users.settings.filters.create", "POST", "/settings/filters",
            cost: GmailCost.filtersWrite, retry: .create, body: try encode(filter)
        )
        return try await fetch(GmailFilter.self, call)
    }

    public func deleteFilter(id: String) async throws {
        _ = try await perform(.gmail(
            "users.settings.filters.delete", "DELETE", "/settings/filters/\(Self.segment(id))", cost: GmailCost.filtersWrite
        ))
    }

    public func listSendAs() async throws -> [SendAs] {
        try await fetch(
            SendAsList.self,
            .gmail("users.settings.sendAs.list", "GET", "/settings/sendAs", cost: GmailCost.sendAsList)
        ).sendAs
    }

    // MARK: - Push

    public func watch(_ request: WatchRequest) async throws -> WatchResponse {
        let call = Call.gmail("users.watch", "POST", "/watch", cost: GmailCost.watch, body: try encode(request))
        return try await fetch(WatchResponse.self, call)
    }

    public func stopWatch() async throws {
        _ = try await perform(.gmail("users.stop", "POST", "/stop", cost: GmailCost.stop))
    }

    // MARK: - Call builders (shared with batch)

    static func getMessageCall(id: String, format: MessageFormat) -> Call {
        .gmail(
            "users.messages.get", "GET", "/messages/\(segment(id))",
            cost: GmailCost.messagesGet(format: format), query: [URLQueryItem(name: "format", value: format.rawValue)]
        )
    }

    /// `format`, and for `metadata` the headers wanted (nothing else comes back, so the answers stay small).
    static func formatQuery(_ format: MessageFormat, headers: [String]) -> [URLQueryItem] {
        var query = [URLQueryItem(name: "format", value: format.rawValue)]
        if format == .metadata { query += headers.map { URLQueryItem(name: "metadataHeaders", value: $0) } }
        return query
    }

    static func getThreadCall(id: String, format: MessageFormat, headers: [String] = []) -> Call {
        .gmail(
            "users.threads.get", "GET", "/threads/\(segment(id))",
            cost: GmailCost.threadsGet(format: format), query: Self.formatQuery(format, headers: headers)
        )
    }

    static func modifyMessageCall(id: String, change: ModifyLabels) -> Call {
        .gmail(
            "users.messages.modify", "POST", "/messages/\(segment(id))/modify",
            cost: GmailCost.messagesModify, body: try? JSONEncoder.sorted.encode(change)
        )
    }

    static func trashMessageCall(id: String) -> Call {
        .gmail("users.messages.trash", "POST", "/messages/\(segment(id))/trash", cost: GmailCost.messagesTrash)
    }

    static func untrashMessageCall(id: String) -> Call {
        .gmail("users.messages.untrash", "POST", "/messages/\(segment(id))/untrash", cost: GmailCost.messagesUntrash)
    }

    static func attachmentCall(messageId: String, attachmentId: String) -> Call {
        .gmail(
            "users.messages.attachments.get", "GET", "/messages/\(segment(messageId))/attachments/\(segment(attachmentId))",
            cost: GmailCost.attachmentsGet
        )
    }
}

extension JSONEncoder {
    static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
