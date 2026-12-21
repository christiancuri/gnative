import Foundation
@testable import GNWeb
import Testing

@Suite("Content rules and trackers")
struct ContentRulesAndTrackerTests {
    private func parse(_ json: String) throws -> [[String: Any]] {
        let object = try JSONSerialization.jsonObject(with: Data(json.utf8))
        return try #require(object as? [[String: Any]])
    }

    private func filters(_ rules: [[String: Any]]) -> [String] {
        rules.compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
    }

    @Test func blockAllCoversHTTPWebSocketsAndFTPForEveryType() throws {
        let rules = try parse(ContentRules.blockAllRemote)
        #expect(filters(rules) == ["^https?://", "^wss?://", "^ftp://"])
        for rule in rules {
            #expect((rule["action"] as? [String: Any])?["type"] as? String == "block")
            // No resource-type: applies to images too.
            #expect((rule["trigger"] as? [String: Any])?["resource-type"] == nil)
        }
    }

    @Test func exceptImagesNeverListsTheImageType() throws {
        let rules = try parse(ContentRules.blockRemoteExceptImages)
        let types = try #require((rules[0]["trigger"] as? [String: Any])?["resource-type"] as? [String])
        #expect(!types.contains("image"))
        for essential in ["style-sheet", "script", "font", "media", "document", "popup", "raw"] {
            #expect(types.contains(essential), "\(essential)")
        }
        #expect((rules[1]["trigger"] as? [String: Any])?["resource-type"] == nil)
    }

    @Test func trackerListCoversEveryHostAndPathWithEscapedDots() throws {
        let rules = try parse(ContentRules.blockTrackers)
        #expect(rules.count == TrackerList.hosts.count + TrackerList.mailerHosts.count * 6 + TrackerList.paths.count)
        for filter in filters(rules) {
            #expect(filter.hasPrefix("^https?://"))
            #expect(!filter.replacingOccurrences(of: "\\.", with: "").replacingOccurrences(of: ".*", with: "").contains("."), "unescaped dot in \(filter)")
        }
        let pathRules = rules.suffix(TrackerList.paths.count)
        for rule in pathRules {
            #expect((rule["trigger"] as? [String: Any])?["resource-type"] as? [String] == ["image"])
        }
    }

    @Test func listsDependOnTheModeAndAlwaysIncludeTrackers() {
        #expect(ContentRules.lists(for: .blocked).map(\.id) == [ContentRules.blockAllID, ContentRules.blockTrackersID])
        #expect(ContentRules.lists(for: .imagesAllowed).map(\.id) == [ContentRules.blockExceptImagesID, ContentRules.blockTrackersID])
        #expect(ContentRules.lists(for: .blocked, blockTrackers: false).map(\.id) == [ContentRules.blockAllID])
    }

    @Test func knownTrackersAreRecognisedBySuffixNotSubstring() {
        #expect(TrackerList.isTracker("https://abc.list-manage.com/track/open.php?u=1"))
        #expect(TrackerList.isTracker("http://mandrillapp.com/track/open.php?u=1"))
        #expect(!TrackerList.isTracker("http://mandrillapp.com/x.png"))
        #expect(TrackerList.isTracker("https://email.mailgun.org/o/abc123"))
        #expect(!TrackerList.isTracker("https://img.mailgun.org/c/hero.png"))
        #expect(TrackerList.isTracker("https://pixel.mailtrack.io/anything.png"))
        #expect(TrackerList.isTracker("//click.sendgrid.net/wf/open?upn=1"))
        #expect(TrackerList.isTracker("https://shop.example/wf/open?id=1"))
        #expect(!TrackerList.isTracker("https://notlist-manage.com/logo.png"))
        #expect(!TrackerList.isTracker("https://cdn.example.com/logo.png"))
        #expect(!TrackerList.isTracker("https://evil.test/?u=list-manage.com"))
        #expect(!TrackerList.isTracker("data:image/gif;base64,AAAA"))
        #expect(!TrackerList.isTracker("cid:logo"))
    }

    @Test func declaredPixelsLoseTheirSource() {
        let html = """
        <img src="https://cdn.example.com/p.png" width="1" height="1">\
        <img src='https://cdn.example.com/q.png' style="width: 0px; height:0">\
        <img src="https://cdn.example.com/photo.png" width="600">\
        <img src="https://a.list-manage.com/track/open.php" width="40">\
        <img src="cid:logo" width="1">
        """
        let result = TrackerList.neutralize(html)
        #expect(result.count == 3)
        #expect(!result.html.contains("p.png"))
        #expect(!result.html.contains("q.png"))
        #expect(!result.html.contains("list-manage"))
        #expect(result.html.contains("photo.png"))
        #expect(result.html.contains("cid:logo"))
        #expect(result.html.contains(TrackerList.blankImage))
    }
}
