import AppKit
import SwiftUI

func testHighlightFollowsThePointerFromRowToRow() throws {
    let pointed = PointedRow()
    func row(_ number: CGFloat) -> PointedRow.Row {
        .init(id: UUID(), frame: CGRect(x: 0, y: number * 40, width: 300, height: 40), color: .accentColor)
    }
    let (first, second) = (row(0), row(1))
    func wait() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
    }

    pointed.enter(first)
    try expect(pointed.highlight.isVisible && !pointed.highlight.slides, "the first highlight should not come from somewhere else")
    pointed.leave(first.id)
    try expect(pointed.row == first, "the highlight should wait for the next row")
    pointed.enter(second)
    // Both orders happen when the pointer crosses the border.
    pointed.leave(first.id)
    wait()
    try expect(pointed.row == second, "the second row should keep the highlight")
    try expect(pointed.highlight.frame == second.frame && pointed.highlight.slides, "the highlight should slide there")

    pointed.leave(second.id)
    pointed.enter(second)
    wait()
    try expect(pointed.row == second, "a row that the pointer has come back to should keep the highlight")
    pointed.move(second.id, to: second.frame.offsetBy(dx: 0, dy: 20))
    try expect(pointed.highlight.frame.minY == 60, "the highlight should go along when the box changes")

    pointed.leave(second.id)
    wait()
    try expect(pointed.row == nil && !pointed.highlight.isVisible, "the highlight should go when the pointer has left the box")
    try expect(pointed.highlight.frame.minY == 60, "it should fade where it was")
}

func testNothingReactsWhileAPageScrolls() throws {
    let pointed = PointedRow()
    let rows = (0..<4).map { PointedRow.Row(id: UUID(), frame: CGRect(x: 0, y: $0 * 40, width: 300, height: 40), color: .accentColor) }
    pointed.enter(rows[0])
    var changes = 0
    let observer = pointed.objectWillChange.sink { changes += 1 }
    defer { observer.cancel() }

    // The page moves on below the pointer.
    for (last, next) in zip(rows, rows.dropFirst()) {
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: nil)
        pointed.leave(last.id)
        pointed.enter(next)
    }
    try expect(Scrolling.shared.isActive && !pointed.highlight.isVisible, "the highlight should be gone")
    try expect(changes == 1, "rows that pass should not cost anything, but there were \(changes) changes")
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    try expect(!Scrolling.shared.isActive && pointed.highlight.isVisible, "afterwards the highlight should come back")
    try expect(pointed.highlight.frame == rows[3].frame && !pointed.highlight.slides, "it should start where the pointer is now")
}
