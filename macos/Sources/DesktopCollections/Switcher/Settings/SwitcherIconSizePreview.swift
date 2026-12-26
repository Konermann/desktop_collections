import AppKit

/// How large app icons are in the switcher, in points.
struct SwitcherIconSizePreview: Equatable {
    /// What else decides about the size, for example "Work with 7 apps on this display".
    var place: String?
    var rarelyUsed: CGFloat
    var normal: CGFloat
    var oftenUsed: CGFloat

    /// The appearance has to come from the layout of the switcher, so the sizes are the real ones.
    init(appearance: SwitcherRowAppearance, usageRange: SwitcherIconSizeRange?, place: String?) {
        let textHeight = appearance.textHeight(
            noteHeight: SwitcherRowAppearance.lineHeight(appearance.noteFont)
        )
        func size(_ scale: Double) -> CGFloat {
            appearance.iconSize(
                wanted: appearance.imageSize * CGFloat(scale),
                tileHeight: appearance.itemSize.height,
                textHeight: textHeight
            )
        }
        self.place = place
        normal = size(SwitcherIconSizeRange.normalScale)
        rarelyUsed = usageRange.map { size($0.minimum) } ?? normal
        oftenUsed = usageRange.map { size($0.maximum) } ?? normal
    }
}
