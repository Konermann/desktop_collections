import AppKit
import SwiftUI

func testHighlightFollowsThePointerFromRowToRow() throws {
    let pointed = PointedRow()
    let (first, second) = (UUID(), UUID())
    func wait() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
    }

    pointed.enter(first)
    pointed.leave(first)
    try expect(pointed.row == first, "the highlight should wait for the next row")
    pointed.enter(second)
    // Both orders happen when the pointer crosses the border.
    pointed.leave(first)
    wait()
    try expect(pointed.row == second, "the second row should keep the highlight")

    pointed.leave(second)
    pointed.enter(second)
    wait()
    try expect(pointed.row == second, "a row that the pointer has come back to should keep the highlight")

    pointed.leave(second)
    wait()
    try expect(pointed.row == nil, "the highlight should go when the pointer has left the box")
}

func testLightFollowsThePointer() throws {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .titled, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let content = try require(window.contentView, "the window needs a content view")
    let view = LightView(frame: NSRect(x: 100, y: 100, width: 200, height: 40))
    content.addSubview(view)
    let light = try require(view.layer?.sublayers?.first, "the light should be a layer")
    try expect(light.opacity == 0, "without a pointer there should be no light")

    let field = PointerField.of(window)
    try expect(field === PointerField.of(window), "a window should have one pointer")
    field.move(to: CGPoint(x: 150, y: 110))
    try expect(light.opacity == 1, "the light should be on")
    // The views of the settings count from the top.
    try expect(light.position == CGPoint(x: 50, y: 30), "the light should be at the pointer, not at \(light.position)")

    field.move(to: CGPoint(x: 700, y: 500))
    try expect(light.opacity == 0, "a pointer far away should not light up the box")
    field.move(to: CGPoint(x: 310, y: 120))
    try expect(light.opacity == 1, "the edge should shine before the pointer arrives")
    field.move(to: nil)
    try expect(light.opacity == 0, "the light should go with the pointer")
}
