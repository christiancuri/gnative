#if DEBUG
import GNCore
import GNDesign
import GNWeb
import SwiftUI

/// Loads the fixture accounts, then shows `content` with a hub that has a composer open.
private struct ComposerPreviewHost<Content: View>: View {
    @State private var hub: ComposerHub?
    @ViewBuilder let content: (ComposerHub) -> Content

    var body: some View {
        Group {
            if let hub { content(hub) } else { Color.clear }
        }
        .task {
            let model = MainWindowModel.fixture()
            await model.loadAll()
            let created = ComposerHub(main: model, ai: FakeAIComposeService(delay: .milliseconds(20)))
            created.compose(to: [EmailAddress(name: "Marta Lins", email: "marta@prado.example")])
            hub = created
        }
    }
}

#Preview("Composer panel · dark") {
    ComposerPreviewHost { hub in
        if let panel = hub.panel { ComposerPanelView(model: panel, session: hub.session(for: panel), hub: hub) }
    }
    .frame(width: 760, height: 760)
    .preferredColorScheme(.dark)
}

#Preview("Composer panel · light") {
    ComposerPreviewHost { hub in
        if let panel = hub.panel { ComposerPanelView(model: panel, session: hub.session(for: panel), hub: hub) }
    }
    .frame(width: 760, height: 760)
    .preferredColorScheme(.light)
}

#Preview("Composer window · dark") {
    ComposerPreviewHost { hub in
        if let panel = hub.panel { ComposerWindowView(model: panel, session: hub.session(for: panel), hub: hub) }
    }
    .frame(width: 780, height: 680)
    .preferredColorScheme(.dark)
}

#Preview("Composer window · light") {
    ComposerPreviewHost { hub in
        if let panel = hub.panel { ComposerWindowView(model: panel, session: hub.session(for: panel), hub: hub) }
    }
    .frame(width: 780, height: 680)
    .preferredColorScheme(.light)
}

#Preview("AI Home · dark") {
    ComposerPreviewHost { hub in
        AIHomeView(home: AIHomeModel(), hub: hub)
    }
    .frame(width: 900, height: 700)
    .preferredColorScheme(.dark)
}

#Preview("AI Home · light") {
    ComposerPreviewHost { hub in
        AIHomeView(home: AIHomeModel(), hub: hub)
    }
    .frame(width: 900, height: 700)
    .preferredColorScheme(.light)
}
#endif
