import AppKit

enum SwitcherIconSourceResolver {
    /// The icon of the first of these places that exists. An icon that is already loaded needs no look at the disk.
    static func icon(
        for item: SwitcherItem,
        load: (String) -> NSImage? = SwitcherIconCache.shared.icon(forFilePath:)
    ) -> NSImage? {
        [item.iconPath, item.launchURL?.path, item.id].lazy.compactMap { $0 }.compactMap(load).first
    }
}
