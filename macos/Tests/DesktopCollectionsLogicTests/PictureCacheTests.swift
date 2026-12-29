import Foundation
import IOSurface

private func picture() throws -> IOSurface {
    try require(IOSurface(properties: [.width: 64, .height: 64, .bytesPerElement: 4]), "macOS should have a little memory")
}

/// What macOS does when it needs the memory.
func takeMemory(of picture: IOSurface) {
    picture.setPurgeable(.purgeableEmpty, oldState: nil)
}

func isResting(_ picture: IOSurface) -> Bool {
    var state: IOSurfacePurgeabilityState = []
    picture.setPurgeable(.purgeableKeepCurrent, oldState: &state)
    return state != []
}

func testTheOldestPicturesGoFirst() throws {
    let size = try picture().allocationSize
    let cache = PictureCache<Int>(limit: size * 4)
    for key in 1...4 {
        cache[key] = try picture()
    }
    try expect((1...4).allSatisfy(cache.contains), "there is room for four")
    _ = cache[1]
    cache[5] = try picture()
    try expect((1...5).filter(cache.contains) == [1, 4, 5], "the ones that nobody has used for the longest time should go")
    cache[5] = try picture()
    try expect((1...5).filter(cache.contains) == [1, 4, 5], "a new picture for the same key needs no more room")
    cache.removeAll()
    try expect(!(1...5).contains(where: cache.contains), "nothing should be left")
}

func testARestingPictureWakesUp() throws {
    let cache = PictureCache<String>(limit: 1 << 20)
    let shown = try picture(), hidden = try picture(), taken = try picture()
    (cache["shown"], cache["hidden"], cache["taken"]) = (shown, hidden, taken)
    cache.rest(except: [ObjectIdentifier(shown)])
    try expect(!isResting(shown), "somebody sees it")
    try expect(isResting(hidden) && isResting(taken), "macOS may take the others")
    try expect(cache.contains("hidden") && isResting(hidden), "looking for it should not wake it up")

    takeMemory(of: taken)
    try expect(cache["hidden"] === hidden && !isResting(hidden), "it is still there, and now it has to stay")
    try expect(cache["taken"] == nil, "an empty picture is of no use")
    try expect(!cache.contains("taken"), "so somebody should draw it again")
    cache["taken"] = taken
    cache.rest(except: [])
    try expect([shown, hidden].allSatisfy(isResting), "it can rest as often as it wants")
}
