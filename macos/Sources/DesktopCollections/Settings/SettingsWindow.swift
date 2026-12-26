import AppKit
import Combine
import SwiftUI

enum SettingsWindowMetrics {
    static let preferredContentSize = NSSize(width: 980, height: 740)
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

    /// Problems stay until the next message, everything else only as long as it takes to read.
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
                        Label(tab.title, systemImage: tab.symbolName)
                            .help(tab.helpText)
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
                if let tab {
                    model.selectTab(tab)
                }
            }
        )
    }
}

final class SettingsDetailController: NSViewController {
    private let model: SettingsWindowModel
    private let pageArea = NSView()
    private var statusVisibility: AnyCancellable?
    private weak var page: NSView?

    init(model: SettingsWindowModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let status = NSHostingView(rootView: SettingsStatus(model: model))
        view = NSView()
        for subview in [pageArea, status] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            pageArea.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pageArea.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pageArea.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            pageArea.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            status.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            status.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -2 * SettingsStyle.pageInset),
            status.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16)
        ])
        statusVisibility = model.$statusMessage.sink { [weak status] message in
            status?.isHidden = message.isEmpty
        }
    }

    func show(_ newPage: NSView) {
        _ = view
        guard newPage !== page else {
            return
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
}

/// The last message, above the page.
private struct SettingsStatus: View {
    @ObservedObject var model: SettingsWindowModel

    var body: some View {
        Label {
            Text(model.statusMessage)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } icon: {
            Image(systemName: model.statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(model.statusIsError ? Color.red : Color.green)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.quaternary))
        .accessibilityElement(children: .combine)
    }
}
