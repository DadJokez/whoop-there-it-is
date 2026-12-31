import SwiftUI

enum SignalStyle {
    static let background = Color(red: 0.067, green: 0.087, blue: 0.10)
    static let panel = Color(red: 0.105, green: 0.131, blue: 0.146)
    static let divider = Color.white.opacity(0.10)
    static let muted = Color(red: 0.66, green: 0.72, blue: 0.74)
    static let green = Color(red: 0.76, green: 0.93, blue: 0.57)
    static let blue = Color(red: 0.64, green: 0.79, blue: 0.97)
    static let amber = Color(red: 0.98, green: 0.77, blue: 0.52)
}

struct SignalLabel: View {
    let text: String
    var color = SignalStyle.muted

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .tracking(1.3)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

struct SignalValue: View {
    let value: String
    let label: String
    var color: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(label)
                .font(.caption2)
                .foregroundStyle(SignalStyle.muted)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The center is a comparison with the wearer's own history, not a target.
struct RecoveryScale: View {
    let score: Int

    var body: some View {
        GeometryReader { proxy in
            let width = max(0, proxy.size.width - 12)
            let location = width * CGFloat(min(100, max(0, score))) / 100
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15)).frame(height: 4)
                Capsule().fill(SignalStyle.green.opacity(0.7))
                    .frame(width: abs(location - width / 2), height: 4)
                    .offset(x: min(location, width / 2) + 6)
                Capsule().fill(SignalStyle.muted).frame(width: 2, height: 12).offset(x: width / 2 + 5)
                Circle().fill(SignalStyle.green).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(SignalStyle.panel, lineWidth: 1.5))
                    .offset(x: location)
            }
            .frame(height: proxy.size.height)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}
