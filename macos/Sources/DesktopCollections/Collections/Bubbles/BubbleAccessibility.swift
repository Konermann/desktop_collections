import AppKit

/// Reads out the bubbles as groups with their apps.
enum BubbleAccessibility {
    static func elements(for content: BubbleContent, in view: BubblesView) -> [NSAccessibilityElement] {
        content.bubbles.map { bubble in
            let group = Element(.bubble(bubble.id), label(of: bubble), .group, parent: view, in: view)
            var children = [Element(.title(bubble.id), "Show \(bubble.name) in the switcher", .button, parent: group, in: view)]
            children += content.apps(in: bubble.id).map { app in
                let others = content.bubbles.filter { app.bubbles.contains($0.id) && $0.id != bubble.id }.map(\.name)
                let label = others.isEmpty ? app.app.name : "\(app.app.name), also in \(others.listed)"
                return Element(.app(app.id), label, .button, parent: group, in: view)
            }
            if bubble.id != .unsorted {
                children.append(Element(.addButton(bubble.id), "Add an app to \(bubble.name)", .button, parent: group, in: view))
            }
            group.setAccessibilityChildren(children)
            return group
        }
    }

    private static func label(of bubble: BubbleContent.Bubble) -> String {
        [bubble.name, bubble.note, bubble.isVisible ? "you are here" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    private final class Element: NSAccessibilityElement {
        private let element: BubbleScene.Element
        private weak var view: BubblesView?

        init(_ element: BubbleScene.Element, _ label: String, _ role: NSAccessibility.Role, parent: Any, in view: BubblesView) {
            self.element = element
            self.view = view
            super.init()
            setAccessibilityLabel(label)
            setAccessibilityRole(role)
            setAccessibilityParent(parent)
            if case .title(let id) = element {
                let ways: [(String, SIMD2<Double>)] = [("left", [-1, 0]), ("right", [1, 0]), ("up", [0, -1]), ("down", [0, 1])]
                setAccessibilityCustomActions(ways.map { name, direction in
                    NSAccessibilityCustomAction(name: "Move \(name)") { [weak view] in
                        view?.nudge(id, toward: direction) ?? false
                    }
                })
            }
        }

        override func accessibilityFrame() -> NSRect {
            guard let view, let frame = view.frame(of: element) else {
                return .zero
            }
            return NSAccessibility.screenRect(fromView: view, rect: frame)
        }

        override func accessibilityPerformPress() -> Bool {
            view?.activate(element)
            return view != nil
        }

        override func accessibilityPerformShowMenu() -> Bool {
            view?.showMenu(of: element)
            return view != nil
        }
    }
}
