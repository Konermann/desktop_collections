import SwiftUI

/// The displays as they stand on the desk, each with the desktop of the collection.
struct DisplayArrangementView: View {
    @ObservedObject var model: DesktopsPageModel

    var body: some View {
        let displays = model.state.displays
        let screens = DisplayArrangement.screens(displays.map(\.frame), in: CGSize(width: 580, height: 210))
        let size = DisplayArrangement.size(of: screens)
        let color = model.shown.map { Color($0.color) } ?? .accentColor
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(displays, screens)), id: \.0.id) { display, screen in
                let isOpen = display.id == model.openDisplayID
                DrawnDisplay(display: display, screen: screen.size, color: color, isOpen: isOpen) {
                    model.openDisplayID = isOpen ? nil : display.id
                }
                .offset(x: screen.minX, y: screen.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// A laptop for the built-in display, a monitor on a foot for the others.
private struct DrawnDisplay: View {
    let display: DesktopsPageModel.Display
    let screen: CGSize
    let color: Color
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 0) {
                screenView
                if display.isBuiltIn {
                    Capsule()
                        .fill(.tertiary)
                        .frame(width: screen.width + 10, height: 5)
                        .padding(.top, 2)
                } else {
                    Rectangle()
                        .fill(.tertiary)
                        .frame(width: 10, height: 5)
                    Capsule()
                        .fill(.tertiary)
                        .frame(width: min(44, screen.width / 2), height: 3)
                }
                Text(display.name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: max(screen.width, 90))
                    .padding(.top, 5)
            }
            .frame(width: screen.width)
        }
        .buttonStyle(GivingWayButtonStyle(turn: 7))
        .help("Choose the desktop of this display")
        .accessibilityLabel("\(display.name), desktop \(display.desktop)")
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    private var screenView: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return VStack(spacing: 1) {
            HStack(spacing: 5) {
                if display.isDesktopMissing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                Text(String(display.desktop))
                    .font(.system(size: 26, weight: .medium, design: .rounded))
            }
            if !display.desktopName.isEmpty {
                Text(display.desktopName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
            }
        }
        .frame(width: screen.width, height: screen.height)
        .background(color.opacity(isOpen ? 0.3 : 0.18), in: shape)
        .overlay(shape.strokeBorder(isOpen ? color : Color.secondary.opacity(0.6), lineWidth: isOpen ? 2 : 1))
        .pointerLight(shape, color: NSColor(color))
    }
}

/// Chooses the desktop of a display and gives both a name.
struct DisplayPanel: View {
    let model: DesktopsPageModel
    let display: DesktopsPageModel.Display
    let collectionName: String

    @State private var showsAllDesktops = false

    var body: some View {
        SettingsBox(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Desktop of \(collectionName) on \(display.name)")
                    .font(.headline)
                FlowLayout(spacing: 6) {
                    ForEach(desktops, id: \.self) { number in
                        Chip(title: String(number), isOn: number == display.desktop) {
                            model.setDesktop(number, displayID: display.id)
                        }
                        .help(help(for: number))
                    }
                    if desktops.count < DesktopShortcuts.desktops.count {
                        Button("More") { showsAllDesktops = true }
                            .buttonStyle(.borderless)
                    }
                }
                if display.isDesktopMissing {
                    Text("This display has no desktop \(display.desktop) right now. Choose another one, or add it in Mission Control.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
                    nameRow("Name of desktop \(display.desktop)", value: display.desktopName, placeholder: "Desktop \(display.desktop)") {
                        model.setDesktopName($0, desktop: display.desktop)
                    }
                    .id(display.desktop)
                    nameRow("Name of the display", value: display.customName, placeholder: display.systemName) {
                        model.setDisplayName($0, displayID: display.id)
                    }
                }
            }
        }
    }

    private var desktops: [Int] {
        guard !showsAllDesktops, !display.existingDesktops.isEmpty else {
            return Array(DesktopShortcuts.desktops)
        }
        return Set(display.existingDesktops + [display.desktop]).sorted()
    }

    private func help(for number: Int) -> String {
        let users = model.collections(using: number, displayID: display.id)
        return users.isEmpty ? "Desktop \(number)" : "\(users.listed) \(users.count == 1 ? "uses" : "use") this desktop too"
    }

    private func nameRow(
        _ title: String,
        value: String,
        placeholder: String,
        save: @escaping (String) -> Void
    ) -> some View {
        GridRow {
            Text(title)
            SavedTextField(title: title, placeholder: placeholder, value: value, save: save)
                .frame(width: 240)
        }
    }
}
