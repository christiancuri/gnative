import Foundation
@testable import GNGmail
import Testing

@Suite("Gmail endpoints")
struct EndpointTests {
    @Test func profileParsesAndSendsBearer() async throws {
        let test = makeClient { _ in
            StubResponse(json: "{\"emailAddress\":\"a@example.test\",\"messagesTotal\":10,\"threadsTotal\":4,\"historyId\":\"123\"}")
        }
        let profile = try await test.client.getProfile()
        #expect(profile.emailAddress == "a@example.test")
        #expect(profile.historyId == "123")
        let request = try #require(test.server.requests.first)
        #expect(request.path == "/gmail/v1/users/me/profile")
        #expect(request.headers["Authorization"] == "Bearer token-1")
        #expect(await test.client.unitsCharged == GmailCost.getProfile)
    }

    @Test func listThreadsEncodesQueryStrictly() async throws {
        let test = makeClient { _ in StubResponse(json: "{\"threads\":[{\"id\":\"t1\",\"snippet\":\"hi\",\"historyId\":\"9\"}],\"nextPageToken\":\"n\"}") }
        let list = try await test.client.listThreads(ListParams(query: "from:a+b@x.test label:\"my label\"", labelIds: ["INBOX", "UNREAD"], maxResults: 50))
        #expect(list.threads.map(\.id) == ["t1"])
        #expect(list.nextPageToken == "n")
        let query = try #require(test.server.requests.first).query
        #expect(query.contains("q=from%3Aa%2Bb%40x.test%20label%3A%22my%20label%22"))
        #expect(query.contains("labelIds=INBOX&labelIds=UNREAD"))
        #expect(query.contains("maxResults=50"))
    }

    @Test func emptyListsDecodeAsEmpty() async throws {
        let test = makeClient { _ in StubResponse(json: "{\"resultSizeEstimate\":0}") }
        #expect(try await test.client.listMessages().messages.isEmpty)
        #expect(try await test.client.listThreads().threads.isEmpty)
    }

    @Test func getMessageParsesPayloadAndInternalDate() async throws {
        let json = """
        {"id":"m1","threadId":"t1","labelIds":["INBOX"],"snippet":"s","historyId":"77","internalDate":"1700000000000",
         "sizeEstimate":321,"payload":{"mimeType":"multipart/alternative","headers":[{"name":"Subject","value":"Hello"}],
         "parts":[{"partId":"0","mimeType":"text/plain","body":{"size":2,"data":"aGk"}},
                  {"partId":"1","mimeType":"application/pdf","filename":"a.pdf","body":{"attachmentId":"att1","size":10}}]}}
        """
        let test = makeClient { _ in StubResponse(json: json) }
        let message = try await test.client.getMessage(id: "m1")
        #expect(message.internalDate == 1_700_000_000_000)
        #expect(message.payload?.header("subject") == "Hello")
        #expect(message.payload?.parts?[0].body?.decodedData == Data("hi".utf8))
        #expect(message.payload?.parts?[1].body?.attachmentId == "att1")
        #expect(try #require(test.server.requests.first).query == "format=full")
    }

    @Test func modifyAndBatchModifySendBodies() async throws {
        let test = makeClient { request in
            request.path.hasSuffix("batchModify") ? StubResponse(status: 204) : StubResponse(json: "{\"id\":\"m1\"}")
        }
        _ = try await test.client.modifyMessage(id: "m1", ModifyLabels(add: ["STARRED"], remove: ["UNREAD"]))
        try await test.client.batchModifyMessages(ids: ["a", "b"], ModifyLabels(remove: ["INBOX"]))
        let requests = test.server.requests
        #expect(requests[0].method == "POST")
        #expect(requests[0].path == "/gmail/v1/users/me/messages/m1/modify")
        #expect(requests[0].bodyText == "{\"addLabelIds\":[\"STARRED\"],\"removeLabelIds\":[\"UNREAD\"]}")
        #expect(requests[1].bodyText == "{\"addLabelIds\":[],\"ids\":[\"a\",\"b\"],\"removeLabelIds\":[\"INBOX\"]}")
        await #expect(throws: GmailError.self) { try await test.client.batchModifyMessages(ids: [], ModifyLabels()) }
    }

    @Test func sendUsesBase64URLRawAndThread() async throws {
        let test = makeClient { _ in StubResponse(json: "{\"id\":\"sent1\",\"threadId\":\"t1\"}") }
        let message = try await test.client.sendMessage(rfc822: Data([0xFB, 0xFF, 0xFE]), threadId: "t1")
        #expect(message.id == "sent1")
        let request = try #require(test.server.requests.first)
        #expect(request.path == "/gmail/v1/users/me/messages/send")
        #expect(request.bodyText == "{\"raw\":\"-__-\",\"threadId\":\"t1\"}")
        #expect(await test.client.unitsCharged == GmailCost.messagesSend)
    }

    @Test func insertTrashUntrashAttachment() async throws {
        let test = makeClient { request in
            request.path.hasSuffix("attachments/att1")
                ? StubResponse(json: "{\"size\":3,\"data\":\"YWJj\"}")
                : StubResponse(json: "{\"id\":\"m1\"}")
        }
        _ = try await test.client.insertMessage(rfc822: Data("x".utf8), labelIds: ["INBOX"], internalDateSource: "dateHeader")
        _ = try await test.client.trashMessage(id: "m1")
        _ = try await test.client.untrashMessage(id: "m1")
        let attachment = try await test.client.getAttachment(messageId: "m1", attachmentId: "att1")
        #expect(attachment.decodedData == Data("abc".utf8))
        let paths = test.server.requests.map(\.path)
        #expect(paths == [
            "/gmail/v1/users/me/messages/insert", "/gmail/v1/users/me/messages/m1/trash",
            "/gmail/v1/users/me/messages/m1/untrash", "/gmail/v1/users/me/messages/m1/attachments/att1",
        ])
        #expect(test.server.requests[0].query == "internalDateSource=dateHeader")
    }

    @Test func draftsLifecycle() async throws {
        let test = makeClient { request in
            switch (request.method, request.path) {
            case ("GET", "/gmail/v1/users/me/drafts"): StubResponse(json: "{\"drafts\":[{\"id\":\"d1\",\"message\":{\"id\":\"m1\"}}]}")
            case ("DELETE", _): StubResponse(status: 204)
            default: StubResponse(json: "{\"id\":\"d1\",\"message\":{\"id\":\"m1\"}}")
            }
        }
        #expect(try await test.client.listDrafts().drafts.map(\.id) == ["d1"])
        #expect(try await test.client.getDraft(id: "d1").message?.id == "m1")
        #expect(try await test.client.createDraft(rfc822: Data("a".utf8)).id == "d1")
        #expect(try await test.client.updateDraft(id: "d1", rfc822: Data("a".utf8)).id == "d1")
        _ = try await test.client.sendDraft(id: "d1")
        try await test.client.deleteDraft(id: "d1")
        let calls = test.server.requests.map { "\($0.method) \($0.path)" }
        #expect(calls.contains("PUT /gmail/v1/users/me/drafts/d1"))
        #expect(calls.contains("POST /gmail/v1/users/me/drafts/send"))
        #expect(test.server.requests[4].bodyText == "{\"id\":\"d1\"}")
    }

    @Test func labelsFiltersAndSendAs() async throws {
        let test = makeClient { request in
            switch request.path {
            case "/gmail/v1/users/me/labels" where request.method == "GET":
                StubResponse(json: "{\"labels\":[{\"id\":\"INBOX\",\"name\":\"INBOX\",\"type\":\"system\",\"messagesUnread\":3}]}")
            case "/gmail/v1/users/me/settings/filters" where request.method == "GET":
                StubResponse(json: "{\"filter\":[{\"id\":\"f1\",\"criteria\":{\"from\":\"x@y.test\"},\"action\":{\"addLabelIds\":[\"L1\"]}}]}")
            case "/gmail/v1/users/me/settings/sendAs":
                StubResponse(json: "{\"sendAs\":[{\"sendAsEmail\":\"a@example.test\",\"isPrimary\":true,\"displayName\":\"A\"}]}")
            case _ where request.method == "DELETE":
                StubResponse(status: 204)
            default:
                StubResponse(json: "{\"id\":\"L1\",\"name\":\"Work\"}")
            }
        }
        let labels = try await test.client.listLabels()
        #expect(labels.first?.messagesUnread == 3)
        #expect(try await test.client.createLabel(GmailLabel(name: "Work")).id == "L1")
        #expect(try await test.client.updateLabel(GmailLabel(id: "L1", name: "Work")).name == "Work")
        await #expect(throws: GmailError.self) { try await test.client.updateLabel(GmailLabel(name: "NoID")) }
        try await test.client.deleteLabel(id: "L1")
        let filters = try await test.client.listFilters()
        #expect(filters.first?.action?.addLabelIds == ["L1"])
        let created = try await test.client.createFilter(GmailFilter(criteria: FilterCriteria(from: "x@y.test"), action: FilterAction(addLabelIds: ["L1"])))
        #expect(created.id == "L1")
        try await test.client.deleteFilter(id: "f1")
        let sendAs = try await test.client.listSendAs()
        #expect(sendAs.first?.isPrimary == true)
    }

    @Test func watchAndStop() async throws {
        let test = makeClient { request in
            request.path.hasSuffix("/watch")
                ? StubResponse(json: "{\"historyId\":\"55\",\"expiration\":\"1700000000000\"}")
                : StubResponse(status: 204)
        }
        let response = try await test.client.watch(WatchRequest(topicName: "projects/p/topics/t", labelIds: ["INBOX"]))
        #expect(response.historyId == "55")
        try await test.client.stopWatch()
        #expect(test.server.requests.map(\.path) == ["/gmail/v1/users/me/watch", "/gmail/v1/users/me/stop"])
        #expect(test.server.requests[0].bodyText == "{\"labelIds\":[\"INBOX\"],\"topicName\":\"projects\\/p\\/topics\\/t\"}")
    }

    @Test func historyParsesRecords() async throws {
        let json = """
        {"history":[{"id":"1","messagesAdded":[{"message":{"id":"m1","threadId":"t1"}}],
         "labelsAdded":[{"message":{"id":"m2"},"labelIds":["STARRED"]}]}],"historyId":"99","nextPageToken":"p2"}
        """
        let test = makeClient { _ in StubResponse(json: json) }
        let page = try await test.client.listHistory(startHistoryId: "50")
        #expect(page.history.first?.messagesAdded?.first?.message.id == "m1")
        #expect(page.history.first?.labelsAdded?.first?.labelIds == ["STARRED"])
        #expect(page.historyId == "99")
        let query = try #require(test.server.requests.first).query
        #expect(query.contains("startHistoryId=50"))
        #expect(query.contains("maxResults=500"))
        #expect(query.contains("historyTypes=messageAdded&historyTypes=messageDeleted&historyTypes=labelAdded&historyTypes=labelRemoved"))
    }

    @Test func history404BecomesResync() async throws {
        let test = makeClient { _ in StubResponse(status: 404, json: errorBody(status: 404, reason: "notFound")) }
        await #expect(throws: GmailError.historyExpired) { try await test.client.listHistory(startHistoryId: "1") }
        #expect(test.server.requests.count == 1)
    }

    @Test func historyRejectsBadPageSize() async throws {
        let test = makeClient { _ in StubResponse(json: "{}") }
        await #expect(throws: GmailError.self) { try await test.client.listHistory(startHistoryId: "1", HistoryParams(maxResults: 501)) }
        #expect(test.server.requests.isEmpty)
    }

    @Test func peopleConnectionsAndOtherContacts() async throws {
        let connectionsJSON = """
        {"connections":[{"resourceName":"people/c1","names":[{"displayName":"Ana"}],"emailAddresses":[{"value":"ana@example.test"}]}],
         "nextSyncToken":"s1"}
        """
        let otherJSON = """
        {"otherContacts":[{"resourceName":"otherContacts/o1","emailAddresses":[{"value":"o@example.test"}]}],"nextPageToken":"p"}
        """
        let test = makeClient { request in
            request.path.hasSuffix("connections") ? StubResponse(json: connectionsJSON) : StubResponse(json: otherJSON)
        }
        let connections = try await test.client.listConnections(pageSize: 100)
        #expect(connections.contacts.first?.names?.first?.displayName == "Ana")
        #expect(connections.nextSyncToken == "s1")
        let others = try await test.client.listOtherContacts()
        #expect(others.contacts.first?.emailAddresses?.first?.value == "o@example.test")
        #expect(others.nextPageToken == "p")
        let first = test.server.requests[0]
        #expect(first.url.host() == "people.googleapis.com")
        #expect(first.path == "/v1/people/me/connections")
        #expect(first.query.contains("personFields=names%2CemailAddresses%2Cphotos"))
        #expect(test.server.requests[1].path == "/v1/otherContacts")
        #expect(test.server.requests[1].query.contains("readMask="))
        #expect(await test.client.unitsCharged == 0)
    }

    @Test func malformedBodyIsDecodingError() async throws {
        let test = makeClient { _ in StubResponse(json: "[1,2]") }
        await #expect(throws: GmailError.self) { try await test.client.getProfile() }
    }
}
