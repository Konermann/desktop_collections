import SwiftUI

/// All collections with their apps. This is the only page where apps get their places.
struct CollectionsPage: NSViewRepresentable {
    @ObservedObject var model: CollectionsPageModel

    func makeNSView(context: Context) -> BubblesView {
        BubblesView(model: model)
    }

    func updateNSView(_ view: BubblesView, context: Context) {
        view.update()
    }
}
