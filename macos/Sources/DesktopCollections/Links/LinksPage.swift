import SwiftUI

struct LinksPage: View {
    @ObservedObject var model: LinksPageModel
    @State private var isAdding = false

    var body: some View {
        SettingsPage {
            webLinks
            editorLinks
            if model.state.collections.contains(where: { $0.browsers != nil || $0.editors != nil }) {
                collections
            }
            linksToApps
            safety
        }
    }

    private var webLinks: some View {
        SettingsSection("Web links", note: "Links open in the browser of the collection that you are in.") {
            SettingsBox {
                routing(
                    "Open web links in the browser of the collection",
                    help: "Makes Desktop Collections the default browser. It passes each link on to a browser of your collection.",
                    state: model.state.webLinks,
                    change: model.setWebLinks
                )
                SettingsDivider()
                SettingsRow(title: "Preferred browser") {
                    PopUpMenuButton(
                        title: "Preferred browser",
                        menu: model.state.preferredBrowser,
                        choose: model.setPreferredBrowser
                    )
                }
                .help("The browser to look for first in every collection.")
                SettingsDivider()
                SettingsSwitch(
                    title: "If it is missing, use another browser of the collection",
                    isOn: model.state.usesOtherBrowsersOfCollection,
                    change: model.setUsesOtherBrowsersOfCollection
                )
                .help("Otherwise the preferred browser opens the link, even if it belongs to another collection.")
            }
        }
    }

    private var editorLinks: some View {
        SettingsSection(
            "Editor links",
            note: "Links to files and folders open in VS Code, VSCodium or Cursor, depending on the collection that you are in."
        ) {
            SettingsBox {
                routing(
                    "Open editor links in the editor of the collection",
                    help: "Makes Desktop Collections the app for these links. It passes each link on to an editor of your collection.",
                    state: model.state.editorLinks,
                    change: model.setEditorLinks
                )
            }
        }
    }

    private func routing(
        _ title: String,
        help: String,
        state: LinkRoutingControlState,
        change: @escaping (Bool) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSwitch(title: title, isOn: state.isActive, change: change)
                .disabled(!state.canChange)
                .help(help)
            if !state.statusText.isEmpty {
                Text(state.statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }
        }
    }

    private var collections: some View {
        SettingsSection(
            "Browser and editor of each collection",
            note: "Automatic takes the one that you have put into the collection."
        ) {
            SettingsBox {
                ForEach(model.state.collections) { collection in
                    row(collection)
                    if collection.id != model.state.collections.last?.id {
                        SettingsDivider()
                    }
                }
            }
        }
    }

    private func row(_ collection: LinksPageModel.Collection) -> some View {
        HStack(spacing: 8) {
            BubbleDot(color: collection.color)
            Text(collection.name).lineLimit(1)
            Spacer(minLength: 12)
            if let browsers = collection.browsers {
                PopUpMenuButton(title: "Browser of \(collection.name)", menu: browsers) {
                    model.setBrowser($0, of: collection)
                }
            }
            if let editors = collection.editors {
                PopUpMenuButton(title: "Editor of \(collection.name)", menu: editors) {
                    model.setEditor($0, of: collection)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .leaning(2, 1)
        .rowHighlight()
    }

    private var linksToApps: some View {
        SettingsSection(
            title: "Links to apps",
            note: "Copy a link to an app into your notes or scripts. It opens the app in the collection that you are in. Only apps in this list can be opened.",
            accessory: {
                Button("Add App...") { isAdding = true }
                    .popover(isPresented: $isAdding, arrowEdge: .bottom) {
                        AddAppsList(
                            controller: model.appSettings,
                            isAdded: model.isTarget,
                            toggle: model.toggleTarget
                        )
                    }
            },
            content: {
                SettingsBox {
                    if model.state.targets.isEmpty {
                        SettingsRow(title: "No apps yet") {}.foregroundStyle(.secondary)
                    }
                    ForEach(model.state.targets) { target in
                        row(target)
                        if target.id != model.state.targets.last?.id {
                            SettingsDivider()
                        }
                    }
                }
            }
        )
    }

    private func row(_ target: LinksPageModel.Target) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: target.icon)
                .resizable()
                .frame(width: 24, height: 24)
            Text(target.name)
            Spacer()
            Button("Copy Link") { model.copyLink(to: target) }
            Button {
                model.removeTarget(target.id)
            } label: {
                Image(systemName: "xmark.circle")
            }
            .buttonStyle(.livelySymbol)
            .help("Links can no longer open \(target.name).")
            .accessibilityLabel("Remove \(target.name)")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .leaning(2, 1)
        .rowHighlight()
    }

    private var safety: some View {
        SettingsSection("Safety", note: "Links can never run commands.") {
            SettingsBox {
                SettingsSwitch(
                    title: "Check links to editors and apps",
                    isOn: model.state.checksLinks,
                    change: model.setChecksLinks
                )
                .help("Asks before a link reaches an extension of your editor, and refuses addresses that an app does not know.")
            }
        }
    }
}
