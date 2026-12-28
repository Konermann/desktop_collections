import SwiftUI

/// A question that needs an answer before anything happens.
struct Question: Equatable {
    var title: String
    var text = ""
    /// What goes for good. The answers of such a question are red, and Return alone chooses none of them.
    var losses: [String] = []
    /// What stays, so that nobody has to fear for it.
    var keeps: [String] = []
    /// What somebody has to type first. Only for the biggest losses.
    var word: String?
    /// The first one is the usual one.
    var answers: [String]
    /// Whether the question also has the answer "Cancel".
    var canCancel = true

    /// Calls `answer` with the position of the chosen answer, but not after "Cancel".
    /// Without a window nobody could answer, so nothing happens.
    func ask(on window: NSWindow?, answer: @escaping (Int) -> Void) {
        guard let window else {
            return
        }
        if losses.isEmpty {
            showAlert(on: window, answer: answer)
        } else {
            showList(on: window, answer: answer)
        }
    }

    private func showAlert(on window: NSWindow, answer: @escaping (Int) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        (answers + (canCancel ? ["Cancel"] : [])).forEach { alert.addButton(withTitle: $0) }
        alert.beginSheetModal(for: window) { response in
            let chosen = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if answers.indices.contains(chosen) {
                answer(chosen)
            }
        }
    }

    private func showList(on window: NSWindow, answer: @escaping (Int) -> Void) {
        let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false
        // Not the return code of the sheet, because macOS uses 0 for Cancel.
        var chosen: Int?
        let content = NSHostingController(rootView: LossesView(question: self) { [unowned window, unowned sheet] position in
            chosen = position
            window.endSheet(sheet)
        })
        sheet.contentViewController = content
        sheet.setContentSize(content.view.fittingSize)
        window.beginSheet(sheet) { _ in
            chosen.map(answer)
        }
    }
}

/// Says exactly what goes and what stays.
struct LossesView: View {
    private static let width: CGFloat = 340

    let question: Question
    /// Without a position nothing happens.
    let choose: (Int?) -> Void
    @State private var typed = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(question.title)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(question.losses, id: \.self) { line($0, "xmark.circle.fill", DangerColor.text, "Goes") }
                ForEach(question.keeps, id: \.self) { line($0, "checkmark.circle.fill", .systemGreen, "Stays") }
            }
            if !question.text.isEmpty {
                Text(question.text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let word = question.word {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Type **\(word)** to confirm.")
                    TextField("Type \(word) to confirm", text: $typed, prompt: Text(word))
                        .textFieldStyle(.roundedBorder)
                        .focused($isTyping)
                        .onSubmit {
                            if isUnlocked {
                                choose(0)
                            }
                        }
                        .onAppear { isTyping = true }
                }
            }
            answers
        }
        .padding(20)
        .frame(width: Self.width)
    }

    private var isUnlocked: Bool {
        question.word.map { $0 == typed.trimmingCharacters(in: .whitespaces).lowercased() } ?? true
    }

    private func line(_ text: String, _ symbol: String, _ color: NSColor, _ meaning: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(Color(nsColor: color))
                .accessibilityLabel(meaning)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Two answers fit next to each other, with the red one at the right.
    @ViewBuilder
    private var answers: some View {
        if question.answers.count == 1 {
            HStack(spacing: 10) {
                cancel
                answer(0)
            }
        } else {
            VStack(spacing: 8) {
                ForEach(question.answers.indices, id: \.self, content: answer)
                cancel
            }
        }
    }

    private func answer(_ index: Int) -> some View {
        Button(question.answers[index]) { choose(index) }
            .buttonStyle(AnswerButtonStyle(isDangerous: true))
            .disabled(!isUnlocked)
    }

    private var cancel: some View {
        Button("Cancel") { choose(nil) }
            .buttonStyle(AnswerButtonStyle(isDangerous: false))
            .keyboardShortcut(.cancelAction)
    }
}
