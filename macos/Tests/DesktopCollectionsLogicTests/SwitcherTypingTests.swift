import AppKit

/// After Option+Tab many people keep holding Option while they type.
func testSwitcherSearchAcceptsLettersWhileOptionIsHeld() throws {
    let controller = testApp.switcherCoordinator.inputSelectionController
    func searchText(_ character: String, typed: String, _ modifiers: NSEvent.ModifierFlags) throws -> String? {
        controller.switcherSearchText(for: try require(
            NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                characters: typed,
                charactersIgnoringModifiers: character,
                isARepeat: false,
                keyCode: 3
            ),
            "the key event should be created"
        ))
    }

    try expect(searchText("f", typed: "f", []) == "f", "a letter should search")
    try expect(searchText("f", typed: "ƒ", .option) == "f", "the letter on the key should search, not its special character")
    try expect(searchText("f", typed: "f", .command) == nil, "Command belongs to Quick Access")
    try expect(searchText("f", typed: "\u{6}", .control) == nil, "Control shortcuts should not search")
}
