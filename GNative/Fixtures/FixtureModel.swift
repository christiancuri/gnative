import Foundation
import GNAppCore
import GNCore
import GNDesign

extension MainWindowModel {
    /// Main window model over fictional data, with fixed account colours and a fixed clock.
    static func fixture(_ scenario: FixtureDataSource.Scenario = .normal) -> MainWindowModel {
        let suite = "gn.fixture.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let colors = AccountColorStore(defaults: defaults)
        let palette = AccountPalette.entries
        colors.setTint(palette[0].tint, for: FixtureDataSource.personal.rawValue)
        colors.setTint(palette[9].tint, for: FixtureDataSource.nodo.rawValue)
        colors.setTint(palette[3].tint, for: FixtureDataSource.atelier.rawValue)
        for (index, name) in ["dune", "kiln", "meadow", "harbor", "quill", "ember", "vale"].enumerated() {
            let order = [5, 11, 13, 7, 2, 12, 4]
            colors.setTint(palette[order[index]].tint, for: "fixture-\(name)")
        }
        let views = AccountViewStore.fixture()
        return MainWindowModel(
            dataSource: FixtureDataSource(scenario: scenario, viewStore: views),
            colors: colors,
            viewStore: views,
            calendar: FixtureDataSource.calendar,
            clock: { FixtureDataSource.now }
        )
    }
}
