import SwiftUI

/// Which apps follow each other. The collections stand around the circle, and the lines between their apps are wider
/// the more often somebody goes there.
struct RingChart: View {
    @ObservedObject var controller: UsageStatisticsController
    @ObservedObject var pointer: ActivityPointer
    @State private var pointedPlace: ActivityEvent.Place?

    var body: some View {
        SettingsSection("From app to app", note: note) {
            SettingsBox(padding: 10) {
                if controller.ring.lines.isEmpty {
                    Text("No ways between apps in this time.").foregroundStyle(.secondary).padding(4)
                } else {
                    RingPicture(
                        ring: controller.ring,
                        controller: controller,
                        shownNodes: shownNodes,
                        isPointedAt: pointer.app != nil,
                        point: { place, isInside in
                            if isInside {
                                pointAt(place)
                            } else if pointedPlace == place {
                                pointAt(nil)
                            }
                        }
                    )
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 380)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: controller.ring) { ring in
            // An icon that goes away does not say that the pointer has left it.
            if let pointedPlace, !ring.nodes.contains(where: { $0.place == pointedPlace }) {
                pointAt(nil)
            }
        }
    }

    private func pointAt(_ place: ActivityEvent.Place?) {
        pointedPlace = place
        pointer.enter(place?.app)
    }

    /// Under the pointer, here or in the list of apps. Without any, the chosen app.
    private var shownNodes: Set<Int> {
        let nodes = controller.ring.nodes
        if let pointedPlace, let node = nodes.firstIndex(where: { $0.place == pointedPlace }) {
            return [node]
        }
        let app = pointer.app ?? controller.filter.app
        return Set(nodes.indices.filter { nodes[$0].place.app == app })
    }

    private var note: String {
        let ring = controller.ring
        let name = { (node: Int) in controller.name(of: ring.nodes[node].place.app) }
        if let node = shownNodes.first, shownNodes.count == 1 {
            let neighbors = ring.neighbors(of: node).prefix(2).map { "\(name($0.node)) \(controller.words.times($0.count))" }
            let collection = controller.collection(ring.nodes[node].place.collection).map { " in \($0.name)" } ?? ""
            return name(node) + collection + (neighbors.isEmpty ? "" : ": " + neighbors.joined(separator: ", "))
        }
        guard let line = ring.lines.first else {
            return "Nothing yet"
        }
        return "Most often between \(name(line.start)) and \(name(line.end))"
    }
}

private struct RingPicture: View {
    private static let iconSize: CGFloat = 26

    let ring: ActivityRing
    let controller: UsageStatisticsController
    let shownNodes: Set<Int>
    /// Otherwise, the shown apps belong to the filter, and nothing moves.
    let isPointedAt: Bool
    let point: (ActivityEvent.Place, Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        GeometryReader { area in
            let circle = Circle(size: area.size)
            ZStack {
                MovingTimeline(isMoving: isTravelling) { time in
                    Canvas { context, _ in
                        draw(in: &context, circle, seconds: time.timeIntervalSinceReferenceDate)
                    }
                }
                .accessibilityHidden(true)
                ForEach(Array(ring.nodes.enumerated()), id: \.element.place) { index, node in
                    icon(index).position(circle.point(at: node.angle))
                }
            }
        }
    }

    private var isTravelling: Bool {
        isPointedAt && !shownNodes.isEmpty && !reducesMotion
    }

    private func icon(_ index: Int) -> some View {
        let place = ring.nodes[index].place
        let isShown = shownNodes.contains(index)
        let isNeighbor = shownNodes.contains { shown in ring.neighbors(of: shown).contains { $0.node == index } }
        let name = controller.name(of: place.app)
        return Button {
            controller.filter.app = controller.filter.app == place.app ? nil : place.app
        } label: {
            Image(nsImage: controller.apps[place.app]?.icon ?? NSImage())
                .resizable()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .scaleEffect(isShown ? 1 + 0.15 * Motion[.lean].strength : 1)
                .opacity(shownNodes.isEmpty || isShown || isNeighbor ? 1 : 0.35)
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHoverAtRest { point(place, $0) }
        .animation(Motion.follow(.highlight), value: isShown)
        .animation(Motion.follow(.highlight), value: isNeighbor)
        .accessibilityLabel(name)
        .accessibilityValue(ring.neighbors(of: index).prefix(3).map { neighbor in
            "\(controller.name(of: ring.nodes[neighbor.node].place.app)) \(neighbor.count)"
        }.joined(separator: ", "))
    }

    private func draw(in context: inout GraphicsContext, _ circle: Circle, seconds: Double) {
        for arc in ring.arcs {
            let path = Path { path in
                path.addArc(
                    center: circle.center,
                    radius: circle.outside,
                    startAngle: .radians(arc.start - .pi / 2),
                    endAngle: .radians(arc.end - .pi / 2),
                    clockwise: false
                )
            }
            context.stroke(path, with: .color(color(arc.collection)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }

        let highest = Double(max(ring.lines.map(\.count).max() ?? 0, 1))
        for line in ring.lines.reversed() {
            let isShown = shownNodes.contains(line.start) || shownNodes.contains(line.end)
            let ends = [line.start, line.end].map { ring.nodes[$0] }
            let curve = circle.curve(from: ends[0].angle, to: ends[1].angle)
            let strength = shownNodes.isEmpty ? 0.42 : isShown ? 0.85 : 0.07
            context.stroke(
                curve.path,
                with: .linearGradient(
                    Gradient(colors: ends.map { color($0.place.collection).opacity(strength) }),
                    startPoint: curve.start,
                    endPoint: curve.end
                ),
                style: StrokeStyle(lineWidth: 1 + 6 * (Double(line.count) / highest).squareRoot(), lineCap: .round)
            )
            if isShown, isTravelling {
                drawTravellers(in: &context, curve, line: line, seconds: seconds)
            }
        }
    }

    /// Dots that go along a line, from the app under the pointer to the other one.
    private func drawTravellers(in context: inout GraphicsContext, _ curve: Curve, line: ActivityRing.Line, seconds: Double) {
        let isForward = shownNodes.contains(line.start)
        for index in 0..<2 {
            let progress = (seconds * 0.55 + Double(index) / 2).truncatingRemainder(dividingBy: 1)
            let position = curve.point(at: isForward ? progress : 1 - progress)
            let dot = CGRect(x: position.x - 2.2, y: position.y - 2.2, width: 4.4, height: 4.4)
            context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.95 * sin(progress * .pi))))
        }
    }

    private func color(_ collection: ActivityKey?) -> Color {
        controller.collection(collection).map { Color($0.color) } ?? Color.primary.opacity(0.35)
    }

    /// The circle that the icons stand on, with a thin one outside for the collections.
    private struct Circle {
        let center: CGPoint
        let radius: CGFloat
        let outside: CGFloat

        init(size: CGSize) {
            center = CGPoint(x: size.width / 2, y: size.height / 2)
            outside = min(size.width, size.height) / 2 - 3
            radius = outside - 26
        }

        func point(at angle: Double, distance: Double? = nil) -> CGPoint {
            let distance = distance ?? radius
            return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
        }

        /// Bends through the middle, so that lines with a similar way come together there.
        func curve(from start: Double, to end: Double) -> Curve {
            let edge = radius - RingPicture.iconSize / 2 - 2
            return Curve(
                start: point(at: start, distance: edge),
                firstPull: point(at: start, distance: edge * 0.3),
                secondPull: point(at: end, distance: edge * 0.3),
                end: point(at: end, distance: edge)
            )
        }
    }

    private struct Curve {
        let start: CGPoint
        let firstPull: CGPoint
        let secondPull: CGPoint
        let end: CGPoint

        var path: Path {
            Path { path in
                path.move(to: start)
                path.addCurve(to: end, control1: firstPull, control2: secondPull)
            }
        }

        func point(at t: Double) -> CGPoint {
            let s = 1 - t
            let weights = [s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t]
            let points = [start, firstPull, secondPull, end]
            return CGPoint(
                x: zip(points, weights).map { $0.x * $1 }.reduce(0, +),
                y: zip(points, weights).map { $0.y * $1 }.reduce(0, +)
            )
        }
    }
}
