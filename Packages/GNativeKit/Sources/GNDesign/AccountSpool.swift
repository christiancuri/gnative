import AppKit
import QuartzCore
import SwiftUI

public enum AccountSpoolKind: Hashable, Sendable {
    /// One account: its colour and the initial drawn on the disc.
    case account(AccountTint, initial: String)
    /// "All accounts": three interlaced rings in the colours of the first accounts.
    case all([AccountTint])
    /// A saved view: a ring split into one arc per member (in the members' colours) around the first letter of its name.
    case view([AccountTint], name: String)
    /// The dashed "+" item.
    case add
}

public enum AccountSpoolStatus: Hashable, Sendable {
    case normal
    /// First sync: an arc in the account colour runs around the spool.
    case syncing
    /// Every spool at 60%.
    case offline
    /// 45%, dashed `danger` ring and a "!" pill.
    case signInExpired
}

/// The account "spool" of the account rail (HANDOFF §3 and HANDOFF-3 §2.4): a 40 px disc with
/// concentric rings and the account initial. Laid out in a 76 pt rail cell, 50 pt high.
public struct AccountSpool: View {
    private let kind: AccountSpoolKind
    private let status: AccountSpoolStatus
    private let isActive: Bool
    private let unread: Int

    public init(_ kind: AccountSpoolKind, status: AccountSpoolStatus = .normal, isActive: Bool = false, unread: Int = 0) {
        self.kind = kind
        self.status = status
        self.isActive = isActive
        self.unread = unread
    }

    /// Counter text: 1...99, then "99+"; nothing at zero.
    public static func counterText(_ count: Int) -> String? {
        if count <= 0 { return nil }
        return count > 99 ? "99+" : String(count)
    }

    private var discOpacity: Double {
        switch status {
        case .signInExpired: 0.45
        case .offline: 0.6
        case .normal, .syncing: 1
        }
    }

    public var body: some View {
        ZStack(alignment: .leading) {
            if isActive {
                Capsule()
                    .fill(GNToken.text.color)
                    .frame(width: 4, height: 30)
                    .frame(width: GNSize.rail, alignment: .leading)
                    .offset(x: -2)
            }
            spool
                .frame(width: GNSize.rail, height: GNSize.spoolActiveRing)
        }
        .frame(width: GNSize.rail, height: GNSize.spoolActiveRing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    private var spool: some View {
        ZStack {
            if isActive {
                Circle()
                    .strokeBorder(GNToken.text.color, lineWidth: 2)
                    .frame(width: GNSize.spoolActiveRing, height: GNSize.spoolActiveRing)
            }
            disc
                .opacity(discOpacity)
            if status == .signInExpired {
                Circle()
                    .strokeBorder(GNToken.danger.color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: GNSize.spool + 8, height: GNSize.spool + 8)
            }
            if status == .syncing {
                SyncArc(color: arcColor)
                    .frame(width: GNSize.spool + 8, height: GNSize.spool + 8)
            }
        }
        .frame(width: GNSize.spoolActiveRing, height: GNSize.spoolActiveRing)
        .overlay(alignment: .bottomTrailing) { badge.offset(x: 6, y: 2) }
    }

    private var arcColor: Color {
        switch kind {
        case let .account(tint, _): tint.color
        case let .all(tints), let .view(tints, _): tints.first?.color ?? GNToken.text2.color
        case .add: GNToken.text2.color
        }
    }

    @ViewBuilder private var disc: some View {
        switch kind {
        case let .account(tint, initial):
            SpoolDisc(tints: [tint])
                .overlay(
                    Text(initial.prefix(1).uppercased())
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(GNToken.onAcc.color)
                )
        case let .all(tints):
            SpoolDisc(tints: tints)
        case let .view(tints, name):
            ViewDisc(tints: tints, initial: String(name.prefix(1)).uppercased())
        case .add:
            Circle()
                .strokeBorder(GNToken.text3.color, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                .frame(width: GNSize.spool, height: GNSize.spool)
                .overlay(Image(systemName: "plus").font(.system(size: 16, weight: .regular)).foregroundStyle(GNToken.text2.color))
        }
    }

    @ViewBuilder private var badge: some View {
        if status == .signInExpired {
            CounterPill(text: "!", fill: GNToken.danger.color, foreground: GNToken.onAcc.color)
        } else if let text = Self.counterText(unread) {
            CounterPill(text: text, fill: GNToken.bgRail.color, foreground: GNToken.text.color)
        }
    }

    private var accessibilityText: String {
        let base: String
        switch kind {
        case let .account(_, initial): base = initial
        case .all: base = "All accounts"
        case let .view(_, name): base = "View \(name)"
        case .add: base = "Add account"
        }
        guard let counter = Self.counterText(unread) else { return base }
        return "\(base), \(counter) unread"
    }
}

/// Disc with 2 or 3 concentric rings in the account colour(s). Plain disc when only one colour is
/// given and the rings would not read; with several colours the rings interlace as conic gradients.
struct SpoolDisc: View {
    let tints: [AccountTint]

    var body: some View {
        ZStack {
            if tints.count > 1 {
                ForEach(Array(0..<3), id: \.self) { ring in
                    let inset = CGFloat(ring) * 4.5 + 2.25
                    Circle()
                        .inset(by: inset)
                        .stroke(conic(offset: Double(ring) / 3), lineWidth: 4.5)
                }
                Circle()
                    .inset(by: 13.5)
                    .fill(conic(offset: 0))
            } else if let tint = tints.first {
                Circle().fill(tint.color)
                ForEach(Array(0..<3), id: \.self) { ring in
                    Circle()
                        .inset(by: CGFloat(ring) * 4.5 + 3.5)
                        .stroke(ring.isMultiple(of: 2) ? Color.black.opacity(0.14) : Color.white.opacity(0.16), lineWidth: 1.5)
                }
            }
        }
        .frame(width: GNSize.spool, height: GNSize.spool)
        .clipShape(Circle())
    }

    private func conic(offset: Double) -> AngularGradient {
        let colors = tints.map(\.color)
        let loop = colors + [colors[0]]
        return AngularGradient(colors: loop, center: .center, angle: .degrees(offset * 360))
    }
}

/// The disc of a view: a raised disc with the first letter of the name, inside a ring cut into one arc per member. It reads differently
/// from an account (a solid colour) and from "All accounts" (interlaced full rings) at a glance.
struct ViewDisc: View {
    let tints: [AccountTint]
    let initial: String

    var body: some View {
        ZStack {
            Circle().fill(GNToken.bgRaised.color)
            ForEach(Array(tints.enumerated()), id: \.offset) { index, tint in
                let slice = 1.0 / Double(max(tints.count, 1))
                let gap = tints.count > 1 ? 0.025 : 0
                Circle()
                    .inset(by: 1.75)
                    .trim(from: Double(index) * slice + gap, to: Double(index + 1) * slice - gap)
                    .stroke(tint.color, style: StrokeStyle(lineWidth: 3.5, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            Text(initial)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(GNToken.text.color)
        }
        .frame(width: GNSize.spool, height: GNSize.spool)
    }
}

struct CounterPill: View {
    let text: String
    let fill: Color
    let foreground: Color

    var body: some View {
        Text(text)
            .font(GNFont.counter)
            .foregroundStyle(foreground)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(GNToken.bgRail.color, lineWidth: 1.5))
    }
}

/// The spinning arc of an account that is syncing. The rotation is a Core Animation animation: it runs in the render server, so it
/// costs the app no layout or SwiftUI update per frame (a SwiftUI `repeatForever` animation re-laid out the whole window at display rate
/// for as long as an account was syncing).
struct SyncArc: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SyncArcLayer(color: NSColor(color), spins: !reduceMotion)
    }
}

private struct SyncArcLayer: NSViewRepresentable {
    let color: NSColor
    let spins: Bool

    func makeNSView(context: Context) -> ArcView { ArcView() }

    func updateNSView(_ view: ArcView, context: Context) {
        view.color = color
        view.spins = spins
    }

    final class ArcView: NSView {
        private let arc = CAShapeLayer()
        var color: NSColor = .labelColor { didSet { arc.strokeColor = color.cgColor } }
        var spins = true { didSet { applyAnimation() } }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            arc.fillColor = nil
            arc.lineWidth = 2.5
            arc.lineCap = .round
            arc.strokeStart = 0
            arc.strokeEnd = 0.28
            layer?.addSublayer(arc)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layout() {
            super.layout()
            let inset = arc.lineWidth / 2
            let rect = bounds.insetBy(dx: inset, dy: inset)
            arc.bounds = bounds
            arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
            arc.path = CGPath(ellipseIn: rect, transform: nil)
            applyAnimation()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyAnimation()
        }

        private func applyAnimation() {
            arc.removeAnimation(forKey: "spin")
            guard spins, window != nil else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = 1.1
            spin.repeatCount = .infinity
            spin.isRemovedOnCompletion = false
            arc.add(spin, forKey: "spin")
        }
    }
}

#Preview("AccountSpool · dark") { AccountSpoolSamples().gnPreview(.dark) }
#Preview("AccountSpool · light") { AccountSpoolSamples().gnPreview(.light) }

struct AccountSpoolSamples: View {
    var body: some View {
        let all: [AccountTint] = [.sampleTomato, .sampleBlue, .sampleCitron]
        HStack(spacing: 0) {
            AccountSpool(.all(all), isActive: true, unread: 120)
            AccountSpool(.view([.sampleTomato, .sampleBlue], name: "Work"), isActive: true, unread: 40)
            AccountSpool(.account(.sampleTomato, initial: "P"), unread: 2)
            AccountSpool(.account(.sampleBlue, initial: "N"), isActive: true, unread: 38)
            AccountSpool(.account(.sampleCitron, initial: "A"), status: .signInExpired)
            AccountSpool(.account(.sampleGreen, initial: "D"), status: .syncing)
            AccountSpool(.account(.sampleViolet, initial: "K"), status: .offline, unread: 4)
            AccountSpool(.add)
        }
        .background(GNToken.bgRail.color)
    }
}

extension View {
    func gnPreview(_ scheme: ColorScheme) -> some View {
        GNSurfaceHost(scheme) { self }
    }
}
