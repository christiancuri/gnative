import Foundation

private struct ConnectionsResponse: Decodable {
    var connections: [Contact]?
    var nextPageToken: String?
    var nextSyncToken: String?
}

private struct OtherContactsResponse: Decodable {
    var otherContacts: [Contact]?
    var nextPageToken: String?
    var nextSyncToken: String?
}

extension GmailClient {
    private static let personFields = "names,emailAddresses,photos"

    /// `people.connections.list` (needs `contacts.readonly`). The People API has its own quota: nothing is charged to Gmail's.
    public func listConnections(pageSize: Int = 1_000, pageToken: String? = nil, syncToken: String? = nil) async throws -> ContactsPage {
        var query = [
            URLQueryItem(name: "personFields", value: Self.personFields),
            URLQueryItem(name: "pageSize", value: String(pageSize)),
            URLQueryItem(name: "requestSyncToken", value: "true"),
        ]
        if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        if let syncToken { query.append(URLQueryItem(name: "syncToken", value: syncToken)) }
        let call = Call(
            operation: "people.connections.list", method: "GET", path: "/v1/people/me/connections",
            query: query, cost: 0, retry: .idempotent, service: .people
        )
        let response = try await fetch(ConnectionsResponse.self, call)
        return ContactsPage(contacts: response.connections ?? [], nextPageToken: response.nextPageToken, nextSyncToken: response.nextSyncToken)
    }

    /// `otherContacts.list` (people the user wrote to; needs `contacts.other.readonly`).
    public func listOtherContacts(pageSize: Int = 1_000, pageToken: String? = nil, syncToken: String? = nil) async throws -> ContactsPage {
        var query = [
            URLQueryItem(name: "readMask", value: Self.personFields),
            URLQueryItem(name: "pageSize", value: String(min(pageSize, 1_000))),
            URLQueryItem(name: "requestSyncToken", value: "true"),
        ]
        if let pageToken { query.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        if let syncToken { query.append(URLQueryItem(name: "syncToken", value: syncToken)) }
        let call = Call(
            operation: "people.otherContacts.list", method: "GET", path: "/v1/otherContacts",
            query: query, cost: 0, retry: .idempotent, service: .people
        )
        let response = try await fetch(OtherContactsResponse.self, call)
        return ContactsPage(contacts: response.otherContacts ?? [], nextPageToken: response.nextPageToken, nextSyncToken: response.nextSyncToken)
    }
}
