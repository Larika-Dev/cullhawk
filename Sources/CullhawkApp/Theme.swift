import CullhawkCore
import SwiftUI

enum Theme {
    /// Hawk amber.
    static let accent = Color(red: 0.96, green: 0.62, blue: 0.18)
    static let pick = Color(red: 0.24, green: 0.78, blue: 0.42)
    static let reject = Color(red: 0.92, green: 0.30, blue: 0.26)
    static let warning = Color(red: 0.98, green: 0.68, blue: 0.20)

    static let snappy = Animation.snappy(duration: 0.22)
    static let smooth = Animation.smooth(duration: 0.35)
    static let bouncy = Animation.spring(response: 0.38, dampingFraction: 0.72)
}

extension Decision {
    var title: String {
        switch self {
        case .pick: "Pick"
        case .alternate: "Alternate"
        case .reject: "Reject"
        }
    }

    var pluralTitle: String {
        switch self {
        case .pick: "Picks"
        case .alternate: "Alternates"
        case .reject: "Rejects"
        }
    }

    var symbol: String {
        switch self {
        case .pick: "checkmark.circle.fill"
        case .alternate: "circle.dashed"
        case .reject: "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .pick: Theme.pick
        case .alternate: .secondary
        case .reject: Theme.reject
        }
    }

    /// The key that sets it, shown in menus and help.
    var key: KeyEquivalent {
        switch self {
        case .pick: "p"
        case .alternate: "u"
        case .reject: "x"
        }
    }
}

extension Issue {
    var symbol: String {
        switch self {
        case .unreadable: "exclamationmark.triangle"
        case .blurry, .soft: "camera.aperture"
        case .motionBlur: "wind"
        case .faceOutOfFocus, .subjectOutOfFocus: "scope"
        case .eyesClosed, .eyesHalfClosed: "eye.slash"
        case .overexposed, .highlightsClipped, .faceOverexposed: "sun.max"
        case .underexposed, .faceUnderexposed: "moon"
        case .faceCutOff: "crop"
        case .lowContrast: "circle.lefthalf.filled"
        case .noisy: "aqi.medium"
        case .tiltedHorizon: "level"
        case .utilityShot: "doc.text"
        }
    }

    var color: Color { severity == .reject ? Theme.reject : Theme.warning }

    var title: String { label.prefix(1).uppercased() + label.dropFirst() }
}

/// A small rounded tag, e.g. an issue or a score.
struct Chip: View {
    let text: String
    var symbol: String?
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
    }
}

/// Lays children out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for (index, origin) in rows.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, widest, y + rowHeight)
    }
}
