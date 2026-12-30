import AppKit

/// The buttons below the bubbles. Both also take an app that somebody drops on them.
final class BubbleBar: NSObject {
    /// Between the buttons and the lower edge.
    private static let margin = 16.0

    private let model: CollectionsPageModel
    let newButton = NSButton()
    let hiddenButton = NSButton()

    init(model: CollectionsPageModel) {
        self.model = model
        super.init()
        for button in [newButton, hiddenButton] {
            button.bezelStyle = .rounded
            button.imagePosition = .imageLeading
            button.target = self
        }
        newButton.title = "New Collection"
        newButton.setSpokenName(newButton.title)
        newButton.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        newButton.action = #selector(addCollection)
        newButton.toolTip = "Adds a collection. You can also drop an app here."
        hiddenButton.setButtonType(.pushOnPushOff)
        hiddenButton.action = #selector(toggleHidden)
        hiddenButton.toolTip = "Shows the hidden apps. Drop an app here to hide it."
    }

    func update() {
        hiddenButton.title = model.hiddenCount == 0 ? "Hidden" : "Hidden: \(model.hiddenCount)"
        hiddenButton.setSpokenName(hiddenButton.title)
        hiddenButton.image = NSImage(systemSymbolName: model.showsHidden ? "eye" : "eye.slash", accessibilityDescription: nil)
        hiddenButton.state = model.showsHidden ? .on : .off
    }

    func layout(in bounds: CGRect) {
        newButton.sizeToFit()
        hiddenButton.sizeToFit()
        let y = bounds.maxY - Self.margin - newButton.frame.height
        newButton.setFrameOrigin(NSPoint(x: SettingsStyle.pageInset, y: y))
        hiddenButton.setFrameOrigin(NSPoint(x: bounds.maxX - SettingsStyle.pageInset - hiddenButton.frame.width, y: y))
    }

    /// The button that would take a dragged app.
    func target(at point: CGPoint) -> BubbleTarget? {
        if newButton.frame.insetBy(dx: -8, dy: -8).contains(point) {
            return .newCollection
        }
        return hiddenButton.frame.insetBy(dx: -8, dy: -8).contains(point) ? .bubbles([.hidden]) : nil
    }

    func highlight(_ target: BubbleTarget?) {
        newButton.highlight(target == .newCollection)
        hiddenButton.highlight(target == .bubbles([.hidden]) && !model.showsHidden)
    }

    /// New collections come out of their button, and hidden apps go into theirs.
    func origin(of part: BubblePart, newCollection: BubbleID?) -> CGPoint? {
        switch part {
        case .home(let id), .title(let id), .addButton(let id):
            id == .hidden ? middle(of: hiddenButton) : id == newCollection ? middle(of: newButton) : nil
        case .app(let id):
            model.appSettings.isHidden(id) ? middle(of: hiddenButton) : nil
        case .branch:
            nil
        }
    }

    private func middle(of button: NSButton) -> CGPoint {
        CGPoint(x: button.frame.midX, y: button.frame.midY)
    }

    @objc private func addCollection() {
        model.add()
    }

    @objc private func toggleHidden() {
        model.toggleHidden()
    }
}
