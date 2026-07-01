import Foundation

enum SwitcherModifierAction: Equatable {
    case selectEverywhereRow
    case returnFromEverywhereRow
}

struct SwitcherModifierStateMachine {
    private(set) var wasCommandDown = false
    private(set) var wasOptionDown = false

    mutating func reset(commandDown: Bool, optionDown: Bool) {
        wasCommandDown = commandDown
        wasOptionDown = optionDown
    }

    mutating func reset() {
        reset(commandDown: false, optionDown: false)
    }

    mutating func actions(
        commandDown: Bool,
        optionDown: Bool,
        selectedRowIsEverywhere: Bool
    ) -> [SwitcherModifierAction] {
        var actions: [SwitcherModifierAction] = []

        if commandDown && !wasCommandDown {
            actions.append(.selectEverywhereRow)
        }

        let optionPressed = optionDown && !wasOptionDown
        let commandReleasedWhileOptionHeld = wasCommandDown && !commandDown && optionDown
        if optionPressed || (selectedRowIsEverywhere && commandReleasedWhileOptionHeld) {
            actions.append(.returnFromEverywhereRow)
        }

        wasCommandDown = commandDown
        wasOptionDown = optionDown
        return actions
    }
}
