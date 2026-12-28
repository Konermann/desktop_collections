import AppKit
import Combine
import SwiftUI

enum SettingsWindowMetrics {
    static let preferredContentSize = NSSize(width: 1060, height: 800)
    static let minimumContentSize = NSSize(width: 840, height: 560)
    static let sidebarWidth: CGFloat = 200
}

/// The selected page and the message at the bottom of the window.
final class SettingsWindowModel: ObservableObject {
    @Published private(set) var selectedTab: SettingsTab = .collections
    @Published private(set) var statusMessage = ""
    @Published private(set) var statusIsError = false

    var onSelectionChanged: ((SettingsTab) -> Void)?
    private var clearing: DispatchWorkItem?

    func selectTab(_ tab: SettingsTab) {
        guard selectedTab != tab else {
            return
        }
        selectedTab = tab
        onSelectionChanged?(tab)
    }

    /// Problems stay until somebody closes them, everything else only as long as it takes to read.
    func setStatus(_ message: String, isError: Bool) {
        clearing?.cancel()
        statusMessage = message
        statusIsError = isError
        guard !message.isEmpty, !isError else {
            return
        }
        let clearing = DispatchWorkItem { [weak self] in
            self?.statusMessage = ""
        }
        self.clearing = clearing
        DispatchQueue.main.asyncAfter(deadline: .now() + 4 + Double(message.count) / 15, execute: clearing)
    }

    func closeStatus() {
        setStatus("", isError: false)
    }
}

/// The pages on the left and the selected one on the right.
final class SettingsSplitViewController: NSSplitViewController {
    init(model: SettingsWindowModel, detail: SettingsDetailController) {
        super.init(nibName: nil, bundle: nil)
        let list = NSHostingController(rootView: SettingsSidebar(model: model))
        list.sizingOptions = []
        let sidebar = NSSplitViewItem(sidebarWithViewController: list)
        sidebar.canCollapse = false
        sidebar.minimumThickness = SettingsWindowMetrics.sidebarWidth
        sidebar.maximumThickness = SettingsWindowMetrics.sidebarWidth
        addSplitViewItem(sidebar)
        addSplitViewItem(NSSplitViewItem(viewController: detail))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct SettingsSidebar: View {
    @ObservedObject var model: SettingsWindowModel

    var body: some View {
        List(selection: selection) {
            ForEach(SettingsTabGroup.allCases, id: \.self) { group in
                Section {
                    ForEach(group.tabs, id: \.self) { tab in
                        SettingsSidebarRow(tab: tab)
                    }
                } header: {
                    if let title = group.title {
                        Text(title)
                    }
                }
                .collapsible(false)
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel("Pages")
    }

    private var selection: Binding<SettingsTab?> {
        Binding(
            get: { model.selectedTab },
            set: { tab in
                // The list sets it while it updates, and the pages must not change before that is over.
                DispatchQueue.main.async {
                    if let tab {
                        model.selectTab(tab)
                    }
                }
            }
        )
    }
}

private struct SettingsSidebarRow: View {
    let tab: SettingsTab
    @State private var isPointedAt = false

    var body: some View {
        Label(tab.title, systemImage: tab.symbolName)
            .frame(maxWidth: .infinity, alignment: .leading)
            .leaning(3, 1)
            .background(
                // As large as the background of the selected page.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.accentColor.opacity(isPointedAt ? 0.12 : 0))
                    .padding(EdgeInsets(top: -8, leading: -6.5, bottom: -8, trailing: -6))
            )
            .onHover { isPointedAt = $0 }
            .animation(.easeOut(duration: 0.14), value: isPointedAt)
            .help(tab.helpText)
    }
}

final class SettingsDetailController: NSViewController {
    private let model: SettingsWindowModel
    private let setup: MissingSetup
    private let pageArea = NSView()
    private var statusObservers: Set<AnyCancellable> = []
    private weak var page: NSView?
    private var shownTab: SettingsTab?

    init(model: SettingsWindowModel, setup: MissingSetup) {
        self.model = model
        self.setup = setup
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let status = NSHostingView(rootView: SettingsStatus(model: model))
        let missing = NSHostingView(rootView: MissingSetupView(setup: setup))
        missing.sizingOptions = [.intrinsicContentSize]
        view = NSView()
        for subview in [missing, pageArea, status] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let statusWidth = status.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor)
        NSLayoutConstraint.activate([
            pageArea.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pageArea.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            missing.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            missing.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            missing.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            pageArea.topAnchor.constraint(equalTo: missing.bottomAnchor),
            pageArea.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            status.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusWidth,
            status.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16)
        ])
        model.$statusMessage.sink { [weak status] message in
            if let status, status.isHidden, !message.isEmpty {
                Self.glide(status, from: -14)
            }
            status?.isHidden = message.isEmpty
        }.store(in: &statusObservers)
        model.$selectedTab.sink { [weak statusWidth] tab in
            // The page Collections has a button at each side.
            let button: CGFloat = tab == .collections ? 140 : 0
            statusWidth?.constant = -2 * (SettingsStyle.pageInset + button)
        }.store(in: &statusObservers)
    }

    func show(_ newPage: NSView, of tab: SettingsTab) {
        _ = view
        let isBelow = shownTab.map { $0.position < tab.position } ?? true
        shownTab = tab
        guard newPage !== page else {
            return
        }
        if page != nil {
            // A page further down in the list comes from below.
            Self.glide(newPage, from: isBelow ? -14 : 14)
        }
        page?.removeFromSuperview()
        page = newPage
        newPage.translatesAutoresizingMaskIntoConstraints = false
        pageArea.addSubview(newPage)
        NSLayoutConstraint.activate([
            newPage.leadingAnchor.constraint(equalTo: pageArea.leadingAnchor),
            newPage.trailingAnchor.constraint(equalTo: pageArea.trailingAnchor),
            newPage.topAnchor.constraint(equalTo: pageArea.topAnchor),
            newPage.bottomAnchor.constraint(equalTo: pageArea.bottomAnchor)
        ])
    }

    /// Lets a view appear from a place a bit above or below, where negative numbers are below.
    private static func glide(_ view: NSView, from distance: Double) {
        view.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.duration = 0.18
        view.layer?.add(fade, forKey: "fade")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            return
        }
        let glide = CASpringAnimation(keyPath: "transform.translation.y")
        glide.fromValue = distance
        glide.toValue = 0
        glide.stiffness = 220
        glide.damping = 22
        glide.duration = glide.settlingDuration
        view.layer?.add(glide, forKey: "glide")
    }
}

private extension SettingsTab {
    var position: Int {
        SettingsTabGroup.allCases.flatMap(\.tabs).firstIndex(of: self) ?? 0
    }
}

/// The last message, above the page.
private struct SettingsStatus: View {
    @ObservedObject var model: SettingsWindowModel

    var body: some View {
        HStack(spacing: 10) {
            Label {
                Text(model.statusMessage)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: model.statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(model.statusIsError ? Color.red : Color.green)
            }
            .accessibilityElement(children: .combine)
            if model.statusIsError {
                Button(action: model.closeStatus) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.plain)
                .help("Close")
                .accessibilityLabel("Close")
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.quaternary))
    }
}
