import SwiftUI

/// The reader's conversation line: 2 px vertical line in the account colour, drawn behind the
/// 32 px avatars (HANDOFF §3 and §8). Solid, or dashed (2/5) for the stretch to the reply box.
public struct ConversationLine: View {
    public enum Style: Hashable, Sendable {
        case solid
        case dashed
    }

    public static let width: CGFloat = 2

    private let tint: AccountTint
    private let style: Style

    public init(tint: AccountTint, style: Style = .solid) {
        self.tint = tint
        self.style = style
    }

    public var body: some View {
        VerticalLine()
            .stroke(
                tint.color,
                style: StrokeStyle(lineWidth: Self.width, lineCap: .butt, dash: style == .dashed ? [Self.width * 2, Self.width * 2.5] : [])
            )
            .frame(width: Self.width)
    }
}

struct VerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

extension View {
    /// Lets an avatar "cut" the conversation line: a 3 px ring in the background colour around it.
    public func conversationLineCutout(background: Color = GNToken.bgSurface.color, gap: CGFloat = 3) -> some View {
        padding(gap).background(background, in: Circle())
    }
}

#Preview("ConversationLine · dark") { ConversationLineSamples().gnPreview(.dark) }
#Preview("ConversationLine · light") { ConversationLineSamples().gnPreview(.light) }

struct ConversationLineSamples: View {
    var body: some View {
        HStack(spacing: GNSpacing.xl) {
            ForEach([ConversationLine.Style.solid, .dashed], id: \.self) { style in
                ZStack {
                    ConversationLine(tint: .sampleBlue, style: style)
                    VStack(spacing: 36) {
                        ForEach(0..<3, id: \.self) { _ in
                            SenderAvatar(.read, tint: .sampleBlue, initials: "LD")
                                .scaleEffect(32 / SenderAvatar.size)
                                .conversationLineCutout()
                        }
                    }
                }
                .frame(height: 220)
            }
        }
    }
}
