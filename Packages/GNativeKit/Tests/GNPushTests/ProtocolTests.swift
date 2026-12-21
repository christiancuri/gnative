import Foundation
@testable import GNPush
import Testing

@Suite struct ProtocolTests {
    @Test func accountHashIsSHA256OfTheLowercasedEmail() {
        #expect(PushAccount.hash(email: "alice@example.test") == "69b1145a03334875161ea18c1373b5703aeeff144990a9f847867ff83ed5aaad")
        #expect(PushAccount.hash(email: "ALICE@Example.TEST") == PushAccount.hash(email: "alice@example.test"))
        #expect(PushAccount.hash(email: "x@example.test").count == 64)
    }

    @Test func endpointBuildsTheHandshakeURL() {
        let url = PushEndpoint().url(accountHash: "abc", deviceID: "dev-1")
        #expect(url.absoluteString == "wss://gnative.copera.ai/v1/push?account=abc&device=dev-1")
        let local = PushEndpoint(host: URL(string: "ws://127.0.0.1:8787")!).url(accountHash: "h", deviceID: "d")
        #expect(local.absoluteString == "ws://127.0.0.1:8787/v1/push?account=h&device=d")
    }

    @Test func deviceIDIsGeneratedOnceAndKept() throws {
        let defaults = try #require(UserDefaults(suiteName: "gnative.tests.\(UUID().uuidString)"))
        let first = DeviceIdentity.stableID(defaults: defaults)
        #expect(UUID(uuidString: first) != nil)
        #expect(DeviceIdentity.stableID(defaults: defaults) == first)
        #expect(first == first.lowercased())
    }

    @Test func decodesReady() {
        #expect(PushCodec.decode(Frames.ready) == .ready(protocolVersion: 1))
        #expect(PushCodec.decode(#"{"type":"ready","protocol":7,"extra":true}"#) == .ready(protocolVersion: 7))
    }

    @Test func decodesChangedWithTextOrNumericHistoryID() {
        #expect(PushCodec.decode(Frames.changed("9876543210")) == .changed(historyID: "9876543210"))
        #expect(PushCodec.decode(#"{"type":"gmail.changed","historyId":42}"#) == .changed(historyID: "42"))
        #expect(PushCodec.decode(#"{"type":"gmail.changed"}"#) == .unknown)
    }

    @Test func decodesTestOKAndErrors() {
        #expect(PushCodec.decode(Frames.testOK) == .testOK)
        #expect(PushCodec.decode(#"{"type":"error","code":"invalid_json"}"#) == .error(code: "invalid_json"))
    }

    @Test func unknownTypesAreIgnoredAndGarbageIsRejected() {
        #expect(PushCodec.decode(#"{"type":"future.thing","a":1}"#) == .unknown)
        #expect(PushCodec.decode("not json") == nil)
        #expect(PushCodec.decode("[1,2]") == nil)
        #expect(PushCodec.decode(#"{"type":5}"#) == nil)
    }

    @Test func theTestFrameIsATestMessage() throws {
        let object = try #require(try JSONSerialization.jsonObject(with: Data(PushCodec.testFrame.utf8)) as? [String: String])
        #expect(object == ["type": "test"])
    }
}
