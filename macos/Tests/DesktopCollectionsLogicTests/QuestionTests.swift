import SwiftUI

/// Keeps a sheet to itself instead of showing it.
private final class QuietWindow: NSWindow {
    var question: LossesView?
    private var end: ((NSApplication.ModalResponse) -> Void)?

    override func beginSheet(_ sheet: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        question = (sheet.contentViewController as? NSHostingController<LossesView>)?.rootView
        end = completionHandler
    }

    override func endSheet(_ sheet: NSWindow) {
        end?(.stop)
    }

    override func endSheet(_ sheet: NSWindow, returnCode: NSApplication.ModalResponse) {
        end?(returnCode)
    }
}

func testCancelNeverDeletesAnything() throws {
    func answers(to question: Question, choose: Int?) throws -> [Int] {
        let window = QuietWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        var answers: [Int] = []
        question.ask(on: window) { answers.append($0) }
        try require(window.question, "a question about losses should list them").choose(choose)
        return answers
    }
    let two = Question.removeDesktops(of: "Study", appCount: 3, count: 1)
    try expect(try answers(to: .factoryReset, choose: nil).isEmpty, "Cancel is not an answer")
    try expect(try answers(to: .factoryReset, choose: 0) == [0], "the red button is the first answer")
    try expect(try answers(to: two, choose: 1) == [1], "the second answer has its own position")
    try expect(try answers(to: two, choose: nil).isEmpty, "Cancel is not an answer")
}

func testQuestionsNameTheirLosses() throws {
    let all: [Question] = [
        .factoryReset, .resetSettings, .removeLeftOverDesktops(1), .removeLeftOverDesktops(3),
        .remove("Study", appCount: 1, desktopCount: 0), .removeDesktops(of: "Study", appCount: 2, count: 2)
    ]
    try expect(all.allSatisfy { !$0.losses.isEmpty && !$0.keeps.isEmpty }, "everybody should know what goes and what stays")
    try expect(all.filter { $0.word != nil } == [.factoryReset], "only the biggest loss needs a typed word")
    try expect(Question.remove("Study", appCount: 1, desktopCount: 0).losses.count == 1, "desktops only count if they go")
    try expect(Question.addDesktop(displayCount: 1).losses.isEmpty, "a new desktop is no loss")
}
