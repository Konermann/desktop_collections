import AppKit
import SwiftUI

final class SettingsWindowModel: ObservableObject {
    @Published var selectedTab: SettingsTab = .collections
    @Published var statusMessage = ""
    @Published var statusIsError = false

    var onSelectionChanged: ((SettingsTab) -> Void)?

    func selectTab(_ tab: SettingsTab) {
        guard selectedTab != tab else {
            return
        }

        selectedTab = tab
        onSelectionChanged?(tab)
    }

    func setStatus(_ message: String, isError: Bool) {
        statusMessage = message
        statusIsError = isError
    }
}

final class SpaceSetsSettingsWindowController {
    let model = SettingsWindowModel()
    private let tabBridge = SettingsTabAppKitBridge()
    private(set) var selectedTab: SettingsTab = .collections
    var onSelectionChanged: ((SettingsTab) -> Void)?

    var contentViews: [SettingsTab: NSView] {
        tabBridge.contentViews
    }

    init() {
        model.onSelectionChanged = { [weak self] tab in
            self?.selectedTab = tab
            self?.onSelectionChanged?(tab)
        }
    }

    func reset(to tab: SettingsTab) {
        selectedTab = tab
        model.selectedTab = tab
        tabBridge.reset()
    }

    func contentView(for tab: SettingsTab, build: () -> NSView) -> NSView {
        tabBridge.contentView(for: tab, build: build)
    }
}

final class SettingsTabAppKitBridge {
    private var owners: [SettingsTab: SettingsTabAppKitContentOwner] = [:]

    var contentViews: [SettingsTab: NSView] {
        owners.reduce(into: [SettingsTab: NSView]()) { result, entry in
            if let view = entry.value.view {
                result[entry.key] = view
            }
        }
    }

    func reset() {
        owners.removeAll()
    }

    func contentView(for tab: SettingsTab, build: () -> NSView) -> NSView {
        let owner = owners[tab] ?? SettingsTabAppKitContentOwner(tab: tab)
        owners[tab] = owner
        return owner.contentView(build: build)
    }
}

final class SettingsTabAppKitContentOwner {
    let tab: SettingsTab
    private(set) var view: NSView?

    init(tab: SettingsTab) {
        self.tab = tab
    }

    func contentView(build: () -> NSView) -> NSView {
        if let view {
            return view
        }

        let view = build()
        view.autoresizingMask = [.width, .height]
        self.view = view
        return view
    }
}

protocol SettingsTabContentProvider: AnyObject {
    func settingsContentView(for tab: SettingsTab) -> NSView
}

struct SpaceSetsSettingsRootView: View {
    @ObservedObject var model: SettingsWindowModel
    let contentProvider: SettingsTabContentProvider

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Settings Section", selection: selectedTabBinding) {
                ForEach(SettingsTab.allCases, id: \.self) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            SettingsTabContentHost(
                tab: model.selectedTab,
                contentProvider: contentProvider
            )
            .frame(minWidth: 856, minHeight: 560)

            Text(model.statusMessage.isEmpty ? " " : model.statusMessage)
                .font(.system(size: 12))
                .foregroundStyle(model.statusIsError ? Color.red : Color.secondary)
                .lineLimit(3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 18)
        .padding(.horizontal, 22)
        .padding(.bottom, 16)
        .frame(minWidth: 900, minHeight: 620)
    }

    private var selectedTabBinding: Binding<SettingsTab> {
        Binding(
            get: { model.selectedTab },
            set: { model.selectTab($0) }
        )
    }
}

struct SettingsTabContentHost: NSViewRepresentable {
    var tab: SettingsTab
    weak var contentProvider: SettingsTabContentProvider?

    func makeNSView(context: Context) -> SettingsTabContainerView {
        let container = SettingsTabContainerView()
        if let contentProvider {
            container.setContentView(contentProvider.settingsContentView(for: tab))
        }
        return container
    }

    func updateNSView(_ nsView: SettingsTabContainerView, context: Context) {
        guard let contentProvider else {
            return
        }
        nsView.setContentView(contentProvider.settingsContentView(for: tab))
    }
}

final class SettingsTabContainerView: NSView {
    private weak var hostedContentView: NSView?
    private var hostedConstraints: [NSLayoutConstraint] = []

    func setContentView(_ view: NSView) {
        guard hostedContentView !== view else {
            return
        }

        NSLayoutConstraint.deactivate(hostedConstraints)
        hostedConstraints.removeAll()
        hostedContentView?.removeFromSuperview()
        hostedContentView = view

        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        hostedConstraints = [
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor)
        ]
        NSLayoutConstraint.activate(hostedConstraints)
    }
}

extension AppCoordinator: SettingsTabContentProvider {}
