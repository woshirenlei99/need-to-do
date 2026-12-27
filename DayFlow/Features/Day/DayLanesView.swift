import Foundation
import SwiftData
import SwiftUI

/// The day screen's horizontal lane board.
///
/// The top part is five stacked priority bands (P5 → P1). Each band scrolls
/// horizontally and shows only pending dated tasks for `date`, in the manual
/// order produced by `TaskRepository.laneTasks`. The bottom part is an
/// independent permanent-task lane. This view has no vertical `ScrollView` of
/// its own: it is meant to live inside the day screen's outer vertical scroll
/// view, and it applies the page's horizontal padding itself.
///
/// Dragging:
/// - Cards are `.draggable(task.id.uuidString)` and are themselves drop
///   destinations. Dropping on the left/right half of a card calls
///   `repository.moveTask(relativeTo:after:on:)`; across bands that also
///   changes the dragged task's priority.
/// - A band's header, background and trailing slot accept drops and call
///   `repository.moveTaskToEnd(priority:on:)` (or `movePermanentToEnd`).
/// - Permanent cards reorder with `movePermanent(relativeTo:after:)`.
///
/// Completion and edit always go through the parent callbacks so the parent
/// can own the undo toast; deletion and reordering go straight to the shared
/// `TaskRepository` from the environment.
@MainActor
struct DayLanesView: View {
    let date: Date
    let tasks: [PlannerTask]
    let permanentTasks: [PermanentTask]
    let tagDefinitions: [TagDefinition]
    let onAddScheduled: (Int) -> Void
    let onAddPermanent: () -> Void
    let onEditScheduled: (PlannerTask) -> Void
    let onEditPermanent: (PermanentTask) -> Void
    let onCompleteScheduled: (PlannerTask) -> Void
    let onCompletePermanent: (PermanentTask) -> Void

    @Environment(TaskRepository.self) private var repository
    @Environment(\.colorScheme) private var colorScheme

    @State private var targetedScheduledCardID: UUID?
    /// Band-level drop target (header or background of a priority band).
    @State private var targetedScheduledLanePriority: Int?
    /// Inner "append" drop target (placeholder or trailing slot) of a band.
    /// Kept separate from the band-level state so moving from the trailing
    /// slot to the band background never flashes the highlight off.
    @State private var targetedScheduledAuxPriority: Int?
    @State private var targetedPermanentCardID: UUID?
    /// Band-level drop target of the permanent lane (header or background).
    @State private var targetedPermanentLane = false
    /// Placeholder / trailing slot of the permanent lane.
    @State private var targetedPermanentAux = false

    /// Bumped after a drop or a deletion. `body` reads it so the lanes refresh
    /// even when SwiftUI decides the incoming arrays did not change.
    @State private var laneRevision = 0

    init(
        date: Date,
        tasks: [PlannerTask],
        permanentTasks: [PermanentTask],
        tagDefinitions: [TagDefinition],
        onAddScheduled: @escaping (Int) -> Void,
        onAddPermanent: @escaping () -> Void,
        onEditScheduled: @escaping (PlannerTask) -> Void,
        onEditPermanent: @escaping (PermanentTask) -> Void,
        onCompleteScheduled: @escaping (PlannerTask) -> Void,
        onCompletePermanent: @escaping (PermanentTask) -> Void
    ) {
        self.date = date
        self.tasks = tasks
        self.permanentTasks = permanentTasks
        self.tagDefinitions = tagDefinitions
        self.onAddScheduled = onAddScheduled
        self.onAddPermanent = onAddPermanent
        self.onEditScheduled = onEditScheduled
        self.onEditPermanent = onEditPermanent
        self.onCompleteScheduled = onCompleteScheduled
        self.onCompletePermanent = onCompletePermanent
    }

    // MARK: - Body

    var body: some View {
        let _ = laneRevision
        VStack(alignment: .leading, spacing: DayLaneMetrics.laneSpacing) {
            LaneSectionHeading(
                title: "优先级分区",
                subtitle: "长按卡片拖动：同区调整顺序，拖到其他区域即改优先级"
            )
            .padding(.bottom, 1)

            ForEach(PriorityPalette.priorities, id: \.self) { priority in
                scheduledLane(priority: priority)
            }

            permanentSection
                .padding(.top, 6)
        }
        .padding(.horizontal, AppMetrics.pagePadding)
        .padding(.vertical, 2)
    }

    // MARK: - Live data

    /// SwiftData nils out `modelContext` the moment a model is deleted, yet the
    /// parent's `@Query` array can still carry that reference for one render
    /// pass. Reading a persisted attribute on such an instance traps, so the
    /// incoming arrays are sanitised before any lane helper touches them.
    private var liveScheduledTasks: [PlannerTask] {
        tasks.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    private var livePermanentTasks: [PermanentTask] {
        permanentTasks.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    /// Pending permanent tasks for the selected day in manual order. Completed
    /// ones are hidden for the rest of `date` and return on the next day.
    private var visiblePermanentTasks: [PermanentTask] {
        repository.sortedPermanentTasks(livePermanentTasks).filter { !$0.isCompleted(on: date) }
    }

    // MARK: - Priority lanes

    private func scheduledLane(priority: Int) -> some View {
        let theme = PriorityPalette.theme(for: priority)
        let laneItems = repository.laneTasks(liveScheduledTasks, priority: priority, on: date)
        let isLaneTargeted = targetedScheduledLanePriority == priority
            || targetedScheduledAuxPriority == priority
        let cardHighlighted = laneItems.contains { $0.id == targetedScheduledCardID }
        // A hovered card gets the strong card highlight; the whole band only
        // lights up when the drop would land on the band itself (header,
        // background or the trailing slot).
        let showsLaneHighlight = isLaneTargeted && !cardHighlighted

        return VStack(alignment: .leading, spacing: 10) {
            PriorityLaneHeader(
                theme: theme,
                count: laneItems.count,
                onAdd: { onAddScheduled(priority) }
            )
            .padding(.horizontal, DayLaneMetrics.laneInset)
            .padding(.top, DayLaneMetrics.laneInset)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: DayLaneMetrics.cardSpacing) {
                    if laneItems.isEmpty {
                        emptyScheduledDropTarget(
                            priority: priority,
                            theme: theme,
                            isTargeted: showsLaneHighlight
                        )
                    } else {
                        ForEach(laneItems, id: \.id) { task in
                            scheduledCard(task)
                        }
                        trailingScheduledDropTarget(
                            priority: priority,
                            theme: theme,
                            isTargeted: showsLaneHighlight
                        )
                    }
                }
                .padding(.horizontal, DayLaneMetrics.laneInset)
                .padding(.top, 8)
                .padding(.bottom, DayLaneMetrics.laneInset)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(laneBackground(theme: theme, isTargeted: showsLaneHighlight))
        .contentShape(RoundedRectangle(cornerRadius: DayLaneMetrics.laneRadius, style: .continuous))
        .dropDestination(for: String.self) { items, _ in
            dropOnScheduledLaneEnd(items: items, priority: priority)
        } isTargeted: { targeted in
            setScheduledLaneTargeted(priority, isTargeted: targeted)
        }
    }

    private func scheduledCard(_ task: PlannerTask) -> some View {
        TaskCardView(
            task: task,
            tags: TagCatalog.definitions(for: task.tagIDSet, in: tagDefinitions),
            onToggleComplete: { onCompleteScheduled(task) },
            onEdit: { onEditScheduled(task) },
            isDropTarget: targetedScheduledCardID == task.id,
            onDelete: { removeScheduled(task) }
        )
        .draggable(task.id.uuidString)
        .dropDestination(for: String.self) { items, location in
            dropOnScheduledCard(items: items, location: location, target: task)
        } isTargeted: { targeted in
            setScheduledCardTargeted(task.id, isTargeted: targeted)
        }
    }

    private func emptyScheduledDropTarget(
        priority: Int,
        theme: PriorityTheme,
        isTargeted: Bool
    ) -> some View {
        LanePlaceholderButton(
            title: "拖到这里 · + 新建",
            systemImage: "plus.circle",
            tint: theme.color,
            isTargeted: isTargeted,
            action: { onAddScheduled(priority) }
        )
        .dropDestination(for: String.self) { items, _ in
            dropOnScheduledLaneEnd(items: items, priority: priority)
        } isTargeted: { targeted in
            setScheduledAuxTargeted(priority, isTargeted: targeted)
        }
    }

    private func trailingScheduledDropTarget(
        priority: Int,
        theme: PriorityTheme,
        isTargeted: Bool
    ) -> some View {
        LaneTrailingDropSlot(
            title: "末尾",
            tint: theme.color,
            isTargeted: isTargeted
        )
        .dropDestination(for: String.self) { items, _ in
            dropOnScheduledLaneEnd(items: items, priority: priority)
        } isTargeted: { targeted in
            setScheduledAuxTargeted(priority, isTargeted: targeted)
        }
    }

    // MARK: - Permanent lane

    private var permanentSection: some View {
        let visible = visiblePermanentTasks
        let isLaneTargeted = targetedPermanentLane || targetedPermanentAux
        let cardHighlighted = visible.contains { $0.id == targetedPermanentCardID }
        let showsLaneHighlight = isLaneTargeted && !cardHighlighted

        return VStack(alignment: .leading, spacing: 10) {
            PermanentLaneHeader(count: visible.count, onAdd: onAddPermanent)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: DayLaneMetrics.cardSpacing) {
                    if visible.isEmpty {
                        permanentEmptyDropTarget(isTargeted: showsLaneHighlight)
                    } else {
                        ForEach(visible, id: \.id) { task in
                            permanentCard(task)
                        }
                        permanentTrailingDropTarget(isTargeted: showsLaneHighlight)
                    }
                }
                .padding(.horizontal, DayLaneMetrics.laneInset)
                .padding(.top, 8)
                .padding(.bottom, DayLaneMetrics.laneInset)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(permanentLaneBackground(isTargeted: showsLaneHighlight))
            .contentShape(RoundedRectangle(cornerRadius: DayLaneMetrics.laneRadius, style: .continuous))
            .dropDestination(for: String.self) { items, _ in
                dropOnPermanentLaneEnd(items: items)
            } isTargeted: { targeted in
                setPermanentLaneTargeted(isTargeted: targeted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            dropOnPermanentLaneEnd(items: items)
        } isTargeted: { targeted in
            setPermanentLaneTargeted(isTargeted: targeted)
        }
    }

    private func permanentCard(_ task: PermanentTask) -> some View {
        PermanentTaskCardView(
            task: task,
            tags: TagCatalog.definitions(for: task.tagIDSet, in: tagDefinitions),
            onToggleComplete: { onCompletePermanent(task) },
            onEdit: { onEditPermanent(task) },
            isDropTarget: targetedPermanentCardID == task.id,
            onDelete: { removePermanent(task) }
        )
        .draggable(task.id.uuidString)
        .dropDestination(for: String.self) { items, location in
            dropOnPermanentCard(items: items, location: location, target: task)
        } isTargeted: { targeted in
            setPermanentCardTargeted(task.id, isTargeted: targeted)
        }
    }

    private func permanentEmptyDropTarget(isTargeted: Bool) -> some View {
        LanePlaceholderButton(
            title: "暂无待办常驻 · + 新建",
            systemImage: "plus.circle",
            tint: .brand,
            isTargeted: isTargeted,
            action: onAddPermanent
        )
        .dropDestination(for: String.self) { items, _ in
            dropOnPermanentLaneEnd(items: items)
        } isTargeted: { targeted in
            setPermanentAuxTargeted(isTargeted: targeted)
        }
    }

    private func permanentTrailingDropTarget(isTargeted: Bool) -> some View {
        LaneTrailingDropSlot(
            title: "末尾",
            tint: .brand,
            isTargeted: isTargeted
        )
        .dropDestination(for: String.self) { items, _ in
            dropOnPermanentLaneEnd(items: items)
        } isTargeted: { targeted in
            setPermanentAuxTargeted(isTargeted: targeted)
        }
    }

    // MARK: - Lane chrome

    private func laneBackground(theme: PriorityTheme, isTargeted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: DayLaneMetrics.laneRadius, style: .continuous)
        return ZStack {
            shape.fill(theme.softColor)
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.035 : 0.26),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        .overlay(
            shape.strokeBorder(
                isTargeted ? theme.color : theme.color.opacity(colorScheme == .dark ? 0.46 : 0.22),
                lineWidth: isTargeted ? 2.5 : 1
            )
        )
        .shadow(
            color: isTargeted
                ? theme.color.opacity(0.3)
                : Color.black.opacity(colorScheme == .dark ? 0.24 : 0.045),
            radius: isTargeted ? 14 : 10,
            x: 0,
            y: isTargeted ? 5 : 4
        )
        .animation(.easeOut(duration: 0.16), value: isTargeted)
    }

    private func permanentLaneBackground(isTargeted: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: DayLaneMetrics.laneRadius, style: .continuous)
        return ZStack {
            shape.fill(Color.brandSoft)
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.surface.opacity(colorScheme == .dark ? 0.22 : 0.4),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        .overlay(
            shape.strokeBorder(
                isTargeted ? Color.brand : Color.brand.opacity(colorScheme == .dark ? 0.44 : 0.2),
                lineWidth: isTargeted ? 2.5 : 1
            )
        )
        .shadow(
            color: isTargeted
                ? Color.brand.opacity(0.28)
                : Color.black.opacity(colorScheme == .dark ? 0.24 : 0.045),
            radius: isTargeted ? 14 : 10,
            x: 0,
            y: isTargeted ? 5 : 4
        )
        .animation(.easeOut(duration: 0.16), value: isTargeted)
    }

    // MARK: - Drop actions

    /// Drop on a scheduled card. The left half of the card inserts before it
    /// and the right half inserts after it. Cross-band targets also change the
    /// dragged task's priority because `moveTask` adopts the target's priority.
    private func dropOnScheduledCard(
        items: [String],
        location: CGPoint,
        target: PlannerTask
    ) -> Bool {
        guard let draggedID = LaneDropPayload.taskID(from: items) else { return false }
        if draggedID == target.id {
            withAnimation(.easeOut(duration: 0.14)) { clearScheduledTargets() }
            return true
        }
        let after = DayLaneMetrics.dropIsAfter(locationX: location.x)
        var moved = false
        withAnimation(.snappy(duration: 0.26)) {
            moved = repository.moveTask(
                draggedID,
                relativeTo: target.id,
                after: after,
                on: date
            )
            if moved { clearScheduledTargets() }
        }
        if moved { laneRevision += 1 }
        return moved
    }

    /// Drop on a band's header, background, placeholder or trailing slot.
    private func dropOnScheduledLaneEnd(items: [String], priority: Int) -> Bool {
        guard let draggedID = LaneDropPayload.taskID(from: items) else { return false }
        var moved = false
        withAnimation(.snappy(duration: 0.26)) {
            moved = repository.moveTaskToEnd(draggedID, priority: priority, on: date)
            if moved { clearScheduledTargets() }
        }
        if moved { laneRevision += 1 }
        return moved
    }

    private func dropOnPermanentCard(
        items: [String],
        location: CGPoint,
        target: PermanentTask
    ) -> Bool {
        guard let draggedID = LaneDropPayload.taskID(from: items) else { return false }
        if draggedID == target.id {
            withAnimation(.easeOut(duration: 0.14)) { clearPermanentTargets() }
            return true
        }
        let after = DayLaneMetrics.dropIsAfter(locationX: location.x)
        var moved = false
        withAnimation(.snappy(duration: 0.26)) {
            moved = repository.movePermanent(draggedID, relativeTo: target.id, after: after)
            if moved { clearPermanentTargets() }
        }
        if moved { laneRevision += 1 }
        return moved
    }

    /// Drop on the permanent lane's header, background, placeholder or
    /// trailing slot.
    private func dropOnPermanentLaneEnd(items: [String]) -> Bool {
        guard let draggedID = LaneDropPayload.taskID(from: items) else { return false }
        var moved = false
        withAnimation(.snappy(duration: 0.26)) {
            moved = repository.movePermanentToEnd(draggedID)
            if moved { clearPermanentTargets() }
        }
        if moved { laneRevision += 1 }
        return moved
    }

    // MARK: - Highlight state

    private func setScheduledCardTargeted(_ id: UUID, isTargeted: Bool) {
        if isTargeted {
            guard targetedScheduledCardID != id else { return }
            withAnimation(.easeOut(duration: 0.14)) { targetedScheduledCardID = id }
        } else if targetedScheduledCardID == id {
            withAnimation(.easeOut(duration: 0.14)) { targetedScheduledCardID = nil }
        }
    }

    private func setScheduledLaneTargeted(_ priority: Int, isTargeted: Bool) {
        if isTargeted {
            guard targetedScheduledLanePriority != priority else { return }
            withAnimation(.easeOut(duration: 0.14)) { targetedScheduledLanePriority = priority }
        } else if targetedScheduledLanePriority == priority {
            withAnimation(.easeOut(duration: 0.14)) { targetedScheduledLanePriority = nil }
        }
    }

    private func setScheduledAuxTargeted(_ priority: Int, isTargeted: Bool) {
        if isTargeted {
            guard targetedScheduledAuxPriority != priority else { return }
            withAnimation(.easeOut(duration: 0.14)) { targetedScheduledAuxPriority = priority }
        } else if targetedScheduledAuxPriority == priority {
            withAnimation(.easeOut(duration: 0.14)) { targetedScheduledAuxPriority = nil }
        }
    }

    private func setPermanentCardTargeted(_ id: UUID, isTargeted: Bool) {
        if isTargeted {
            guard targetedPermanentCardID != id else { return }
            withAnimation(.easeOut(duration: 0.14)) { targetedPermanentCardID = id }
        } else if targetedPermanentCardID == id {
            withAnimation(.easeOut(duration: 0.14)) { targetedPermanentCardID = nil }
        }
    }

    private func setPermanentLaneTargeted(isTargeted: Bool) {
        guard targetedPermanentLane != isTargeted else { return }
        withAnimation(.easeOut(duration: 0.14)) { targetedPermanentLane = isTargeted }
    }

    private func setPermanentAuxTargeted(isTargeted: Bool) {
        guard targetedPermanentAux != isTargeted else { return }
        withAnimation(.easeOut(duration: 0.14)) { targetedPermanentAux = isTargeted }
    }

    private func clearScheduledTargets() {
        targetedScheduledCardID = nil
        targetedScheduledLanePriority = nil
        targetedScheduledAuxPriority = nil
    }

    private func clearPermanentTargets() {
        targetedPermanentCardID = nil
        targetedPermanentLane = false
        targetedPermanentAux = false
    }

    // MARK: - Deletion

    private func removeScheduled(_ task: PlannerTask) {
        let id = task.id
        withAnimation(.snappy(duration: 0.24)) {
            repository.deleteScheduledTask(task)
        }
        if targetedScheduledCardID == id {
            targetedScheduledCardID = nil
        }
        laneRevision += 1
    }

    private func removePermanent(_ task: PermanentTask) {
        let id = task.id
        withAnimation(.snappy(duration: 0.24)) {
            repository.deletePermanentTask(task)
        }
        if targetedPermanentCardID == id {
            targetedPermanentCardID = nil
        }
        laneRevision += 1
    }
}
