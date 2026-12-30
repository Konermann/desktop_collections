import AppKit

/// Says why a link did not open, or asks before it opens. A link that fails silently looks like a
/// broken click.
final class LinkAlertController: NSObject {
    private struct Message {
        let url: URL
        let title: String
        let detail: String
        var openLink: (() -> Void)?
    }

    private static let longestShownLink = 300
    /// Long enough for the second click of a double click, which belongs to a link or to the message before.
    private static let pauseBeforeAnswer: TimeInterval = 0.7

    /// The first one is on the screen, the others wait for its answer.
    private var messages: [Message] = []
    private(set) var alert: NSAlert?

    var isWaitingForUser: Bool {
        !messages.isEmpty
    }

    func report(_ url: URL, _ error: Error) {
        report(url, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
    }

    func report(_ url: URL, _ reason: String) {
        desktopCollectionsDebugLog("link was not opened reason=\(reason)", category: "Links")
        add(Message(url: url, title: "The link could not be opened", detail: reason))
    }

    func ask(_ url: URL, title: String, detail: String, openLink: @escaping () -> Void) {
        desktopCollectionsDebugLog("asked before opening a link", category: "Links")
        add(Message(url: url, title: title, detail: detail, openLink: openLink))
    }

    private func add(_ message: Message) {
        // Someone who clicks a link again has not seen the message for it.
        if messages.contains(where: { $0.url == message.url && $0.title == message.title }) {
            bringToFront()
            return
        }
        messages.append(message)
        if messages.count == 1 {
            show(message)
        }
    }

    /// Does not block the app, so the shortcuts and other links keep working.
    private func show(_ message: Message) {
        let link = message.url.absoluteString
        let alert = NSAlert()
        alert.messageText = message.title
        alert.informativeText = "\(message.detail)\n\n" + (
            link.count > Self.longestShownLink ? "\(link.prefix(Self.longestShownLink))..." : link
        )
        if message.openLink != nil {
            // Return must not open a link that appears while the user is typing.
            addButton("Open", keyEquivalent: "", action: #selector(open(_:)), to: alert)
            addButton("Cancel", keyEquivalent: "\u{1b}", action: #selector(dismiss(_:)), to: alert)
        } else {
            addButton("OK", keyEquivalent: "\r", action: #selector(dismiss(_:)), to: alert)
        }
        addButton("Copy Link", keyEquivalent: "", action: #selector(copyLink(_:)), to: alert)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pauseBeforeAnswer) {
            alert.buttons.forEach { $0.isEnabled = true }
        }
        alert.layout()
        self.alert = alert

        let window = alert.window
        window.level = .floating
        // It stays until the user answers, also if they go to another desktop first.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.center()
        bringToFront()
    }

    private func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        alert?.window.makeKeyAndOrderFront(nil)
    }

    private func addButton(_ title: String, keyEquivalent: String, action: Selector, to alert: NSAlert) {
        let button = alert.addButton(withTitle: title)
        button.keyEquivalent = keyEquivalent
        button.target = self
        button.action = action
        button.isEnabled = false
    }

    @objc private func open(_ sender: Any?) {
        let openLink = messages.first?.openLink
        close()
        openLink?()
    }

    @objc private func copyLink(_ sender: Any?) {
        if let url = messages.first?.url {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
        }
        close()
    }

    @objc private func dismiss(_ sender: Any?) {
        close()
    }

    private func close() {
        alert?.window.orderOut(nil)
        alert = nil
        messages = Array(messages.dropFirst())
        if let next = messages.first {
            show(next)
        } else {
            // This app has no menu bar while the settings are closed, so it still belongs to the app that
            // the user came from.
            NSWorkspace.shared.menuBarOwningApplication?.activate(options: [])
        }
    }
}
