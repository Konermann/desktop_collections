import SwiftUI

/// Stands for a bubble outside of the page "Collections".
struct BubbleChip: View {
    let title: String
    let color: BubbleColor
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                BubbleDot(color: color, isFilled: isOn)
                Text(title).lineLimit(1)
            }
            .padding(.horizontal, 11)
            .frame(height: 27)
            .background(isOn ? Color(color).opacity(0.24) : Color.primary.opacity(0.06), in: Capsule())
            .pointerLight(Capsule(), color: NSColor(Color(color)))
        }
        .buttonStyle(.givingWay)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct BubbleDot: View {
    let color: BubbleColor
    var isFilled = true

    var body: some View {
        Circle()
            .fill(Color(color).opacity(isFilled ? 1 : 0))
            .overlay(Circle().strokeBorder(Color(color), lineWidth: 1.5))
            .frame(width: 9, height: 9)
            .accessibilityHidden(true)
    }
}

extension Color {
    init(_ color: BubbleColor) {
        let parts = color.components
        self.init(red: Double(parts.x), green: Double(parts.y), blue: Double(parts.z))
    }
}
