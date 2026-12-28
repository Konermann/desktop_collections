import AppKit
import SwiftUI

/// The options of an app, the list of all apps, and the text field for the name of a collection.
final class BubblePopovers: NSObject, NSPopoverDelegate {
    private enum Content: Equatable {
        case app(String)
        case addingTo(BubbleID)
    }

    private unowned let view: BubblesView
    private let model: CollectionsPageModel
    private var popover: NSPopover?
    private var shown: Content?
    /// Stands in the place of a name until somebody leaves it.
    private var nameField: (view: NSView, id: UUID, isDone: Bool)?
    /// The click that closed the popover should not open it again.
    private var closing: (content: Content, event: NSEvent?)?

    init(view: BubblesView, model: CollectionsPageModel) {
        self.view = view
        self.model = model
    }

    func update() {
        updateNameField()
        let wanted = model.openAppID.map(Content.app) ?? model.addingID.map(Content.addingTo)
        guard wanted != shown else {
            follow()
            return
        }
        let previous = popover
        popover = nil
        shown = nil
        previous?.close()
        guard let wanted, view.window?.isVisible == true, let anchor = anchor(of: wanted) else {
            return
        }
        shown = wanted
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = controller(for: wanted)
        self.popover = popover
        popover.show(relativeTo: anchor, of: view, preferredEdge: .maxY)
    }

    /// Keeps the arrow at the app while it moves to another bubble.
    func follow() {
        if let popover, let shown, let anchor = anchor(of: shown), popover.positioningRect != anchor {
            popover.positioningRect = anchor
        }
        if let nameField, let title = view.frame(of: .title(.collection(nameField.id))) {
            nameField.view.frame = CGRect(x: title.midX - 75, y: title.minY - 3, width: 150, height: 24)
        }
    }

    /// Whether this click has just closed the options of the app.
    func hasJustClosed(_ element: BubbleScene.Element, with event: NSEvent?) -> Bool {
        guard let closing, let event, closing.event?.timestamp == event.timestamp else {
            return false
        }
        switch element {
        case .app(let id): return closing.content == .app(id)
        case .addButton(let id): return closing.content == .addingTo(id)
        default: return false
        }
    }

    private func anchor(of content: Content) -> CGRect? {
        switch content {
        case .app(let id): view.iconFrame(of: .app(id))
        case .addingTo(let id): view.iconFrame(of: .addButton(id))
        }
    }

    private func controller(for content: Content) -> NSViewController {
        switch content {
        case .app:
            return hosting(AppPopover(model: model))
        case .addingTo(let id):
            return hosting(AddAppsList(
                controller: model.appSettings,
                isAdded: { app in id.place.map(app.places.contains) ?? false },
                toggle: { [model] in model.toggle($0, in: id) },
                ownPlace: id.place
            ))
        }
    }

    private func hosting(_ content: some View) -> NSViewController {
        let controller = NSHostingController(rootView: content.buttonStyle(.lively))
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    func popoverWillClose(_ notification: Notification) {
        guard notification.object as? NSPopover === popover, let shown else {
            return
        }
        closing = (shown, NSApp.currentEvent)
        popover = nil
        self.shown = nil
        switch shown {
        case .app: model.openAppID = nil
        case .addingTo: model.addingID = nil
        }
        // An app without a place stays visible only while its options are open.
        model.refresh()
    }

    /// When the page goes away.
    func close() {
        popover?.close()
    }

    // MARK: Name

    private func updateNameField() {
        if let nameField, nameField.isDone || nameField.id != model.renamedID {
            self.nameField = nil
            let window = view.window, focused = window?.firstResponder as? NSView
            nameField.view.removeFromSuperview()
            if focused?.isDescendant(of: nameField.view) ?? (window?.firstResponder === window) {
                // Whoever works with the keyboard goes on where they were.
                window?.makeFirstResponder(view)
            }
        }
        guard nameField == nil, let id = model.renamedID, let bubble = model.content[.collection(id)] else {
            return
        }
        let field = NSHostingView(rootView: SavedTextField(
            title: "Name of the collection",
            placeholder: "Name",
            value: bubble.name,
            save: { [model] in model.rename(id, to: $0) },
            endEditing: { [weak self, model] in
                if model.renamedID == id {
                    model.renamedID = nil
                }
                // Somebody may want to change the same name again before the page knows about this.
                if self?.nameField?.id == id {
                    self?.nameField?.isDone = true
                }
            }
        ))
        field.sizingOptions = []
        view.addSubview(field)
        nameField = (field, id, false)
        follow()
    }
}
