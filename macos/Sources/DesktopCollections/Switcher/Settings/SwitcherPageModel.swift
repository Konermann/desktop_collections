import SwiftUI

/// What the page "Switcher" shows.
final class SwitcherPageModel: ObservableObject {
    struct State {
        var optionsThatAreOn: Set<SwitcherOption> = []
        var quickAccessMode = SwitcherEverywhereAppsDisplayMode.hidden
        var fitRange = SwitcherIconSizeRange.defaultFitToSpace
        var usageRange = SwitcherIconSizeRange.defaultUsage
        var iconSizes: SwitcherIconSizePreview?
    }

    private unowned let app: AppCoordinator
    let preview: SwitcherPreviewModel
    @Published private(set) var state = State()

    init(app: AppCoordinator) {
        self.app = app
        preview = SwitcherPreviewModel(app: app)
    }

    private var options: SwitcherOptionsController {
        app.switcherCoordinator.optionsController
    }

    func refresh() {
        preview.renderer.forgetRows()
        var state = State()
        state.optionsThatAreOn = Set(SwitcherOption.allCases.filter(options.isOn))
        state.quickAccessMode = options.currentEverywhereAppsDisplayMode
        showSizes(in: &state)
        self.state = state
        preview.drawAgain()
    }

    private func showSizes(in state: inout State) {
        state.fitRange = options.fitToSpaceIconSizeRange
        state.usageRange = options.usageIconSizeRange
        state.iconSizes = preview.renderer.iconSizes(on: app.window?.screen)
    }

    // MARK: Changing

    func set(_ option: SwitcherOption, isOn: Bool) {
        options.set(option, isOn: isOn)
        preview.showSettings()
    }

    func setQuickAccessMode(_ mode: SwitcherEverywhereAppsDisplayMode) {
        options.setEverywhereAppsDisplayMode(mode)
        preview.showSettings()
    }

    /// - Parameter isFinal: False while somebody still drags the slider, which only changes the sizes.
    func setIconSizeRange(_ range: SwitcherIconSizeRange, for purpose: SwitcherIconSizingPurpose, isFinal: Bool) {
        options.setIconSizeRange(range, for: purpose, isFinal: isFinal)
        if !isFinal {
            showSizes(in: &state)
            preview.drawAgain()
        }
    }
}
