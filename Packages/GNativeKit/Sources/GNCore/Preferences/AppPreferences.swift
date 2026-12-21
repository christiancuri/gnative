import Foundation

/// The Text Size slider: 9 marks, index 0 to 8. Anything out of range is clamped.
public struct TextSize: Codable, Hashable, Sendable {
    public static let steps = 9
    public static let standard = TextSize(1)

    public private(set) var step: Int

    public init(_ step: Int) {
        self.step = min(max(step, 0), Self.steps - 1)
    }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(Int.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(step)
    }
}

/// A sidebar favourite: a system mailbox by name ("inbox"), or a label of one account ("label:<account>/<label id>").
public struct FavoriteMailbox: Codable, Hashable, Sendable {
    public var raw: String

    public init(_ raw: String) { self.raw = raw }

    public static let inbox = FavoriteMailbox("inbox")
    public static let starred = FavoriteMailbox("starred")
    public static let snoozed = FavoriteMailbox("snoozed")
    public static let drafts = FavoriteMailbox("drafts")
    public static let sent = FavoriteMailbox("sent")
    public static let allMail = FavoriteMailbox("allMail")
    public static let spam = FavoriteMailbox("spam")
    public static let trash = FavoriteMailbox("trash")

    public static func label(account: AccountID, id: String) -> FavoriteMailbox { FavoriteMailbox("label:\(account.rawValue)/\(id)") }

    public static let factory: [FavoriteMailbox] = [.inbox, .starred, .drafts, .sent, .allMail, .spam, .trash]

    public init(from decoder: any Decoder) throws { raw = try decoder.singleValueContainer().decode(String.self) }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }
}

/// General: the default reader, Dock and menu bar, login codes and sound.
public struct GeneralPreferences: Codable, Equatable, Sendable {
    /// Bundle id of the app that handles `mailto:`; `nil` leaves the system as it is.
    public var defaultEmailReader: String?
    public var groupIntoConversations = true
    public var showDockBadge = true
    public var showMenuBarItem = false
    public var showUnreadCountInMenuBar = false
    /// The pop-up that shows a sign-in code from a new message.
    public var showLoginCodeHUD = true
    public var copyLoginCodeAutomatically = false
    public var composeFrom = ComposeFrom.automatic
    /// The address used when `composeFrom` is `.fixed`.
    public var fixedComposeAddress: String?
    public var deleteKey = DeleteKeyAction.promptForPreference
    public var playSoundEffects = true
    public var softwareUpdates = UpdateChannel.stable
    /// "Hide Dock icon": gnative keeps running in the menu bar.
    public var hideDockIcon = false
    /// "Clear the clipboard 90 seconds after copying a code".
    public var clearClipboardAfterCode = false
    /// Where the code pop-up appears, and how far from the top or bottom edge of the screen.
    public var codeHUDPosition = CodeHUDPosition.bottomCenter
    public var codeHUDOffset = CodeHUDPlacement.defaultOffset

    public init() {}

    // Settings saved by an older version lack the newer keys: each falls back to its default instead of dropping the whole panel.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        defaultEmailReader = try values.decodeIfPresent(String.self, forKey: .defaultEmailReader)
        groupIntoConversations = try values.decodeIfPresent(Bool.self, forKey: .groupIntoConversations) ?? groupIntoConversations
        showDockBadge = try values.decodeIfPresent(Bool.self, forKey: .showDockBadge) ?? showDockBadge
        showMenuBarItem = try values.decodeIfPresent(Bool.self, forKey: .showMenuBarItem) ?? showMenuBarItem
        showUnreadCountInMenuBar = try values.decodeIfPresent(Bool.self, forKey: .showUnreadCountInMenuBar) ?? showUnreadCountInMenuBar
        showLoginCodeHUD = try values.decodeIfPresent(Bool.self, forKey: .showLoginCodeHUD) ?? showLoginCodeHUD
        copyLoginCodeAutomatically = try values.decodeIfPresent(Bool.self, forKey: .copyLoginCodeAutomatically) ?? copyLoginCodeAutomatically
        composeFrom = try values.decodeIfPresent(ComposeFrom.self, forKey: .composeFrom) ?? composeFrom
        fixedComposeAddress = try values.decodeIfPresent(String.self, forKey: .fixedComposeAddress)
        deleteKey = try values.decodeIfPresent(DeleteKeyAction.self, forKey: .deleteKey) ?? deleteKey
        playSoundEffects = try values.decodeIfPresent(Bool.self, forKey: .playSoundEffects) ?? playSoundEffects
        softwareUpdates = try values.decodeIfPresent(UpdateChannel.self, forKey: .softwareUpdates) ?? softwareUpdates
        hideDockIcon = try values.decodeIfPresent(Bool.self, forKey: .hideDockIcon) ?? hideDockIcon
        clearClipboardAfterCode = try values.decodeIfPresent(Bool.self, forKey: .clearClipboardAfterCode) ?? clearClipboardAfterCode
        codeHUDPosition = try values.decodeIfPresent(CodeHUDPosition.self, forKey: .codeHUDPosition) ?? codeHUDPosition
        codeHUDOffset = try values.decodeIfPresent(Double.self, forKey: .codeHUDOffset) ?? codeHUDOffset
    }
}

public struct AppearancePreferences: Codable, Equatable, Sendable {
    public var theme = AppTheme.system
    public var textSize = TextSize.standard
    public var useDarkBackgroundsForMessages = true
    public var listDensity = ListDensity.standard
    /// "Keep sidebar dark": the sidebar stays dark when the app is light.
    public var keepSidebarDark = false

    public init() {}
}

public struct ListPreferences: Codable, Equatable, Sendable {
    public var leftEdgeSwipe = SwipeKind.markUnread
    public var secondaryLeftEdgeSwipe = SwipeKind.star
    public var rightEdgeSwipe = SwipeKind.archive
    public var secondaryRightEdgeSwipe = SwipeKind.trash
    public var nextSelection = NextSelection.rowBelow
    public var showCountForStarred = true
    public var showCountForDrafts = true
    public var showUnreadCountForSpam = true
    public var showMoreSections = true
    /// Lines of message preview in a row, 0 to 3.
    public var previewLines = 2

    public var clampedPreviewLines: Int { min(max(previewLines, 0), 3) }
    public var favorites = FavoriteMailbox.factory

    public init() {}
}

public struct ReadingPreferences: Codable, Equatable, Sendable {
    public var conversationOrder = ConversationOrder.oldestFirst
    public var openAttachmentsIn = AttachmentOpener.internalFolder
    public var preventRemoteImages = false
    public var preventTracking = true
    public var markRead = MarkReadPolicy.immediately
    /// Used when `markRead` is `.afterDelay`.
    public var markReadDelaySeconds = 3
    /// "Show tracker count": how many trackers were blocked in a message.
    public var showTrackerCount = true
    /// "Show sender logos": a company's logo next to its mail (looked up on the sender's own domain).
    public var showSenderLogos = true
    /// "Message appearance in Dark Mode".
    public var messageDarkMode = MessageDarkMode.automatic

    public init() {}
}

public struct WritingPreferences: Codable, Equatable, Sendable {
    public var undoSend = UndoSendDelay.seconds5
    public var selectionQuoting = SelectionQuoting.askMe
    public var format = ComposeFormat.richText
    public var defaultFont = DefaultFont.sansSerif
    public var showEntireAddress = false
    public var insertSignatureBeforeQuotedText = true
    public var addressSuggestionBlocklist: [String] = []

    public init() {}
}

/// Hours in minutes since midnight and weekdays 1 (Sunday) to 7, as `Calendar` numbers them.
public struct NotificationSchedule: Codable, Equatable, Sendable {
    public var enabled = false
    public var startMinute = 9 * 60
    public var endMinute = 18 * 60
    public var weekdays: [Int] = [2, 3, 4, 5, 6]

    public init() {}
}

public struct NotificationPreferences: Codable, Equatable, Sendable {
    public var enabled = true
    public var bannerAction = BannerAction.archive
    public var sound = NotificationSound.standard
    public var schedule = NotificationSchedule()

    public init() {}
}

public struct AIPreferences: Codable, Equatable, Sendable {
    public var enabled = false
    public var provider = AIProvider.anthropic
    /// Empty means the provider's default model.
    public var model = ""
    public var writingInstructions = ""
    /// The server of `openAICompatible` (Ollama, LM Studio...).
    public var compatibleBaseURL = ""
    /// Codex only: Fast asks the CLI for its fast service tier (`service_tier="fast"`).
    public var speed = AISpeed.standard
    /// Reasoning effort for the command-line agents; `.default` leaves the CLI's own setting.
    public var effort = AIEffortChoice.default

    public init() {}

    // Settings saved by an older version lack the newer keys: each falls back to its default instead of dropping the whole panel.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
        provider = try values.decodeIfPresent(AIProvider.self, forKey: .provider) ?? provider
        model = try values.decodeIfPresent(String.self, forKey: .model) ?? model
        writingInstructions = try values.decodeIfPresent(String.self, forKey: .writingInstructions) ?? writingInstructions
        compatibleBaseURL = try values.decodeIfPresent(String.self, forKey: .compatibleBaseURL) ?? compatibleBaseURL
        speed = try values.decodeIfPresent(AISpeed.self, forKey: .speed) ?? speed
        effort = try values.decodeIfPresent(AIEffortChoice.self, forKey: .effort) ?? effort
    }
}

public struct ShortcutPreferences: Codable, Equatable, Sendable {
    public var set = ShortcutSet.gnative

    public init() {}
}

public struct AdvancedPreferences: Codable, Equatable, Sendable {
    public var verboseLogging = false
    public var clientSideSnoozing = false
    public var adaptiveCacheManagement = true
    /// "Download messages in the background": fetch the bodies of mail nobody opened yet, for offline reading and local search.
    public var downloadInBackground = true

    public init() {}

    // Settings saved by an older version lack the newer keys: each falls back to its default instead of dropping the whole panel.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        verboseLogging = try values.decodeIfPresent(Bool.self, forKey: .verboseLogging) ?? verboseLogging
        clientSideSnoozing = try values.decodeIfPresent(Bool.self, forKey: .clientSideSnoozing) ?? clientSideSnoozing
        adaptiveCacheManagement = try values.decodeIfPresent(Bool.self, forKey: .adaptiveCacheManagement) ?? adaptiveCacheManagement
        downloadInBackground = try values.decodeIfPresent(Bool.self, forKey: .downloadInBackground) ?? downloadInBackground
    }
}

/// Every app-wide preference. One value per Settings panel; each panel is stored on its own so a bad value in one never touches another.
public struct AppPreferences: Equatable, Sendable {
    public var general = GeneralPreferences()
    public var appearance = AppearancePreferences()
    public var list = ListPreferences()
    public var reading = ReadingPreferences()
    public var writing = WritingPreferences()
    public var notifications = NotificationPreferences()
    public var ai = AIPreferences()
    public var shortcuts = ShortcutPreferences()
    public var advanced = AdvancedPreferences()

    public init() {}
}

/// Per account (the colour stays in `AccountColorStore`; it is not duplicated here).
public struct AccountPreferences: Codable, Equatable, Sendable {
    /// The display name; `nil` uses the name Google gave.
    public var description: String?
    public var notify = NotifyScope.inbox
    public var sound = NotificationSound.standard
    /// Signature ids (they live in the store) for a new message and for a reply.
    public var newMessageSignatureID: String?
    public var replySignatureID: String?

    public init() {}
}
