import SwiftUI

/// One card per collection. A click shows the collection below, without switching to it.
struct CollectionCards: View {
    @ObservedObject var model: CollectionsPageModel

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12)], alignment: .leading, spacing: 12) {
            ForEach(model.state.cards) { card in
                CollectionCard(model: model, card: card)
            }
            Button(action: model.add) {
                Image(systemName: "plus")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: CollectionCard.height)
                    .overlay(
                        CollectionCard.shape
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(.tertiary)
                    )
                    .contentShape(CollectionCard.shape)
            }
            .buttonStyle(.plain)
            .help("Add a collection")
            .accessibilityLabel("Add a collection")
        }
    }
}

private struct CollectionCard: View {
    static let height = 2 * inset + nameHeight + 10 + iconSize
    static let shape = RoundedRectangle(cornerRadius: SettingsStyle.boxRadius, style: .continuous)
    private static let shownIcons = 6
    private static let inset: CGFloat = 12
    private static let nameHeight: CGFloat = 20
    private static let iconSize: CGFloat = 20

    @ObservedObject var model: CollectionsPageModel
    let card: CollectionsPageModel.Card
    @State private var isTarget = false

    var body: some View {
        Group {
            if isRenaming {
                content
            } else {
                Button {
                    model.show(card.id)
                    if NSApp.currentEvent?.clickCount == 2 {
                        model.renamedID = card.id
                    }
                } label: {
                    content
                }
                .buttonStyle(.plain)
                .draggable(CollectionDrag(id: card.id))
            }
        }
        .overlay(alignment: .topTrailing) {
            MoreMenu(title: "More for \(card.name)") { menu }
                .foregroundStyle(.secondary)
                .frame(height: Self.nameHeight)
                .padding(Self.inset)
        }
        .contextMenu { menu }
        .dropDestination(for: CollectionDrag.self) { dropped, _ in
            dropped.first.map { model.move($0.id, onto: card.id) } != nil
        } isTargeted: { isTarget = $0 }
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private var isShown: Bool {
        card.id == model.shownID
    }

    private var isRenaming: Bool {
        card.id == model.renamedID
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if card.isVisible {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)
                        .help("You are here")
                        .accessibilityLabel("You are here")
                }
                if isRenaming {
                    SavedTextField(
                        title: "Name of the collection",
                        placeholder: "Name",
                        value: card.name,
                        save: { model.rename(card.id, to: $0) },
                        endEditing: { model.renamedID = nil }
                    )
                } else {
                    Text(card.name)
                        .font(.headline)
                        .lineLimit(1)
                }
            }
            .frame(height: Self.nameHeight)
            .padding(.trailing, 22)
            icons
        }
        .padding(Self.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.height)
        .background(Color(nsColor: SettingsStyle.boxColor), in: Self.shape)
        .overlay(Self.shape.strokeBorder(Color.accentColor, lineWidth: isShown || isTarget ? 2 : 0))
        .contentShape(Self.shape)
    }

    @ViewBuilder
    private var icons: some View {
        if card.apps.isEmpty {
            Text("No apps yet")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(height: Self.iconSize)
        } else {
            HStack(spacing: 3) {
                ForEach(card.apps.prefix(Self.shownIcons)) { app in
                    Image(nsImage: app.icon())
                        .resizable()
                        .frame(width: Self.iconSize, height: Self.iconSize)
                }
                if card.apps.count > Self.shownIcons {
                    Text("+\(card.apps.count - Self.shownIcons)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(card.apps.map(\.name).joined(separator: ", "))
        }
    }

    @ViewBuilder
    private var menu: some View {
        Button("Rename") {
            model.show(card.id)
            model.renamedID = card.id
        }
        Divider()
        Button("Move Left") { model.move(card.id, by: -1) }
            .disabled(!model.canMove(card.id, by: -1))
        Button("Move Right") { model.move(card.id, by: 1) }
            .disabled(!model.canMove(card.id, by: 1))
        Divider()
        Button("Remove", role: .destructive) { model.remove(card.id) }
            .disabled(model.state.cards.count < 2)
    }
}

/// A card on its way to another position. Its own type keeps other text away.
private struct CollectionDrag: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .init(exportedAs: "io.github.konermann.desktopcollections.collection"))
    }
}
