import SwiftUI

struct CollectionsPage: View {
    @ObservedObject var model: CollectionsPageModel

    var body: some View {
        SettingsPage {
            CollectionCards(model: model)
            desktops
            apps
            if !model.state.appsWithoutPlace.isEmpty {
                SettingsSection(
                    "Not in a collection yet",
                    note: "The switcher shows them in \(shownName) while they run."
                ) {
                    AppGridView(
                        apps: model.state.appsWithoutPlace,
                        controller: model.appSettings,
                        openID: $model.openAppID
                    )
                }
            }
            links
        }
    }

    private var shownName: String {
        model.shownCard?.name ?? ""
    }

    private var desktops: some View {
        SettingsSection(title: "Desktops", accessory: {
            HStack(spacing: 10) {
                Button("Switch to \(shownName)", action: model.switchToShownCollection)
                    .help("Shows the desktops of \(shownName) on all displays.")
                MoreMenu(title: "More for the desktops") {
                    Button("Refresh Displays", action: model.refreshDisplays)
                    Button("Reset Desktop Numbers", action: model.resetDesktopNumbers)
                    Button("Match Desktops to Collections", action: model.matchDesktops)
                }
            }
        }, content: {
            DisplayArrangementView(model: model)
            if let display = model.state.displays.first(where: { $0.id == model.openDisplayID }) {
                DisplayPanel(model: model, display: display, collectionName: shownName)
                    .id(display.id)
            }
        })
    }

    private var apps: some View {
        SettingsSection("Apps") {
            AppGridView(
                apps: model.state.apps,
                controller: model.appSettings,
                place: model.shownID.map { .collection($0) },
                openID: $model.openAppID
            )
        }
    }

    private var links: some View {
        SettingsSection("Links open in") {
            SettingsBox {
                linkRow("Browser", menu: model.state.browsers, choose: model.setBrowser)
                SettingsDivider()
                linkRow("Editor", menu: model.state.editors, choose: model.setEditor)
            }
        }
    }

    private func linkRow(_ title: String, menu: PopUpMenu?, choose: @escaping (String) -> Void) -> some View {
        SettingsRow(title: title) {
            if let menu {
                PopUpMenuButton(title: "\(title) of \(shownName)", menu: menu, choose: choose)
            } else {
                Text("Off, the default app of your Mac opens them").foregroundStyle(.secondary)
                Button("Links...", action: model.showLinksPage)
            }
        }
    }
}
