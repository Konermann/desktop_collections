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
    let pointer = RestingPointer<Int?>(nowhere: nil)
    var told: [Int?] = []
    pointer.tell = { told.append($0) }
    func scroll() {
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: nil)
    }
    func rest() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    }

    pointer.move(to: 1)
    // The page moves on below the pointer.
    for row in 2...4 {
        scroll()
        pointer.move(to: nil)
        pointer.move(to: row)
    }
    try expect(Scrolling.shared.isActive, "the page should scroll")
    try expect(told == [1, nil], "the first row should let go, and those that pass should not cost anything: \(told)")
    rest()
    try expect(!Scrolling.shared.isActive, "the page should rest")
    try expect(told == [1, nil, 4], "the row under the pointer should react now: \(told)")

    scroll()
    pointer.move(to: nil)
    rest()
    try expect(told == [1, nil, 4, nil], "a row should not react after the pointer has left it: \(told)")
}
