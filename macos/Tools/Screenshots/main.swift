import AppKit
import UniformTypeIdentifiers

// Draws the images of the README and the user guide. Run it through macos/scripts/generate_screenshots.sh.

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    fputs("usage: \(arguments[0]) <image folder> <animation frame folder>\n", stderr)
    exit(64)
}

let application = NSApplication.shared
application.setActivationPolicy(.prohibited)

// Settings, statistics and logs of the demo live in a temporary folder, never in the real ones.
let workspace = FileManager.default.temporaryDirectory
    .appendingPathComponent("desktop-collections-screenshots-\(UUID().uuidString)", isDirectory: true)
AppPaths.overrideDirectory = workspace

func write(_ image: CGImage, to url: URL, as type: UTType) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown)
    }
    print("\(url.lastPathComponent)  \(image.width)x\(image.height)")
}

do {
    let images = URL(fileURLWithPath: arguments[1], isDirectory: true)
    let frames = URL(fileURLWithPath: arguments[2], isDirectory: true)
    SceneIcons.preload(DemoStory.apps.map { DemoStory.bundleURL(for: $0).path })

    let screenshots = try Screenshots()
    try write(screenshots.hero(), to: images.appendingPathComponent("switcher.jpg"), as: .jpeg)
    try write(screenshots.panel(collection: .work, search: "fi"), to: images.appendingPathComponent("search.jpg"), as: .jpeg)
    try write(screenshots.panel(collection: .study, app: "Firefox"), to: images.appendingPathComponent("collections.jpg"), as: .jpeg)
    try write(screenshots.displays(), to: images.appendingPathComponent("displays.jpg"), as: .jpeg)
    try write(screenshots.links(), to: images.appendingPathComponent("links.jpg"), as: .jpeg)
    try write(KeyboardScene.image(scale: 2), to: images.appendingPathComponent("keys.jpg"), as: .jpeg)
    try write(screenshots.socialPreview(), to: images.appendingPathComponent("social-preview.jpg"), as: .jpeg)
    try write(screenshots.tile(app: "VS Code", in: .work), to: images.appendingPathComponent("tile-red.png"), as: .png)
    try write(screenshots.tile(app: "WhatsApp", in: .work), to: images.appendingPathComponent("tile-green.png"), as: .png)
    try write(screenshots.tile(app: "Notes", in: nil), to: images.appendingPathComponent("tile-blue.png"), as: .png)

    // Argument file for img2webp, run from inside the frame folder.
    var list = "-loop 0\n"
    for (index, frame) in screenshots.demoFrames().enumerated() {
        let url = frames.appendingPathComponent(String(format: "%03d.png", index))
        try write(frame.image, to: url, as: .png)
        list += "-lossy -q 92 -m 4 -d \(frame.milliseconds) \(url.lastPathComponent)\n"
    }
    list += "-o demo.webp\n"
    try list.write(to: frames.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)

    let settings = try SettingsScene()
    try write(settings.image(of: .collections), to: images.appendingPathComponent("settings-collections.jpg"), as: .jpeg)
    try write(settings.image(of: .appSwitcher), to: images.appendingPathComponent("settings-switcher.jpg"), as: .jpeg)
    let activity = settings.image(of: .statistics, height: 1180, prepare: DemoActivity.show)
    try write(activity, to: images.appendingPathComponent("settings-activity.jpg"), as: .jpeg)
    try? FileManager.default.removeItem(at: workspace)
} catch {
    try? FileManager.default.removeItem(at: workspace)
    fputs("error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
