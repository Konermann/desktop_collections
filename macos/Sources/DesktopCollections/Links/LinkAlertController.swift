import AppKit

/// Says why a link did not open, or asks before it opens. A link that fails silently looks like a
/// broken click.
final class LinkAlertController: NSObject {
    private static let longestShownLink = 300

    private(set) var alert: NSAlert?
    private var url: URL?
    private var openLink: (() -> Void)?

    func report(_ url: URL, _ error: Error) {
        report(url, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
    }

    func report(_ url: URL, _ reason: String) {
        desktopCollectionsDebugLog("link was not opened reason=\(reason)", category: "Links")
        show(url, title: "The link could not be opened", detail: reason)
    }

    func ask(_ url: URL, title: String, detail: String, openLink: @escaping () -> Void) {
        desktopCollectionsDebugLog("asked before opening a link", category: "Links")
        show(url, title: title, detail: detail, openLink: openLink)
    }

    /// Does not block the app, so the shortcuts and other links keep working. A new message replaces the last one.
    private func show(_ url: URL, title: String, detail: String, openLink: (() -> Void)? = nil) {
        close()
        self.url = url
        self.openLink = openLink

        let link = url.absoluteString
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "\(detail)\n\n" + (
            link.count > Self.longestShownLink ? "\(link.prefix(Self.longestShownLink))..." : link
        )
        if openLink != nil {
            // Return must not open a link that appears while the user is typing.
            addButton("Open", keyEquivalent: "", action: #selector(open(_:)), to: alert)
            addButton("Cancel", keyEquivalent: "\u{1b}", action: #selector(dismiss(_:)), to: alert)
        } else {
            addButton("OK", keyEquivalent: "\r", action: #selector(dismiss(_:)), to: alert)
        }
        addButton("Copy Link", keyEquivalent: "", action: #selector(copyLink(_:)), to: alert)
        alert.layout()
        self.alert = alert

        let window = alert.window
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace]
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func addButton(_ title: String, keyEquivalent: String, action: Selector, to alert: NSAlert) {
        let button = alert.addButton(withTitle: title)
        button.keyEquivalent = keyEquivalent
        button.target = self
        button.action = action
    }

    @objc private func open(_ sender: Any?) {
        let openLink = openLink
        close()
        openLink?()
    }

    @objc private func copyLink(_ sender: Any?) {
        if let url {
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
        url = nil
        openLink = nil
    }
}
