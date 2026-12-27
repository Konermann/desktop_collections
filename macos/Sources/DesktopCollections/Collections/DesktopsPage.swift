import SwiftUI

struct DesktopsPage: View {
    @ObservedObject var model: DesktopsPageModel
    @ObservedObject var system: SystemController

    var body: some View {
        SettingsPage {
            desktops
            automatic
            keys
        }
    }

    private var desktops: some View {
        SettingsSection(title: "Desktops of", accessory: {
            Button("Switch to \(model.shownName)", action: model.switchToShownCollection)
                .help("Shows the desktops of \(model.shownName) on all displays.")
        }, content: {
            FlowLayout(spacing: 7) {
                ForEach(model.state.collections) { collection in
                    BubbleChip(title: collection.name, color: collection.color, isOn: collection.id == model.shownID) {
                        model.show(collection.id)
                    }
                }
            }
            DisplayArrangementView(model: model)
            if let display = model.state.displays.first(where: { $0.id == model.openDisplayID }) {
                DisplayPanel(model: model, display: display, collectionName: model.shownName)
                    .id(display.id)
            }
        })
    }

    private var automatic: some View {
        SettingsSection("Automatic", note: "Each collection has its own desktop on every display.") {
            SettingsBox {
                SettingsSwitch(
                    title: "Add and remove desktops together with collections",
                    isOn: system.managesDesktops,
                    change: system.setManagesDesktops
                )
                .help("A new collection gets a desktop of its own, and a removed one takes it along. Other desktops stay as they are.")
                if let match = model.state.match {
                    SettingsDivider()
                    SettingsRow(title: match.text) {
                        Button("Match Desktops...", action: model.matchDesktops)
                            .help("Every collection then has exactly one desktop on each display.")
                    }
                }
            }
        }
    }

    private var keys: some View {
        SettingsSection("Needed once", note: "macOS lets no app switch desktops without these keys.") {
            SettingsBox(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(DesktopKeys.instruction.prefix(1).uppercased() + DesktopKeys.instruction.dropFirst())
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .bottom) {
                        DesktopKeys()
                        Spacer(minLength: 12)
                        Button("Open Keyboard Settings", action: system.openKeyboardSettings)
                    }
                }
            }
        }
    }
}

private extension CollectionDesktopsController.Match {
    var text: String {
        let shared = sharedDesktops == 1 ? "One collection shares a desktop" : "Some collections share desktops"
        let leftOver = leftOverDesktops == 1 ? "one desktop belongs to none" : "\(leftOverDesktops) desktops belong to none"
        switch (sharedDesktops > 0, leftOverDesktops > 0) {
        case (true, true): return "\(shared), and \(leftOver)"
        case (true, false): return shared
        default: return leftOver.prefix(1).uppercased() + leftOver.dropFirst()
        }
    }
}
