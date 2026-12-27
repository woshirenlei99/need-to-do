import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: String, alpha: CGFloat = 1) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)

        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let opacity: CGFloat

        switch cleaned.count {
        case 6:
            red = CGFloat((value & 0xFF0000) >> 16) / 255
            green = CGFloat((value & 0x00FF00) >> 8) / 255
            blue = CGFloat(value & 0x0000FF) / 255
            opacity = alpha
        case 8:
            red = CGFloat((value & 0xFF000000) >> 24) / 255
            green = CGFloat((value & 0x00FF0000) >> 16) / 255
            blue = CGFloat((value & 0x0000FF00) >> 8) / 255
            opacity = CGFloat(value & 0x000000FF) / 255
        default:
            red = 0
            green = 0
            blue = 0
            opacity = alpha
        }
        self.init(red: red, green: green, blue: blue, alpha: opacity)
    }
}

extension Color {
    init(hex: String, alpha: Double = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: CGFloat(alpha)))
    }

    /// `fileprivate` (not `private`) because `PriorityPalette` below also uses it.
    fileprivate static func adaptive(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let appBackground = Color.adaptive(light: "F4F0E7", dark: "121310")
    static let surface = Color.adaptive(light: "FFFDF8", dark: "1D1F1B")
    static let surfaceRaised = Color.adaptive(light: "FFFFFF", dark: "262923")
    static let ink = Color.adaptive(light: "20251F", dark: "F3F0E7")
    static let secondaryInk = Color.adaptive(light: "61675F", dark: "B7B8AE")
    static let tertiaryInk = Color.adaptive(light: "8B9087", dark: "888C82")
    static let hairline = Color.adaptive(light: "E3DDD0", dark: "353831")
    static let brand = Color.adaptive(light: "C8532E", dark: "F18A63")
    static let brandSoft = Color.adaptive(light: "F9E5D9", dark: "3E2A1F")
    static let success = Color.adaptive(light: "1B8268", dark: "4BC7A0")
    static let danger = Color.adaptive(light: "C13E45", dark: "FF7B80")
    static let warning = Color.adaptive(light: "A86417", dark: "F0B25C")
}

struct PriorityTheme: Identifiable {
    let priority: Int
    let name: String
    let color: Color
    let deepColor: Color
    let softColor: Color

    var id: Int { priority }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [color, deepColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

enum PriorityPalette {
    static let priorities = [5, 4, 3, 2, 1]

    static let themes: [PriorityTheme] = [
        PriorityTheme(
            priority: 5,
            name: "紧要",
            color: Color(hex: "CC423D"),
            deepColor: Color(hex: "9F2E31"),
            softColor: Color.adaptive(light: "FBE5E2", dark: "3C2423")
        ),
        PriorityTheme(
            priority: 4,
            name: "重要",
            color: Color(hex: "C97516"),
            deepColor: Color(hex: "9A5510"),
            softColor: Color.adaptive(light: "FCECD7", dark: "3D2E1E")
        ),
        PriorityTheme(
            priority: 3,
            name: "常规",
            color: Color(hex: "17846D"),
            deepColor: Color(hex: "10624F"),
            softColor: Color.adaptive(light: "DFF3EC", dark: "1E332C")
        ),
        PriorityTheme(
            priority: 2,
            name: "从容",
            color: Color(hex: "3268C4"),
            deepColor: Color(hex: "254E98"),
            softColor: Color.adaptive(light: "E4EDFB", dark: "1E2B3D")
        ),
        PriorityTheme(
            priority: 1,
            name: "随手",
            color: Color(hex: "7350B8"),
            deepColor: Color(hex: "563891"),
            softColor: Color.adaptive(light: "EEE7F9", dark: "2D2540")
        )
    ]

    static func theme(for priority: Int) -> PriorityTheme {
        themes.first { $0.priority == priority } ?? themes[2]
    }
}

enum AppMetrics {
    static let pagePadding: CGFloat = 16
    static let cardRadius: CGFloat = 18
    static let sectionRadius: CGFloat = 22
    static let compactGap: CGFloat = 8
    static let regularGap: CGFloat = 14
}

extension View {
    func paperSurface(
        cornerRadius: CGFloat = AppMetrics.cardRadius,
        fill: Color = .surface,
        stroke: Color = .hairline
    ) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
                    .shadow(color: Color.black.opacity(0.05), radius: 12, x: 0, y: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(stroke, lineWidth: 1)
            )
    }
}

struct SoftPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
