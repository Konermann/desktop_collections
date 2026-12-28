import SwiftUI

/// A question whose answers are pictures.
struct PictureChoice<Answer: Hashable>: View {
    let question: String
    let answers: [Answer]
    let chosen: Answer
    let title: (Answer) -> String
    let scene: (Answer) -> PictureScene
    var help: (Answer) -> String = { _ in "" }
    var point: (Answer, Bool) -> Void = { _, _ in }
    let choose: (Answer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(question)
            HStack(spacing: 10) {
                ForEach(answers, id: \.self) { answer in
                    PictureCard(title: title(answer), scene: scene(answer), isChosen: answer == chosen) {
                        point(answer, $0)
                    } choose: {
                        choose(answer)
                    }
                    .accessibilityLabel("\(question): \(title(answer))")
                    .accessibilityHint(help(answer))
                }
            }
        }
    }
}

/// An answer. Its picture moves while somebody points at it.
struct PictureCard: View {
    let title: String
    let scene: PictureScene
    let isChosen: Bool
    let point: (Bool) -> Void
    let choose: () -> Void
    @State private var isPointedAt = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SettingsStyle.boxRadius, style: .continuous)
        Button(action: choose) {
            VStack(spacing: 7) {
                MovingPicture(scene: scene, isPlaying: isPointedAt)
                Text(title)
                    .font(.callout)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 11)
            .background(Color(nsColor: SettingsStyle.boxColor), in: shape)
            .overlay(shape.strokeBorder(Color.accentColor, lineWidth: isChosen ? 2 : 0))
            .pointerLight(shape)
        }
        .buttonStyle(GivingWayButtonStyle(turn: 5))
        .onPointing {
            isPointedAt = $0
            point($0)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Goes on after the pointer has left, until it shows the result again.
private struct MovingPicture: View {
    let scene: PictureScene
    let isPlaying: Bool
    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: start == nil)) { timeline in
            let played = start.map { max(timeline.date.timeIntervalSince($0), 0) } ?? 0
            PictureDrawing(shapes: scene.shapes(at: played.truncatingRemainder(dividingBy: scene.length)))
        }
        .frame(maxWidth: PictureScene.size.width)
        .frame(height: PictureScene.size.height)
        .accessibilityHidden(true)
        .task(id: isPlaying) {
            if isPlaying {
                start = start ?? (reducesMotion ? nil : Date())
            } else if let start {
                let played = Date().timeIntervalSince(start).truncatingRemainder(dividingBy: scene.length)
                try? await Task.sleep(for: .seconds(scene.length - played))
                if !Task.isCancelled {
                    self.start = nil
                }
            }
        }
    }
}

struct PictureDrawing: View {
    let shapes: [PictureShape]

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / PictureScene.size.width, 1)
            context.translateBy(
                x: (size.width - PictureScene.size.width * scale) / 2,
                y: (size.height - PictureScene.size.height * scale) / 2
            )
            context.scaleBy(x: scale, y: scale)
            for shape in shapes where shape.opacity > 0 {
                draw(shape, in: context)
            }
        }
    }

    private func draw(_ shape: PictureShape, in context: GraphicsContext) {
        let color = Color(shape.color).opacity(shape.opacity)
        switch shape.kind {
        case .box(let frame, let radius):
            context.fill(Path(roundedRect: frame, cornerRadius: radius, style: .continuous), with: .color(color))
        case .outline(let frame, let radius, let isDashed):
            context.stroke(
                Path(roundedRect: frame, cornerRadius: radius, style: .continuous),
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.2, dash: isDashed ? [4, 3] : [])
            )
        case .line(let start, let end, let progress):
            var path = Path()
            path.move(to: start)
            let middle = (start.y + end.y) / 2
            path.addCurve(to: end, control1: CGPoint(x: start.x, y: middle), control2: CGPoint(x: end.x, y: middle))
            context.stroke(
                path.trimmedPath(from: 0, to: progress),
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
        case .text(let text, let center):
            context.draw(Text(text).font(.system(size: 10, weight: .medium)).foregroundColor(color), at: center)
        }
    }
}

private extension Color {
    init(_ color: PictureShape.Color) {
        self = switch color {
        case .special: Color(BubbleColor.quickAccess)
        case .firstCollection: Color(BubbleColor.collection(0))
        case .secondCollection: Color(BubbleColor.collection(1))
        case .panel: Color(nsColor: .windowBackgroundColor)
        case .ink: .primary
        }
    }
}
