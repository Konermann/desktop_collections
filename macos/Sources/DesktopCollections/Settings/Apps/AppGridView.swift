import SwiftUI

/// The apps of one place. A click on one shows its options below.
struct AppGridView: View {
    let apps: [SettingsApp]
    let controller: AppSettingsController
    /// Where "Add" puts an app. Without a place, the list only shows apps.
    var place: AppPlace?
    @Binding var openID: String?

    @State private var isAdding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 4) {
                ForEach(shownApps) { app in
                    AppTile(app: app, isOpen: app.id == openID, isDimmed: isDimmed(app)) {
                        openID = app.id == openID ? nil : app.id
                    }
                }
                if let place {
                    addTile(for: place)
                }
            }
            if let open = shownApps.first(where: { $0.id == openID }) {
                AppPanel(app: open, controller: controller)
                    .id(open.id)
            }
        }
    }

    /// An app that has just been taken out stays until its panel closes, so that a wrong click can be undone.
    private var shownApps: [SettingsApp] {
        guard let place, let openID, !apps.contains(where: { $0.id == openID }),
              let removed = controller.lastChangedApp, removed.id == openID, !removed.places.contains(place) else {
            return apps
        }
        return (apps + [removed]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func isDimmed(_ app: SettingsApp) -> Bool {
        place.map { !app.places.contains($0) } ?? false
    }

    private func addTile(for place: AppPlace) -> some View {
        Button {
            isAdding = true
        } label: {
            VStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(.tertiary)
                    )
                Text("Add").font(.callout)
            }
            .appTileFrame()
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isAdding, arrowEdge: .bottom) {
            AddAppsList(
                controller: controller,
                isAdded: { $0.places.contains(place) },
                toggle: { controller.setPlace(place, of: $0, isOn: !$0.places.contains(place)) },
                ownPlace: place
            )
        }
    }
}

private struct AppTile: View {
    let app: SettingsApp
    let isOpen: Bool
    let isDimmed: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 5) {
                Image(nsImage: app.icon())
                    .resizable()
                    .frame(width: 44, height: 44)
                Text(app.name)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .opacity(isDimmed ? 0.4 : 1)
            .appTileFrame()
            .background(
                isOpen ? Color.accentColor.opacity(0.22) : Color.clear,
                in: RoundedRectangle(cornerRadius: SettingsStyle.boxRadius, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .help(app.name)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

private extension View {
    func appTileFrame() -> some View {
        padding(.horizontal, 4)
            .padding(.vertical, 7)
            .frame(width: 76)
            .contentShape(Rectangle())
    }
}

/// Where an app appears and how its windows behave.
private struct AppPanel: View {
    let app: SettingsApp
    let controller: AppSettingsController

    @State private var isRenaming = false

    var body: some View {
        SettingsBox(padding: 14) {
            HelpArea(standard: "Choose where \(app.name) appears.") {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if isHidden {
                        HStack(spacing: 10) {
                            Text("The switcher never shows this app.").foregroundStyle(.secondary)
                            Button("Show in Switcher") { controller.setPlace(.hidden, of: app, isOn: false) }
                        }
                    }
                    chipRow("Appears in") {
                        ForEach(places, id: \.self) { place in
                            chip(for: place)
                        }
                    }
                    chipRow("Windows") {
                        Chip(title: "Own window in each collection", isOn: app.opensWindowPerCollection) {
                            controller.setOpensWindowPerCollection(!app.opensWindowPerCollection, for: app)
                        }
                        .optionHelp("For a browser or a file manager. If a collection has no window yet, the app opens one.")
                        Chip(title: "On all desktops", isOn: app.isOnAllDesktops) {
                            controller.setOnAllDesktops(!app.isOnAllDesktops, for: app)
                        }
                        .optionHelp("Its windows never count as misplaced.")
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: app.icon())
                .resizable()
                .frame(width: 24, height: 24)
            if isRenaming {
                SavedTextField(
                    title: "Name of the app",
                    placeholder: app.entry.name,
                    value: app.name,
                    save: { controller.rename(app, to: $0) },
                    endEditing: { isRenaming = false }
                )
                .frame(width: 220)
            } else {
                Text(app.name).font(.headline)
                Button {
                    isRenaming = true
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help("Rename")
                .accessibilityLabel("Rename")
            }
            Spacer()
            MoreMenu(title: "More for \(app.name)") {
                Button(isHidden ? "Show in Switcher" : "Hide from Switcher") {
                    controller.setPlace(.hidden, of: app, isOn: !isHidden)
                }
                Button("Show in Finder") { controller.showInFinder(app) }
                Divider()
                Button("Forget...") { controller.askToForget(app) }
            }
        }
    }

    private var isHidden: Bool {
        app.places.contains(.hidden)
    }

    private var places: [AppPlace] {
        controller.allPlaces.filter { $0 != .hidden }
    }

    private func chip(for place: AppPlace) -> some View {
        let isOn = app.places.contains(place)
        return Chip(title: controller.name(of: place), isOn: isOn) {
            controller.setPlace(place, of: app, isOn: !isOn)
        }
        .optionHelp(help(for: place))
    }

    private func help(for place: AppPlace) -> String {
        switch place {
        case .quickAccess: "Always at hand, in every collection."
        case .searchOnly: "Shows up when you type its name, or where it has a window."
        default: "Shows up in \(controller.name(of: place))."
        }
    }

    private func chipRow(_ title: String, @ViewBuilder chips: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 76, alignment: .leading)
            FlowLayout(spacing: 8) { chips() }
        }
    }
}
