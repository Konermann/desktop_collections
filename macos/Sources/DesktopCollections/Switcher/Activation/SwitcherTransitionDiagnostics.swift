import Foundation

func switcherTransitionDisplayList(_ displayIDs: Set<String>) -> String {
    displayIDs.isEmpty ? "none" : displayIDs.sorted().joined(separator: ",")
}

func logSwitcherTransitionPlan(_ plan: SwitcherSpaceTransitionPlan, itemName: String) {
    desktopCollectionsDebugLog(
        "one-shot plan app=\(itemName) switch=\(switcherTransitionDisplayList(plan.displayIDsToSwitch)) selected=\(switcherTransitionDisplayList(plan.selectedWindowDisplayIDs)) consumed=\(switcherTransitionDisplayList(plan.movementBudgetConsumedDisplayIDs))",
        category: "SwitcherTransition"
    )
}
