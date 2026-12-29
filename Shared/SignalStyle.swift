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
