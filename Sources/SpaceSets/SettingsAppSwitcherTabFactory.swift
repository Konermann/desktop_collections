import AppKit
import Foundation

extension AppCoordinator {
func makeAppSwitcherTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("App Switcher"))

    let assignmentSection = makeSwitcherAssignmentSection()
    stack.addArrangedSubview(assignmentSection)
    assignmentSection.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    let blocklistSection = makeSwitcherBlocklistSection()
    stack.addArrangedSubview(blocklistSection)
    return makeTabContainer(stack)
}

func makeSwitcherBlocklistSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7

    stack.addArrangedSubview(sectionTitle("Hidden Switcher Apps"))

    let pickerRow = horizontalRow()
    settingsUI.appSwitcher.blocklistPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    settingsUI.appSwitcher.blocklistPopup.widthAnchor.constraint(equalToConstant: 250).isActive = true
    settingsUI.appSwitcher.blocklistPopup.toolTip = "Choose one of the currently visible switcher apps to hide from the SpaceSets app switcher."

    settingsUI.appSwitcher.blocklistAddButton = NSButton(title: "Hide App", target: self, action: #selector(addSelectedSwitcherBlockedApp(_:)))
    settingsUI.appSwitcher.blocklistAddButton.bezelStyle = .rounded
    settingsUI.appSwitcher.blocklistAddButton.toolTip = "Add the selected app to the switcher blocklist."

    let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherBlocklistOptions(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan the apps currently available to the SpaceSets switcher."

    pickerRow.addArrangedSubview(settingsUI.appSwitcher.blocklistPopup)
    pickerRow.addArrangedSubview(settingsUI.appSwitcher.blocklistAddButton)
    pickerRow.addArrangedSubview(refreshButton)
    stack.addArrangedSubview(pickerRow)

    settingsUI.appSwitcher.blocklistStack = NSStackView()
    settingsUI.appSwitcher.blocklistStack.orientation = .vertical
    settingsUI.appSwitcher.blocklistStack.alignment = .leading
    settingsUI.appSwitcher.blocklistStack.spacing = 4
    stack.addArrangedSubview(settingsUI.appSwitcher.blocklistStack)

    return stack
}

func makeSwitcherAssignmentSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7
    stack.translatesAutoresizingMaskIntoConstraints = false

    stack.addArrangedSubview(sectionTitle("Switcher App Collections"))

    let controlsRow = horizontalRow()
    settingsUI.appSwitcher.assignmentToggleAllButton = NSButton(title: "Toggle All", target: self, action: #selector(toggleAllSwitcherAssignmentCollections(_:)))
    settingsUI.appSwitcher.assignmentToggleAllButton.bezelStyle = .rounded
    settingsUI.appSwitcher.assignmentToggleAllButton.toolTip = "Toggle all collection targets for the next app you add. If Every Collection is checked, it takes precedence."

    settingsUI.appSwitcher.assignmentAddHighlightedButton = NSButton(title: "Add Highlighted", target: self, action: #selector(addHighlightedSwitcherAssignmentApps(_:)))
    settingsUI.appSwitcher.assignmentAddHighlightedButton.bezelStyle = .rounded
    settingsUI.appSwitcher.assignmentAddHighlightedButton.toolTip = "Add all highlighted apps to the checked collection targets."

    settingsUI.appSwitcher.assignmentClearHighlightsButton = NSButton(title: "Clear Highlights", target: self, action: #selector(clearHighlightedSwitcherAssignmentApps(_:)))
    settingsUI.appSwitcher.assignmentClearHighlightsButton.bezelStyle = .rounded
    settingsUI.appSwitcher.assignmentClearHighlightsButton.toolTip = "Remove all app highlights in this section."

    let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherAssignmentOptions(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan currently running apps available for switcher collection assignment."

    controlsRow.addArrangedSubview(settingsUI.appSwitcher.assignmentToggleAllButton)
    controlsRow.addArrangedSubview(settingsUI.appSwitcher.assignmentAddHighlightedButton)
    controlsRow.addArrangedSubview(settingsUI.appSwitcher.assignmentClearHighlightsButton)
    controlsRow.addArrangedSubview(refreshButton)
    stack.addArrangedSubview(controlsRow)

    settingsUI.appSwitcher.assignmentCollectionStack = NSStackView()
    settingsUI.appSwitcher.assignmentCollectionStack.orientation = .horizontal
    settingsUI.appSwitcher.assignmentCollectionStack.alignment = .centerY
    settingsUI.appSwitcher.assignmentCollectionStack.spacing = 10
    stack.addArrangedSubview(settingsUI.appSwitcher.assignmentCollectionStack)

    settingsUI.appSwitcher.assignmentCandidateGrid = SwitcherAppGridView()
    settingsUI.appSwitcher.assignmentCandidateGrid.emptyMessage = "No running apps available."
    stack.addArrangedSubview(settingsUI.appSwitcher.assignmentCandidateGrid)
    settingsUI.appSwitcher.assignmentCandidateGrid.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    settingsUI.appSwitcher.assignmentStack = NSStackView()
    settingsUI.appSwitcher.assignmentStack.orientation = .vertical
    settingsUI.appSwitcher.assignmentStack.alignment = .leading
    settingsUI.appSwitcher.assignmentStack.spacing = 12
    stack.addArrangedSubview(settingsUI.appSwitcher.assignmentStack)
    settingsUI.appSwitcher.assignmentStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    return stack
}
}
