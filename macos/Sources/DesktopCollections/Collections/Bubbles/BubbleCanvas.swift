import AppKit

/// What a moment looks like, apart from where everything is.
struct BubbleLooks {
    /// The time for the motion of the outlines.
    var wobble = 3.0
    /// How much each bubble stands out.
    var emphasis = SoftValues<BubbleID, Double>()
    /// How much each bubble makes room for a dragged app.
    var swelling = SoftValues<BubbleID, Double>()
    /// The light on each bubble, see `BubbleLight`.
    var light = SoftValues<BubbleID, SIMD2<Double>>()
    /// How much larger each icon is than usual.
    var growth = SoftValues<String, Double>()
    /// Whether the outlines come closer to the pointer, and how much they do it now.
    var isAttracted = false
    private(set) var attraction = Soft<Double>()
    /// Where the outlines think that the pointer is. They come after it.
    private(set) var pointer = Soft<SIMD2<Double>>()
    private(set) var pointerGoal = SIMD2<Double>.zero
    var pointedAt: BubbleScene.Element?
    var focused: BubbleScene.Element?
    var draggedAppID: String?
    var dragLabel: String?
    /// The bubble whose name is in a text field right now.
    var renamed: BubbleID?

    var isMoving: Bool {
        emphasis.isMoving || swelling.isMoving || light.isMoving || growth.isMoving ||
            attraction != Soft(value: isAttracted ? 1 : 0) || pointer.value != pointerGoal
    }

    mutating func point(at place: CGPoint) {
        // One that was gone starts at its new place.
        if attraction.value == 0 {
            pointer = Soft(value: SIMD2(place))
        }
        pointerGoal = SIMD2(place)
    }

    mutating func step(by seconds: Double?) {
        let time = Motion[.highlight].time, slowTime = Motion[.shine].time
        emphasis.step(by: seconds, time: time)
        swelling.step(by: seconds, time: time)
        growth.step(by: seconds, time: time)
        light.step(by: seconds, time: slowTime)
        attraction.reach(isAttracted ? 1 : 0, time: slowTime, for: seconds, near: 0.002)
        pointer.reach(pointerGoal, time: slowTime, for: seconds, near: 0.3)
    }
}

/// Draws a scene with layers. A frame only has to move them.
final class BubbleCanvas {
    /// Without a display, as for the pictures of the user guide, nobody would see what the graphics card draws.
    static var drawsPictures = false

    let layer = CALayer()
    private let clouds: CALayer = drawsPictures ? CALayer() : CloudRenderer.shared?.makeLayer() ?? CALayer()
    private let ring = CALayer()
    private let label = BubbleDragLabel()
    private var apps: [String: BubbleAppLayer] = [:]
    private var titles: [BubbleID: BubbleTitleLayer] = [:]
    private var addButtons: [BubbleID: BubbleAddLayer] = [:]
    /// Bubbles on their way out still need their color.
    private var colors: [BubbleID: BubbleColor] = [:]
    private var style: BubbleStyle?

    init() {
        ring.borderWidth = 3
        ring.cornerRadius = 9
        ring.isHidden = true
        for sublayer in [clouds, ring, label] {
            layer.addSublayer(sublayer)
        }
        clouds.zPosition = -1
        label.zPosition = 3
    }

    /// Takes over new names, icons and colors.
    func update(_ content: BubbleContent, _ scale: BubbleLayout.Scale, size: CGSize, _ style: BubbleStyle) {
        self.style = style
        layer.frame = CGRect(origin: .zero, size: size)
        clouds.frame = layer.bounds
        clouds.contentsScale = style.pixelsPerPoint
        for app in content.apps {
            added(to: &apps, app.id, BubbleAppLayer.init).show(app.app, scale, style)
        }
        for bubble in content.bubbles {
            colors[bubble.id] = bubble.color
            added(to: &titles, bubble.id, BubbleTitleLayer.init).show(bubble, style)
            _ = added(to: &addButtons, bubble.id, BubbleAddLayer.init)
        }
    }

    private func added<Key, Layer: CALayer>(to layers: inout [Key: Layer], _ key: Key, _ make: () -> Layer) -> Layer {
        if let known = layers[key] {
            return known
        }
        let new = make()
        layers[key] = new
        layer.addSublayer(new)
        return new
    }

    /// - Parameter onlyOutlines: Whether everything else is still the same.
    func draw(_ scene: BubbleScene, at time: Double, _ looks: BubbleLooks, onlyOutlines: Bool = false) {
        guard let style else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        drawClouds(scene, at: time, looks, style)
        guard !onlyOutlines else {
            return
        }
        drawApps(scene, at: time, looks)
        drawTitles(scene, at: time, looks, style)
        drawFocus(scene, at: time, looks, style)
        let icon = looks.draggedAppID.flatMap { scene.iconFrame(of: .app($0), at: time) }
        label.show(icon == nil ? nil : looks.dragLabel, below: icon ?? .zero, inside: layer.bounds, style)
    }

    private func drawClouds(_ scene: BubbleScene, at time: Double, _ looks: BubbleLooks, _ style: BubbleStyle) {
        let shapes = scene.bubbles.compactMap { id -> BubbleCloud? in
            let opacity = scene.pose(of: .home(id), at: time)?.opacity ?? 0
            guard opacity > 0, let color = colors[id],
                  var cloud = scene.cloud(of: id, at: time, wobble: looks.wobble, swelling: looks.swelling[id]) else {
                return nil
            }
            cloud.color = color
            cloud.opacity = Float(opacity)
            cloud.emphasis = Float(looks.emphasis[id])
            cloud.light = SIMD2(looks.light[id])
            return cloud
        }
        let light = CloudRenderer.Light(
            isDark: style.isDark, pointer: CGPoint(x: looks.pointer.value.x, y: looks.pointer.value.y),
            pull: looks.attraction.value * 4 * Motion[.follow].strength,
            shine: Motion[.shine].strength, time: looks.wobble
        )
        if let clouds = clouds as? CAMetalLayer {
            CloudRenderer.shared?.draw(shapes, light, in: clouds)
        } else {
            clouds.contents = CloudRenderer.shared?.picture(of: shapes, light, size: layer.bounds.size, scale: style.pixelsPerPoint)
        }
    }

    private func drawApps(_ scene: BubbleScene, at time: Double, _ looks: BubbleLooks) {
        let width = scene.layout.scale.cell.width
        for (id, app) in apps {
            guard let pose = scene.pose(of: .app(id), at: time),
                  scene.isMoving(at: time) || pose.opacity > 0 else {
                app.removeFromSuperlayer()
                apps[id] = nil
                continue
            }
            let isDragged = id == looks.draggedAppID
            app.zPosition = isDragged ? 2 : 0
            app.place(pose, width: width, growth: looks.growth[id], showsName: !isDragged)
        }
    }

    private func drawTitles(_ scene: BubbleScene, at time: Double, _ looks: BubbleLooks, _ style: BubbleStyle) {
        for (id, title) in titles {
            guard let pose = scene.pose(of: .title(id), at: time),
                  scene.isMoving(at: time) || pose.opacity > 0 else {
                title.removeFromSuperlayer()
                titles[id] = nil
                continue
            }
            let isPointedAt = [.bubble(id), .title(id), .menu(id)].contains(looks.pointedAt)
            title.place(pose, showsName: looks.renamed != id, showsDots: isPointedAt && id.collectionID != nil && looks.renamed != id)
        }
        for (id, button) in addButtons {
            guard let pose = scene.pose(of: .addButton(id), at: time),
                  scene.isMoving(at: time) || pose.opacity > 0 else {
                button.removeFromSuperlayer()
                addButtons[id] = nil
                continue
            }
            button.place(pose, isPointedAt: looks.pointedAt == .addButton(id), style)
        }
    }

    private func drawFocus(_ scene: BubbleScene, at time: Double, _ looks: BubbleLooks, _ style: BubbleStyle) {
        let frame = looks.focused.flatMap { scene.frame(of: $0, at: time) }
        ring.isHidden = frame == nil
        ring.borderColor = style.focusRing
        if let frame {
            ring.frame = frame
        }
    }
}
