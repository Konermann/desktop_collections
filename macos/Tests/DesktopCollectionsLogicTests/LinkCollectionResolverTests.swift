import Foundation

func testLinksBelongToTheVisibleCollection() throws {
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1, "right": 4])
    let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2, "right": 5])
    let reading = DesktopConfiguration(id: UUID(), name: "Reading", assignments: ["left": 2, "right": 6])
    let collections = [work, study, reading]

    func collection(
        selected: DesktopConfiguration?,
        visible: [String: Int],
        focused: String? = "left"
    ) -> String? {
        LinkCollectionResolver.collection(
            in: collections,
            selectedID: selected?.id,
            visibleDesktops: visible,
            focusedDisplayID: focused
        )?.name
    }

    try expect(collection(selected: work, visible: ["left": 1, "right": 4]) == "Work", "nothing has changed")
    try expect(collection(selected: work, visible: ["left": 2, "right": 5]) == "Study", "the user swiped to Study")
    try expect(collection(selected: work, visible: ["left": 2, "right": 6]) == "Reading", "the other display decides a tie")
    try expect(collection(selected: reading, visible: ["left": 2, "right": 5]) == "Reading", "a match that is selected wins")
    try expect(
        collection(selected: work, visible: ["left": 2, "right": 4], focused: "right") == "Work",
        "only the display with the focus counts"
    )
    try expect(collection(selected: work, visible: ["left": 9, "right": 9]) == "Work", "a desktop without a collection")
    try expect(collection(selected: work, visible: [:]) == "Work", "macOS did not say what is visible")
    try expect(collection(selected: work, visible: ["left": 2], focused: nil) == "Work", "no display has the focus")
    try expect(collection(selected: nil, visible: ["left": 1]) == "Work", "nothing is selected yet")
    try expect(collection(selected: nil, visible: ["left": 9]) == nil, "nothing to go by")
}

func testAnotherCollectionOnTheScreenIsNoticed() throws {
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1, "right": 4])
    let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2, "right": 5])
    let calls = DesktopConfiguration(id: UUID(), name: "Calls", assignments: ["left": 3, "right": 4])

    func showsOther(_ visible: [String: Int]) -> Bool {
        LinkCollectionResolver.showsOtherCollection(than: work, in: [work, study, calls], visibleDesktops: visible)
    }
    try expect(!showsOther(["left": 1, "right": 4]), "a desktop that belongs to two collections belongs to this one, too")
    try expect(showsOther(["left": 1, "right": 5]), "the second display shows Study")
    try expect(showsOther(["left": 2, "right": 5]), "both displays show Study")
    try expect(!showsOther(["left": 9, "right": 4]), "desktop 9 belongs to no collection")
    try expect(!showsOther(["new": 1]), "a display without a desktop in any collection")
    try expect(!showsOther([:]), "macOS did not say what is visible")
}
