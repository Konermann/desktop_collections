import SwiftUI

/// All apps with a search. A click adds an app or takes it out again, and the list stays open.
struct AddAppsList: View {
    let controller: AppSettingsController
    let isAdded: (SettingsApp) -> Bool
    let toggle: (SettingsApp) -> Void
    /// Places that the list does not have to mention.
    var ownPlace: AppPlace?

    @State private var apps: [SettingsApp] = []
    @State private var search = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $search)
                .textFieldStyle(.roundedBorder)
                .focused($isSearching)
                .onSubmit {
                    // Without a search, nobody expects that this adds the first app.
                    if !words.isEmpty, let first = results.first {
                        choose(first)
                    }
                }
                .padding(10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    section("Running", results.filter(\.isRunning))
                    section("Other apps", results.filter { !$0.isRunning })
                }
                .padding(6)
            }
            .overlay {
                if results.isEmpty {
                    Text("No app has this name.").foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 320, height: 380)
        .onAppear {
            controller.reload()
            apps = controller.knownApps()
            isSearching = true
        }
    }

    private var words: String {
        search.trimmingCharacters(in: .whitespaces)
    }

    private var results: [SettingsApp] {
        words.isEmpty ? apps : apps.filter { $0.name.localizedStandardContains(words) }
    }

    @ViewBuilder
    private func section(_ title: String, _ apps: [SettingsApp]) -> some View {
        if !apps.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .accessibilityAddTraits(.isHeader)
            ForEach(apps) { app in
                AddAppsRow(app: app, places: otherPlaces(of: app), isAdded: isAdded(app)) {
                    choose(app)
                }
                .contextMenu {
                    Button("Show in Finder") { controller.showInFinder(app) }
                    Divider()
                    Button(role: .destructive) { controller.askToForget(app) } label: {
                        Label("Forget...", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func otherPlaces(of app: SettingsApp) -> String? {
        let names = controller.allPlaces.filter { $0 != ownPlace && app.places.contains($0) }.map(controller.name)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    private func choose(_ app: SettingsApp) {
        toggle(app)
        if let index = apps.firstIndex(where: { $0.id == app.id }) {
            apps[index] = controller.settingsApp(app.entry)
        }
    }
}

private struct AddAppsRow: View {
    let app: SettingsApp
    let places: String?
    let isAdded: Bool
    let choose: () -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                Image(nsImage: app.icon())
                    .resizable()
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.name).lineLimit(1)
                    if let places {
                        Text(places)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(isAdded ? Color.accentColor : Color.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .background(
                Color.primary.opacity(isPointedAt ? 0.07 : 0),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onPointing { isPointedAt = $0 }
        .accessibilityAddTraits(isAdded ? .isSelected : [])
    }
}
