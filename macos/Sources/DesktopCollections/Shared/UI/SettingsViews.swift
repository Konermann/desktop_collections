import SwiftUI

/// The look that all pages of the settings share.
enum SettingsStyle {
    static let pageInset: CGFloat = 24
    static let sectionSpacing: CGFloat = 26
    static let boxRadius: CGFloat = 10

    /// A soft area behind options that belong together.
    static let boxColor = NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(white: 1, alpha: 0.055)
            : NSColor(white: 0, alpha: 0.04)
    }
}

// MARK: - Page

/// A page that scrolls.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsStyle.sectionSpacing) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(SettingsStyle.pageInset)
        }
    }
}

struct SettingsSection<Accessory: View, Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                accessory
            }
            if let note {
                SectionNote(text: note)
            }
            content
        }
    }
}

extension SettingsSection where Accessory == EmptyView {
    init(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, note: note, accessory: { EmptyView() }, content: content)
    }
}

/// The line below the title of a section.
struct SectionNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, -6)
    }
}

/// Holds rows, or the options of the picture above it.
struct SettingsBox<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SettingsStyle.boxRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rowGroup()
        .background(Color(nsColor: SettingsStyle.boxColor), in: shape)
    }
}

/// A name on the left and its control on the right.
struct SettingsRow<Control: View>: View {
    let title: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .leaning(1, 0)
        .rowHighlight()
    }
}

/// An option that is on or off.
struct SettingsSwitch: View {
    let title: String
    let isOn: Bool
    let change: (Bool) -> Void

    var body: some View {
        SettingsRow(title: title) {
            Toggle(title, isOn: Binding(get: { isOn }, set: change))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

struct SettingsDivider: View {
    var body: some View {
        Divider().padding(.horizontal, 14)
    }
}

// MARK: - Help

private struct ShowHelpKey: EnvironmentKey {
    static let defaultValue: (String, Bool) -> Void = { _, _ in }
}

extension EnvironmentValues {
    /// Called when the pointer or the keyboard comes to an option, and when it leaves again.
    fileprivate var showHelp: (String, Bool) -> Void {
        get { self[ShowHelpKey.self] }
        set { self[ShowHelpKey.self] = newValue }
    }
}

/// Explains the option under the pointer in a line below its content.
struct HelpArea<Content: View>: View {
    let standard: String
    @ViewBuilder var content: Content
    @State private var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content.environment(\.showHelp) { text, isPointedAt in
                if isPointedAt {
                    help = text
                } else if help == text {
                    help = nil
                }
            }
            Text(help ?? standard)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// Reports whether the pointer or the keyboard is on a view.
private struct PointingObserver: ViewModifier {
    let action: (Bool) -> Void
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onHover(perform: action)
            .onChange(of: isFocused, perform: action)
    }
}

private struct OptionHelp: ViewModifier {
    let text: String
    @Environment(\.showHelp) private var showHelp

    func body(content: Content) -> some View {
        content
            .onPointing { showHelp(text, $0) }
            .accessibilityHint(text)
    }
}

extension View {
    func onPointing(_ action: @escaping (Bool) -> Void) -> some View {
        modifier(PointingObserver(action: action))
    }

    /// Explains an option while the pointer or the keyboard is on it. Needs a `HelpArea` around it.
    func optionHelp(_ text: String) -> some View {
        modifier(OptionHelp(text: text))
    }
}

// MARK: - Controls

/// Something that is on or off, next to others of its kind.
struct Chip: View {
    let title: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Text(title)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .background(isOn ? Color.accentColor : Color.primary.opacity(0.07), in: Capsule())
                .lighterUnderPointer(Capsule(), color: isOn ? .white : .accentColor)
        }
        .buttonStyle(.givingWay)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Three dots that open a menu with things that people rarely need.
struct MoreMenu<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        Menu {
            content
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Puts views next to each other and continues in the next line when there is no more space.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(of: subviews, width: proposal.width ?? .infinity)
        return CGSize(
            width: lines.map(\.width).max() ?? 0,
            height: lines.map(\.height).reduce(0, +) + spacing * CGFloat(max(lines.count - 1, 0))
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(of: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in line.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (line.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += line.height + spacing
        }
    }

    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(of subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if var line = lines.last, line.width + spacing + size.width <= width {
                line.indices.append(index)
                line.width += spacing + size.width
                line.height = max(line.height, size.height)
                lines[lines.count - 1] = line
            } else {
                lines.append(Line(indices: [index], width: size.width, height: size.height))
            }
        }
        return lines
    }
}
