import SwiftUI

/// The switcher on top, and below it what decides about its apps, or about its look. It stays where it is when
/// somebody goes from one page to the other.
struct SwitcherSetupPage: View {
    @ObservedObject var window: SettingsWindowModel
    let collections: CollectionsPageModel
    let switcher: SwitcherPageModel

    var body: some View {
        let showsLook = window.selectedTab == .appSwitcher
        GeometryReader { page in
            VStack(spacing: 0) {
                PreviewBox(
                    preview: switcher.preview,
                    standardHelp: showsLook
                        ? "This is how it looks now. Point at a picture to see the difference."
                        : "Drag apps to where you need them. Hold ⌘ to keep an app in both places.",
                    height: min(250, page.size.height * 0.36)
                )
                if showsLook {
                    SwitcherPage(model: switcher)
                } else {
                    CollectionsPage(model: collections)
                }
            }
        }
    }
}

private struct PreviewBox: View {
    private static let color = NSColor(name: nil) { appearance in
        NSColor(white: appearance.isDark ? 0.1 : 0.97, alpha: 1)
    }

    @ObservedObject var preview: SwitcherPreviewModel
    let standardHelp: String
    let height: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 8) {
            SwitcherPreview(renderer: preview.renderer, variant: preview.variant, revision: preview.revision)
                .padding(10)
                .frame(height: height)
                .background(Color(nsColor: Self.color), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.1)))
                .pointerLight(shape)
            Text(preview.help ?? standardHelp)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, SettingsStyle.pageInset)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}
