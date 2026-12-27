import SwiftUI
import UIKit

extension Color {
    /// Foreground color for content drawn on top of a `Color.brand` fill.
    /// Light mode gets white on the deep terracotta brand, while dark mode uses
    /// a dark brown so the lighter dark-mode brand still has readable contrast.
    static let onBrand = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: "2B1409") : UIColor.white
    })
}

/// A warm-paper card with a small section title. Shared by the task editor and
/// the calendar slot picker so both sheets keep the same visual language.
@MainActor
struct EditorCard<Content: View>: View {
    let title: String
    let systemImage: String
    private let content: Content

    init(title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.brand)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Spacer(minLength: 0)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface()
    }
}

/// An hourly boundary menu field. Options are formatted as "00:00" … "23:00"
/// (start) or "01:00" … "24:00" (end); no minute-level choices are offered.
@MainActor
struct HourMenuField: View {
    let title: String
    @Binding var hour: Int
    let hours: [Int]
    var accessibilityTitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
            Menu {
                ForEach(hours, id: \.self) { candidate in
                    Button {
                        hour = candidate
                    } label: {
                        if candidate == hour {
                            Label(PlannerFormat.hourLabel(candidate), systemImage: "checkmark")
                        } else {
                            Text(PlannerFormat.hourLabel(candidate))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(PlannerFormat.hourLabel(hour))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.ink)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.secondaryInk)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.hairline, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .accessibilityLabel(accessibilityTitle ?? "\(title)时间")
            .accessibilityValue(PlannerFormat.hourLabel(hour))
            .accessibilityHint("点按选择整点时间")
        }
        .frame(maxWidth: .infinity)
    }
}
