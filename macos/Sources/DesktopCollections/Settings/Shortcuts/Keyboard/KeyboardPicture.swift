import Carbon
import SwiftUI

/// The keyboard of the user. It lights up the keys of a shortcut, and follows the real keys.
struct KeyboardPicture: View {
    private static let edge: CGFloat = 9
    private static let largestWidth: CGFloat = 660
    private static let box = RoundedRectangle(cornerRadius: 14, style: .continuous)

    @ObservedObject var model: KeyboardModel

    var body: some View {
        let looks = model.looks
        GeometryReader { area in
            let unit = (area.size.width - 2 * Self.edge) / KeyboardPlan.width
            ZStack(alignment: .topLeading) {
                ForEach(model.plan.keys) { key in
                    let frame = key.frame(unit: unit, edge: Self.edge)
                    KeyView(code: key.id, text: model.labels[key.id] ?? "", look: looks[key.id] ?? .plain, unit: unit, notch: key.notch * unit)
                        .equatable()
                        .frame(width: frame.width, height: frame.height)
                        .onHover { isPointedAt in
                            if isPointedAt {
                                model.pointedKey = key.id
                            } else if model.pointedKey == key.id {
                                model.pointedKey = nil
                            }
                        }
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
        .background(Color(nsColor: SettingsStyle.boxColor), in: Self.box)
        .pointerLight(Self.box)
        .pointerLight(KeyEdges(keys: model.plan.keys, edge: Self.edge))
        .frame(maxWidth: Self.largestWidth)
        // The list below says the same in words.
        .accessibilityHidden(true)
        .background(KeyWatcher(model: model))
    }

    /// Exact enough: the edge is the same at all sides.
    private static let aspectRatio: CGFloat = {
        let unit = (largestWidth - 2 * edge) / KeyboardPlan.width
        return largestWidth / (KeyboardPlan.height * unit + 2 * edge)
    }()
}

private extension KeyboardPlan.Key {
    func frame(unit: CGFloat, edge: CGFloat) -> CGRect {
        CGRect(
            x: edge + frame.minX * unit, y: edge + frame.minY * unit,
            width: frame.width * unit, height: frame.height * unit
        ).insetBy(dx: 2, dy: frame.height == 0.5 ? 1 : 2)
    }
}

/// The edges of all keys at once. The light of the pointer makes them shine like those of a keyboard with a backlight.
private struct KeyEdges: Shape {
    let keys: [KeyboardPlan.Key]
    let edge: CGFloat

    func path(in area: CGRect) -> Path {
        let unit = (area.width - 2 * edge) / KeyboardPlan.width
        return keys.reduce(into: Path()) { path, key in
            let shape = KeyShape(notch: key.notch * unit, radius: unit * 0.14)
            path.addPath(shape.path(in: key.frame(unit: unit, edge: edge).offsetBy(dx: area.minX, dy: area.minY)))
        }
    }
}

private struct KeyView: View, Equatable {
    let code: UInt16
    let text: String
    let look: KeyboardModel.Look
    let unit: CGFloat
    let notch: CGFloat

    var body: some View {
        let shape = KeyShape(notch: notch, radius: unit * 0.14)
        let isLit = look == .lit || look == .pressed
        shape
            .fill(isLit ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color(nsColor: .controlBackgroundColor)))
            .overlay(shape.fill(Color.accentColor.opacity(look == .used ? 0.2 : 0)))
            .overlay(shape.stroke(look == .used ? Color.accentColor.opacity(0.55) : Color.primary.opacity(isLit ? 0 : 0.14), lineWidth: 1))
            .overlay(alignment: alignment) {
                legend
                    .foregroundStyle(isLit ? Color.white : look == .used ? Color.primary : Color.primary.opacity(0.6))
                    .padding(.horizontal, unit * 0.13)
                    .padding(.vertical, unit * 0.08)
            }
            // The lower edge makes it look like a key. It disappears while the key is down.
            .background(shape.fill(Color.primary.opacity(isLit ? 0.35 : 0.2)).offset(y: look == .pressed ? 0 : 1.5))
            .shadow(color: Color.accentColor.opacity(isLit ? 0.55 : 0), radius: isLit ? 6 : 0)
            .offset(y: look == .pressed ? 1.5 : 0)
            .animation(.easeOut(duration: 0.16), value: look)
            .contentShape(shape)
    }

    @ViewBuilder
    private var legend: some View {
        if let word {
            VStack(alignment: isAtRight ? .leading : .trailing, spacing: unit * 0.1) {
                Text(text).font(.system(size: unit * 0.28))
                Text(word).font(.system(size: unit * 0.2))
            }
            .lineLimit(1)
            .fixedSize()
        } else {
            Text(text)
                .font(.system(size: unit * (isSmall ? 0.22 : 0.32), weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private var word: String? {
        switch code {
        case KeyCode.control: "control"
        case KeyCode.option, KeyCode.rightOption: "option"
        case KeyCode.command, KeyCode.rightCommand: "command"
        default: nil
        }
    }

    private var isAtRight: Bool {
        [KeyCode.rightCommand, KeyCode.rightOption].contains(code)
    }

    private var isSmall: Bool {
        text.count > 1 || [KeyCode.left, KeyCode.right, KeyCode.up, KeyCode.down].contains(code)
    }

    private var alignment: Alignment {
        switch code {
        case KeyCode.tab, KeyCode.capsLock, KeyCode.shift, KeyCode.escape: .leading
        case KeyCode.returnKey, KeyCode.delete, KeyCode.rightShift: .trailing
        default: .center
        }
    }
}

/// A key with round corners. The Return key of an ISO keyboard has a corner more.
private struct KeyShape: Shape {
    let notch: CGFloat
    let radius: CGFloat

    func path(in area: CGRect) -> Path {
        guard notch > 0 else {
            return Path(roundedRect: area, cornerRadius: radius, style: .continuous)
        }
        // The upper part ends where the key at its left ends.
        let step = area.minY + (area.height - 4) / 2
        let points = [
            CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
            CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: area.minX + notch, y: area.maxY),
            CGPoint(x: area.minX + notch, y: step), CGPoint(x: area.minX, y: step)
        ]
        var path = Path()
        path.move(to: CGPoint(x: area.midX, y: area.minY))
        for index in 1...points.count {
            path.addArc(tangent1End: points[index % points.count], tangent2End: points[(index + 1) % points.count], radius: radius)
        }
        path.closeSubpath()
        return path
    }
}

/// Follows the real keys as long as the picture is in a window that has the keyboard.
private struct KeyWatcher: NSViewRepresentable {
    let model: KeyboardModel

    func makeNSView(context: Context) -> WatcherView {
        WatcherView(model: model)
    }

    func updateNSView(_ view: WatcherView, context: Context) {}

    final class WatcherView: NSView {
        private let model: KeyboardModel
        private var monitor: Any?

        init(model: KeyboardModel) {
            self.model = model
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else {
                return
            }
            updateLabels()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
                if let self, event.window === self.window, self.window?.attachedSheet == nil {
                    self.model.follow(event)
                }
                return event
            }
            NotificationCenter.default.addObserver(self, selector: #selector(forget), name: NSWindow.didResignKeyNotification, object: window)
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(updateLabels), name: Self.layoutChanged, object: nil, suspensionBehavior: .coalesce
            )
        }

        private static let layoutChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)

        @objc private func forget() {
            model.forgetKeys()
        }

        @objc private func updateLabels() {
            model.setLabels(.current())
        }

        private func stop() {
            monitor.map(NSEvent.removeMonitor)
            monitor = nil
            NotificationCenter.default.removeObserver(self)
            DistributedNotificationCenter.default().removeObserver(self)
            model.forgetKeys()
        }

        deinit {
            monitor.map(NSEvent.removeMonitor)
            DistributedNotificationCenter.default().removeObserver(self)
        }
    }
}
