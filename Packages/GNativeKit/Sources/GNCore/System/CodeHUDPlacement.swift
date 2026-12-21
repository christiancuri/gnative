import CoreGraphics
import Foundation

/// Where the sign-in code pop-up sits on the screen (Settings › General › Sign-in Codes).
public enum CodeHUDPosition: String, Codable, CaseIterable, Sendable {
    case bottomCenter, topCenter, topRight, bottomRight

    public var settingsTitle: String {
        switch self {
        case .bottomCenter: "Bottom center"
        case .topCenter: "Top center"
        case .topRight: "Top right"
        case .bottomRight: "Bottom right"
        }
    }
}

/// The frame arithmetic of the pop-up. Pure, in AppKit coordinates (origin at the bottom left, y up).
public enum CodeHUDPlacement {
    /// Allowed range of the distance from the edge, in points.
    public static let offsetRange: ClosedRange<Double> = 40...300
    public static let defaultOffset: Double = 120
    /// Gap to the side edge for the right-hand positions.
    public static let sideMargin: CGFloat = 16

    /// The bottom left corner of a pop-up of `size` inside `visibleFrame` (the screen without the menu bar and the Dock).
    /// `offset` is the distance from the top or bottom edge, whichever the position is on.
    public static func origin(visibleFrame: CGRect, size: CGSize, position: CodeHUDPosition, offset: Double) -> CGPoint {
        let distance = CGFloat(min(max(offset, offsetRange.lowerBound), offsetRange.upperBound))
        let x: CGFloat
        switch position {
        case .bottomCenter, .topCenter: x = visibleFrame.midX - size.width / 2
        case .topRight, .bottomRight: x = visibleFrame.maxX - size.width - sideMargin
        }
        let y: CGFloat
        switch position {
        case .bottomCenter, .bottomRight: y = visibleFrame.minY + distance
        case .topCenter, .topRight: y = visibleFrame.maxY - size.height - distance
        }
        return CGPoint(x: x, y: y)
    }
}
