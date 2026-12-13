import Foundation

func testSwitcherModifiersReturnFromEverywhereRow() throws {
    var stateMachine = SwitcherModifierStateMachine()
    stateMachine.reset(commandDown: false, optionDown: true)

    try expect(
        stateMachine.actions(commandDown: true, optionDown: true, selectedRowIsEverywhere: false) == [.selectEverywhereRow],
        "pressing Command while holding Option should select the Everywhere row"
    )
    try expect(
        stateMachine.actions(commandDown: false, optionDown: true, selectedRowIsEverywhere: true) == [.returnFromEverywhereRow],
        "releasing Command while still holding Option should return to the previous collection row"
    )
}

func testSwitcherModifiersOptionReturnsFromEverywhereRow() throws {
    var stateMachine = SwitcherModifierStateMachine()
    stateMachine.reset(commandDown: false, optionDown: false)

    try expect(
        stateMachine.actions(commandDown: false, optionDown: true, selectedRowIsEverywhere: true) == [.returnFromEverywhereRow],
        "pressing Option on the Everywhere row should return to the previous collection row"
    )
}
