import SwiftData
import SwiftUI

@MainActor
struct TagManagerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TaskRepository.self) private var repository
    @Query private var customTags: [PlannerTag]

    @State private var newTagName = ""
    @State private var selectedColorHex = TagCatalog.paletteHexes[0]
    @State private var errorMessage: String?
    @State private var tagPendingDelete: PlannerTag?
    @State private var showDeleteConfirmation = false

    private var sortedCustomTags: [PlannerTag] {
        customTags.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.name.localizedCompare(rhs.name) == .orderedAscending
            }
            return lhs.createdAt < rhs.createdAt
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    builtInSection
                    customSection
                    addSection
                }
                .padding(.horizontal, AppMetrics.pagePadding)
                .padding(.top, 10)
                .padding(.bottom, 36)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("标签管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.brand)
                }
            }
            .confirmationDialog(
                "删除这个自定义标签？",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("删除标签", role: .destructive) {
                    if let tag = tagPendingDelete {
                        repository.deleteCustomTag(tag)
                    }
                    tagPendingDelete = nil
                }
                Button("取消", role: .cancel) {
                    tagPendingDelete = nil
                }
            } message: {
                Text("任务上的此标签也会被移除；任务本身不会被删除。")
            }
        }
    }

    private var builtInSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("默认标签", detail: "自带默认颜色，可用于任意任务")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 104), spacing: 10)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(TagCatalog.builtIns) { tag in
                    HStack(spacing: 6) {
                        TagChip(name: tag.name, colorHex: tag.colorHex, compact: false)
                        Spacer(minLength: 0)
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.tertiaryInk)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )
                }
            }
        }
    }

    private var customSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("自定义标签", detail: "可新增、可删除；删除会从已有任务上移除")
            if sortedCustomTags.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "tag")
                    Text("还没有自定义标签，在下方添加一个。")
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .paperSurface(cornerRadius: 16)
            } else {
                VStack(spacing: 8) {
                    ForEach(sortedCustomTags) { tag in
                        HStack(spacing: 10) {
                            TagChip(name: tag.name, colorHex: tag.colorHex, compact: false)
                            Spacer(minLength: 0)
                            Button {
                                tagPendingDelete = tag
                                showDeleteConfirmation = true
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.danger)
                                    .frame(width: 36, height: 36)
                                    .background(
                                        Circle()
                                            .fill(Color.danger.opacity(0.10))
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("删除标签 \(tag.name)")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.hairline, lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    private var addSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("新增标签", detail: "选一个颜色，名称不能与现有标签重复")

            TextField("标签名称（例如：阅读）", text: $newTagName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.hairline, lineWidth: 1)
                )
                .onChange(of: newTagName) { _, newValue in
                    if newValue.count > 16 {
                        newTagName = String(newValue.prefix(16))
                    }
                }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5),
                spacing: 12
            ) {
                ForEach(TagCatalog.paletteHexes, id: \.self) { hex in
                    let selected = selectedColorHex == hex
                    Button {
                        selectedColorHex = hex
                    } label: {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 30, height: 30)
                            .overlay {
                                if selected {
                                    Circle()
                                        .stroke(Color.surface, lineWidth: 3)
                                    Circle()
                                        .stroke(Color.ink, lineWidth: 2)
                                        .padding(-4)
                                }
                            }
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("颜色 \(hex)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.danger)
            }

            Button {
                addTag()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("添加标签")
                }
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.brand)
                )
            }
            .buttonStyle(SoftPressButtonStyle())
            .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
        }
        .padding(16)
        .paperSurface(cornerRadius: 22)
    }

    private func sectionTitle(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
            Text(detail)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
        }
    }

    private func addTag() {
        let trimmed = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请输入标签名称"
            return
        }
        let definitions = TagCatalog.all(custom: customTags)
        if TagCatalog.match(name: trimmed, in: definitions) != nil {
            errorMessage = "已有同名标签，换一个名称吧"
            return
        }
        if repository.addCustomTag(name: trimmed, colorHex: selectedColorHex) != nil {
            newTagName = ""
            errorMessage = nil
        } else {
            errorMessage = "添加失败，请检查名称后重试"
        }
    }
}
