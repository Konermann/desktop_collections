import SwiftUI

/// The options of an app: its places, its windows and its name.
struct AppPopover: View {
    @ObservedObject var model: CollectionsPageModel

    var body: some View {
        // The popover may still be there for a moment after the app is gone.
        if let app = model.openApp {
            AppOptions(app: app, controller: model.appSettings, content: model.content)
        }
    }
}

private struct AppOptions: View {
    private static let width: CGFloat = 332

    let app: SettingsApp
    let controller: AppSettingsController
    let content: BubbleContent

    @State private var isRenaming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            group("Appears in") {
                FlowLayout(spacing: 7) {
                    ForEach(controller.allPlaces, id: \.self) { place in
                        BubbleChip(title: controller.name(of: place), color: color(of: place), isOn: app.places.contains(place)) {
                            controller.setPlace(place, of: app, isOn: !app.places.contains(place))
                        }
                    }
                }
            }
            group("Windows") {
                HStack(spacing: 10) {
                    windowCard(perCollection: true, "One in each collection")
                    windowCard(perCollection: false, "The same everywhere")
                }
                Text(windowsNote)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: Self.width)
    }

    private func windowCard(perCollection: Bool, _ title: String) -> some View {
        PictureCard(
            title: title,
            scene: .windows(perCollection: perCollection),
            isChosen: perCollection == app.opensWindowPerCollection
        ) { _ in
        } choose: {
            controller.setOpensWindowPerCollection(perCollection, for: app)
        }
    }

    private var windowsNote: String {
        if app.opensWindowPerCollection {
            return "If a collection has no window of \(app.name) yet, the app opens one."
        }
        return app.places.contains(.quickAccess)
            ? "To see this window on every desktop, click \(app.name) in the Dock with the right button, then choose Options > All Desktops."
            : "Choosing \(app.name) always leads to the same window."
    }

    private func color(of place: AppPlace) -> BubbleColor {
        content[.place(place)]?.color ?? (place == .hidden ? .hidden : .searchOnly)
    }

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: app.icon())
                .resizable()
                .frame(width: 36, height: 36)
            if isRenaming {
                SavedTextField(
                    title: "Name of the app",
                    placeholder: app.entry.name,
                    value: app.name,
                    save: { controller.rename(app, to: $0) },
                    endEditing: { isRenaming = false }
                )
            } else {
                Text(app.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                Button {
                    isRenaming = true
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.livelySymbol)
                .help("Rename")
                .accessibilityLabel("Rename")
            }
            Spacer(minLength: 0)
            MoreMenu(title: "More for \(app.name)") {
                Button("Show in Finder") { controller.showInFinder(app) }
                Divider()
                Button(role: .destructive) { controller.askToForget(app) } label: {
                    Label("Forget...", systemImage: "trash")
                }
            }
        }
    }
}
