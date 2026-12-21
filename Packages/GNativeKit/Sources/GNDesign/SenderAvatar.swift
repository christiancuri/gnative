import SwiftUI

public enum SenderAvatarState: Hashable, Sendable {
    /// 34 px disc in the account colour, 25 px avatar.
    case unread
    /// 1.5 px ring, 26 px avatar.
    case read
    /// Dashed 1.5 px ring.
    case draft
    /// Automatic sender without a logo: neutral icon instead of the photo.
    case automatic
    /// Multi-select: a check on the account colour.
    case marked
}

/// Sender avatar with the account ring (HANDOFF §3). `image` is the sender photo; without it the
/// initials are drawn.
public struct SenderAvatar: View {
    public static let size: CGFloat = 34

    private let state: SenderAvatarState
    private let tint: AccountTint
    private let initials: String
    private let image: Image?
    private let gapColor: Color

    public init(
        _ state: SenderAvatarState,
        tint: AccountTint,
        initials: String = "",
        image: Image? = nil,
        gapColor: Color = GNToken.bgSurface.color
    ) {
        self.state = state
        self.tint = tint
        self.initials = initials
        self.image = image
        self.gapColor = gapColor
    }

    public var body: some View {
        ZStack {
            switch state {
            case .unread:
                SpoolDisc(tints: [tint]).frame(width: Self.size, height: Self.size)
                Circle().fill(gapColor).frame(width: 28, height: 28)
                face(diameter: 25)
            case .read:
                Circle().strokeBorder(tint.color, lineWidth: 1.5)
                face(diameter: 26)
            case .draft:
                Circle().strokeBorder(tint.color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                face(diameter: 26)
            case .automatic:
                Circle().strokeBorder(tint.color, lineWidth: 1.5)
                neutralFace(diameter: 26)
            case .marked:
                Circle().fill(tint.color)
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(GNToken.onAcc.color)
            }
        }
        .frame(width: Self.size, height: Self.size)
    }

    @ViewBuilder
    private func face(diameter: CGFloat) -> some View {
        if let image {
            image.resizable().scaledToFill().frame(width: diameter, height: diameter).clipShape(Circle())
        } else {
            Circle()
                .fill(GNToken.bgHover.color)
                .frame(width: diameter, height: diameter)
                .overlay(
                    Text(initials.prefix(2).uppercased())
                        .font(.system(size: diameter * 0.4, weight: .semibold))
                        .foregroundStyle(GNToken.text2.color)
                )
        }
    }

    private func neutralFace(diameter: CGFloat) -> some View {
        Circle()
            .fill(GNToken.bgHover.color)
            .frame(width: diameter, height: diameter)
            .overlay(Image(systemName: "building.2.fill").font(.system(size: diameter * 0.42)).foregroundStyle(GNToken.text3.color))
    }
}

#Preview("SenderAvatar · dark") { SenderAvatarSamples().gnPreview(.dark) }
#Preview("SenderAvatar · light") { SenderAvatarSamples().gnPreview(.light) }

struct SenderAvatarSamples: View {
    var body: some View {
        let tints: [AccountTint] = [.sampleTomato, .sampleBlue, .sampleCitron]
        VStack(alignment: .leading, spacing: GNSpacing.m) {
            ForEach([SenderAvatarState.unread, .read, .draft, .automatic, .marked], id: \.self) { state in
                HStack(spacing: GNSpacing.m) {
                    ForEach(Array(tints.enumerated()), id: \.offset) { _, tint in
                        SenderAvatar(state, tint: tint, initials: "LD")
                    }
                }
            }
        }
    }
}
