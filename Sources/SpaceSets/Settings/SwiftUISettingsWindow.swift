import AppKit
import SwiftUI

enum SettingsWindowMetrics {
    static let preferredContentSize = NSSize(width: 980, height: 720)
    static let minimumContentSize = NSSize(width: 900, height: 700)
    static let minimumTabSize = NSSize(width: 856, height: 560)
}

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
    private var cachedContentViews: [SettingsTab: NSView] = [:]
    private(set) var selectedTab: SettingsTab = .collections
    var onSelectionChanged: ((SettingsTab) -> Void)?

    var contentViews: [SettingsTab: NSView] {
        cachedContentViews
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
        cachedContentViews.removeAll()
    }

    func contentView(for tab: SettingsTab, build: () -> NSView) -> NSView {
        if let view = cachedContentViews[tab] {
            return view
        }

        let view = build()
        view.autoresizingMask = [.width, .height]
        cachedContentViews[tab] = view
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
            .frame(
                minWidth: SettingsWindowMetrics.minimumTabSize.width,
                minHeight: SettingsWindowMetrics.minimumTabSize.height
            )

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
        .frame(
            minWidth: SettingsWindowMetrics.minimumContentSize.width,
            minHeight: SettingsWindowMetrics.minimumContentSize.height
        )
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
