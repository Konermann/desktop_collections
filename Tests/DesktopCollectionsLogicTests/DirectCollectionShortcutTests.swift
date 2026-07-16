import Foundation

func testDirectCollectionShortcutNumbers() throws {
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 18, collectionCount: 10) == 0,
        "Control+Option+1 should select Collection 1"
    )
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 25, collectionCount: 10) == 8,
        "Control+Option+9 should select Collection 9"
    )
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 29, collectionCount: 10) == 9,
        "Control+Option+0 should select Collection 10"
    )
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 20, collectionCount: 2) == nil,
        "shortcuts without a matching collection should remain available to macOS"
    )
    try expect(
        DirectCollectionShortcutPolicy.action(
            keyCode: 18,
            collectionCount: 3,
            hasRequiredModifiers: true,
            isSyntheticDesktopSwitch: false,
            isKeyDown: true,
            isRepeat: false
        ) == .activate(0),
        "a physical Control+Option+1 key-down should activate Collection 1"
    )
    try expect(
        DirectCollectionShortcutPolicy.action(
            keyCode: 18,
            collectionCount: 3,
            hasRequiredModifiers: true,
            isSyntheticDesktopSwitch: true,
            isKeyDown: true,
            isRepeat: false
        ) == .passThrough,
        "a tagged Desktop 11 event must pass through to Mission Control"
    )
    try expect(
        DirectCollectionShortcutPolicy.action(
            keyCode: 18,
            collectionCount: 3,
            hasRequiredModifiers: true,
            isSyntheticDesktopSwitch: false,
            isKeyDown: false,
            isRepeat: false
        ) == .consume,
        "the matching physical key-up should not leak to Mission Control"
    )
}
