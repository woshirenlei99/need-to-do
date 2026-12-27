import Foundation
import SwiftUI

/// Layout constants shared by the day-view priority lanes and task cards.
enum DayLaneMetrics {
    /// Fixed width of every task card inside the horizontal day lanes.
    static let taskCardWidth: CGFloat = 184
    /// The x coordinate (in card-local coordinates) at which a drop switches
    /// from "insert before" to "insert after".
    static let cardMidpointX: CGFloat = taskCardWidth / 2
    static let cardSpacing: CGFloat = 10
    static let laneSpacing: CGFloat = 12
    static let laneInset: CGFloat = 12
    static let laneRadius: CGFloat = AppMetrics.sectionRadius
    static let cardRadius: CGFloat = 16
    static let emptyPlaceholderWidth: CGFloat = 212
    static let emptyPlaceholderMinHeight: CGFloat = 104
    static let trailingDropWidth: CGFloat = 54
    static let trailingDropMinHeight: CGFloat = 104

    /// `true` when a drop at `locationX` (in card-local points) should insert
    /// the dragged card after the target card instead of before it.
    static func dropIsAfter(locationX: CGFloat) -> Bool {
        locationX > cardMidpointX
    }
}

/// Decodes the plain-text drag payload produced by `.draggable(task.id.uuidString)`.
enum LaneDropPayload {
    /// Returns the first valid UUID in `items`, or `nil` when the payload is
    /// not a UUID string. Drop handlers return `false` for `nil`, so unrelated
    /// text drops are rejected.
    static func taskID(from items: [String]) -> UUID? {
        guard let raw = items.first else { return nil }
        return UUID(uuidString: raw)
    }
}

// MARK: - Section heading

/// The quiet heading above the five priority bands.
@MainActor
struct LaneSectionHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Capsule(style: .continuous)
                    .fill(Color.brand)
                    .frame(width: 4, height: 18)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.ink)
            }
            Text(subtitle)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Counts and headers

/// A small capsule showing how many pending tasks a lane currently holds.
@MainActor
struct LaneCountBadge: View {
    let count: Int
    let tint: Color

    var body: some View {
        Text("\(count) 项")
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.ink.opacity(0.84))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.surface.opacity(0.76))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(tint.opacity(0.24), lineWidth: 1)
            )
            .accessibilityLabel("\(count) 项待办")
    }
}

/// Header of one priority band: gem, name, P-number, count and an add button.
@MainActor
struct PriorityLaneHeader: View {
    let theme: PriorityTheme
    let count: Int
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            PriorityGem(priority: theme.priority, size: 26)
            Text(theme.name)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.ink)
                .lineLimit(1)
            Text("P\(theme.priority)")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.secondaryInk)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.surface.opacity(0.62))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(theme.color.opacity(0.24), lineWidth: 1)
                )
                .accessibilityHidden(true)
            LaneCountBadge(count: count, tint: theme.color)
            Spacer(minLength: 4)
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(theme.gradient))
                    .shadow(color: theme.color.opacity(0.26), radius: 4, x: 0, y: 2)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("新建\(theme.name)优先级任务")
        }
    }
}

/// Header of the independent permanent-task section.
@MainActor
struct PermanentLaneHeader: View {
    let count: Int
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.brandSoft)
                    Image(systemName: "pin.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.brand)
                }
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

                Text("常驻任务")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                LaneCountBadge(count: count, tint: .brand)
                Spacer(minLength: 4)
                Button(action: onAdd) {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Color.brand)
                            .accessibilityHidden(true)
                        Text("添加")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.ink)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.brandSoft)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.brand.opacity(0.28), lineWidth: 1)
                    )
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(SoftPressButtonStyle())
                .accessibilityLabel("添加常驻任务")
            }
            Text("每天出现 · 完成当天隐藏 · 次日恢复")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 36)
                .accessibilityLabel("常驻任务说明：每天出现，完成当天隐藏，次日恢复")
        }
    }
}

// MARK: - Drop targets for empty space

/// Dashed placeholder shown when a lane has no pending tasks. It is both a
/// button (tap to create) and a drop destination (the caller adds the drop
/// modifier on top of it).
@MainActor
struct LanePlaceholderButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let isTargeted: Bool
    let action: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DayLaneMetrics.cardRadius, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(isTargeted ? tint : Color.secondaryInk)
            .frame(width: DayLaneMetrics.emptyPlaceholderWidth)
            .frame(minHeight: DayLaneMetrics.emptyPlaceholderMinHeight)
            .background(
                shape.fill(Color.surface.opacity(isTargeted ? 0.9 : 0.46))
            )
            .overlay(
                shape.strokeBorder(
                    tint.opacity(isTargeted ? 0.95 : 0.36),
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.2, dash: [6, 5])
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel(title)
        .accessibilityHint("点按可新建任务，也可以把卡片拖到这里")
    }
}

/// A slim dashed slot after the last card of a non-empty lane so cards can be
/// appended to the end of that lane. The caller adds the `.dropDestination`.
@MainActor
struct LaneTrailingDropSlot: View {
    /// The short name appended to "拖到" and used as the accessibility target.
    let title: String
    let tint: Color
    let isTargeted: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DayLaneMetrics.cardRadius, style: .continuous)
    }

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 12, weight: .bold))
                .accessibilityHidden(true)
            Text("拖到\(title)")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(isTargeted ? tint : Color.secondaryInk.opacity(0.86))
        .frame(width: DayLaneMetrics.trailingDropWidth)
        .frame(minHeight: DayLaneMetrics.trailingDropMinHeight)
        .background(
            shape.fill(Color.surface.opacity(isTargeted ? 0.74 : 0.26))
        )
        .overlay(
            shape.strokeBorder(
                tint.opacity(isTargeted ? 0.9 : 0.28),
                style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.2, dash: [5, 5])
            )
        )
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("拖到这里，放到\(title)")
    }
}
