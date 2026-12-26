import SwiftUI

/// What the page "Switcher" shows.
final class SwitcherPageModel: ObservableObject {
    struct State {
        var optionsThatAreOn: Set<SwitcherOption> = []
        var quickAccessMode = SwitcherEverywhereAppsDisplayMode.hidden
        var fitRange = SwitcherIconSizeRange.defaultFitToSpace
        var usageRange = SwitcherIconSizeRange.defaultUsage
        var iconSizes: SwitcherIconSizePreview?
        var quickAccessApps: [SettingsApp] = []
        var searchOnlyApps: [SettingsApp] = []
        var hiddenApps: [SettingsApp] = []
        /// Grows with every change, so that the preview knows when to draw again.
        var revision = 0
    }

    private unowned let app: AppCoordinator
    let previewRenderer: SwitcherPreviewRenderer
    @Published private(set) var state = State()
    /// The option under the pointer or with the keyboard focus.
    @Published private(set) var pointedVariant: SwitcherPreviewRenderer.Variant?
    @Published var openAppID: String?
    private var pendingLeave: DispatchWorkItem?

    init(app: AppCoordinator) {
        self.app = app
        previewRenderer = SwitcherPreviewRenderer(app: app)
    }

    var appSettings: AppSettingsController {
        app.appSettingsController
    }

    private var options: SwitcherOptionsController {
        app.switcherCoordinator.optionsController
    }

    func refresh() {
        var state = State()
        state.optionsThatAreOn = Set(SwitcherOption.allCases.filter(options.isOn))
        state.quickAccessMode = options.currentEverywhereAppsDisplayMode
        state.fitRange = options.fitToSpaceIconSizeRange
        state.usageRange = options.usageIconSizeRange
        state.iconSizes = previewRenderer.iconSizes(on: app.window?.screen) ?? self.state.iconSizes
        state.quickAccessApps = appSettings.apps(in: .quickAccess)
        state.searchOnlyApps = appSettings.apps(in: .searchOnly)
        state.hiddenApps = appSettings.apps(in: .hidden)
        state.revision = self.state.revision + 1
        self.state = state
    }

    // MARK: Preview

    var previewHelp: String {
        switch pointedVariant {
        case .option(let option): option.help
        case .quickAccess(let mode): mode.help
        case nil: "This is how it looks now."
        }
    }

    /// Shows an option in the preview while the pointer is on it. On the way from one option to the next,
    /// the preview does not go back in between.
    func point(at variant: SwitcherPreviewRenderer.Variant, isPointedAt: Bool) {
        if isPointedAt {
            pendingLeave?.cancel()
            pointedVariant = variant
        } else if pointedVariant == variant {
            let leave = DispatchWorkItem { [weak self] in
                self?.pointedVariant = nil
            }
            pendingLeave = leave
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: leave)
        }
    }

    // MARK: Changing

    func set(_ option: SwitcherOption, isOn: Bool) {
        options.set(option, isOn: isOn)
    }

    func setQuickAccessMode(_ mode: SwitcherEverywhereAppsDisplayMode) {
        options.setEverywhereAppsDisplayMode(mode)
    }

    func setIconSizeRange(_ range: SwitcherIconSizeRange, for purpose: SwitcherIconSizingPurpose, isFinal: Bool) {
        options.setIconSizeRange(range, for: purpose, isFinal: isFinal)
        if !isFinal {
            refresh()
        }
    }
}
