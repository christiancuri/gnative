import Foundation

/// An inline part of a message (`cid:`) that the scheme handler serves.
public struct InlineResource: Sendable, Hashable {
    public var data: Data
    public var mimeType: String

    public init(data: Data, mimeType: String) {
        self.data = data
        self.mimeType = mimeType
    }
}

/// What the scheme handler answers for one URL.
public struct MessageResponse: Sendable, Equatable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data
}

/// The content behind one message web view: the document, its inline parts and the remote-content mode.
public struct ServedMessage: Sendable {
    public var generation: Int
    public var index: Int
    public var document: MessageDocument
    public var inline: [String: InlineResource]
    public var remote: RemoteContent

    public init(generation: Int, index: Int, document: MessageDocument, inline: [String: InlineResource], remote: RemoteContent) {
        self.generation = generation
        self.index = index
        self.document = document
        self.inline = inline
        self.remote = remote
    }
}

/// Pure answer logic of the `x-gn` scheme (the `WKURLSchemeHandler` only forwards to it).
public enum MessageResponder {
    public static func respond(to url: String, served: ServedMessage?) -> MessageResponse {
        guard let served, let route = GNScheme.parse(url) else { return notFound }
        switch route {
        case let .message(generation, index) where generation == served.generation && index == served.index:
            var headers = ContentSecurity.commonHeaders
            headers["Content-Type"] = "text/html; charset=utf-8"
            headers["Content-Security-Policy"] = ContentSecurity.messageCSP(served.remote)
            return MessageResponse(status: 200, headers: headers, body: Data(served.document.html.utf8))
        case let .cid(generation, index, contentID) where generation == served.generation && index == served.index:
            guard let part = served.inline[contentID] else { return notFound }
            var headers = ContentSecurity.commonHeaders
            headers["Content-Type"] = part.mimeType
            headers["Content-Security-Policy"] = ContentSecurity.resourceCSP
            return MessageResponse(status: 200, headers: headers, body: part.data)
        default:
            return notFound
        }
    }

    private static var notFound: MessageResponse {
        var headers = ContentSecurity.commonHeaders
        headers["Content-Type"] = "text/plain; charset=utf-8"
        headers["Content-Security-Policy"] = ContentSecurity.resourceCSP
        return MessageResponse(status: 404, headers: headers, body: Data())
    }
}
