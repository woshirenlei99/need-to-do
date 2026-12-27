import SwiftUI

struct GemShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.36))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.36))
        path.closeSubpath()
        return path
    }
}

/// A small square tile holding a faceted, colour-coded numbered gem.
@MainActor
struct PriorityGem: View {
    let priority: Int
    var size: CGFloat = 30

    var body: some View {
        let theme = PriorityPalette.theme(for: priority)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(theme.softColor)
            GemShape()
                .fill(
                    LinearGradient(
                        colors: [theme.color, theme.deepColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size * 0.70, height: size * 0.86)
            GemShape()
                .fill(Color.white.opacity(0.20))
                .frame(width: size * 0.27, height: size * 0.36)
                .offset(x: -size * 0.10, y: -size * 0.11)
            Text("\(priority)")
                .font(.system(size: max(10, size * 0.44), weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .shadow(color: Color.black.opacity(0.28), radius: 1, x: 0, y: 1)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("优先级 \(priority)，\(theme.name)")
    }
}

@MainActor
struct TagChip: View {
    let name: String
    let colorHex: String
    var compact: Bool = true

    private var tagColor: Color {
        Color(hex: colorHex)
    }

    var body: some View {
        HStack(spacing: compact ? 4 : 5) {
            Circle()
                .fill(tagColor)
                .frame(width: compact ? 5 : 6, height: compact ? 5 : 6)
            Text(name)
                .font(.system(size: compact ? 10 : 12, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .foregroundStyle(Color.ink)
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 3 : 5)
        .background(
            Capsule(style: .continuous)
                .fill(tagColor.opacity(0.15))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(tagColor.opacity(0.22), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct TagsInlineView: View {
    let tags: [TagDefinition]
    var limit: Int = 2
    var compact: Bool = true

    var body: some View {
        if !tags.isEmpty {
            HStack(spacing: 4) {
                ForEach(Array(tags.prefix(limit))) { tag in
                    TagChip(name: tag.name, colorHex: tag.colorHex, compact: compact)
                }
                if tags.count > limit {
                    Text("+\(tags.count - limit)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                }
            }
        }
    }
}

@MainActor
struct PriorityLegendView: View {
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(PriorityPalette.priorities, id: \.self) { priority in
                    let theme = PriorityPalette.theme(for: priority)
                    HStack(spacing: 5) {
                        PriorityGem(priority: priority, size: 20)
                        Text("P\(priority) \(theme.name)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

@MainActor
struct ToastBanner: View {
    let toast: ToastMessage
    let onAction: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(hex: "FFB18F"))
            Text(toast.text)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if let actionTitle = toast.actionTitle {
                Button(actionTitle, action: onAction)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: "FFD2BC"))
                    .buttonStyle(.plain)
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提示")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: "232820"))
                .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 8)
        )
        .padding(.horizontal, 16)
    }
}

@MainActor
struct EmptyHint: View {
    let icon: String
    let text: String
    var tint: Color = .secondaryInk

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(tint)
    }
}
