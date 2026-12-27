import Foundation

enum TagCodec {
    static func decode(_ raw: String) -> Set<UUID> {
        var result = Set<UUID>()
        for part in raw.split(separator: ",") {
            let text = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            if let id = UUID(uuidString: text) {
                result.insert(id)
            }
        }
        return result
    }

    static func encode(_ ids: Set<UUID>) -> String {
        ids.map(\.uuidString).sorted().joined(separator: ",")
    }

    static func encode(_ ids: [UUID]) -> String {
        encode(Set(ids))
    }
}

struct TagDefinition: Identifiable, Hashable, Sendable {
    let id: UUID
    let name: String
    let colorHex: String
    let isBuiltIn: Bool
}

enum TagCatalog {
    static let builtIns: [TagDefinition] = [
        TagDefinition(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!,
            name: "工作",
            colorHex: "3B82F6",
            isBuiltIn: true
        ),
        TagDefinition(
            id: UUID(uuidString: "22222222-2222-4222-8222-222222222222")!,
            name: "学习",
            colorHex: "8B5CF6",
            isBuiltIn: true
        ),
        TagDefinition(
            id: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
            name: "生活",
            colorHex: "10B981",
            isBuiltIn: true
        ),
        TagDefinition(
            id: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!,
            name: "运动",
            colorHex: "F97316",
            isBuiltIn: true
        ),
        TagDefinition(
            id: UUID(uuidString: "55555555-5555-4555-8555-555555555555")!,
            name: "健康",
            colorHex: "E5484D",
            isBuiltIn: true
        )
    ]

    static let paletteHexes: [String] = [
        "3B82F6", "8B5CF6", "10B981", "F97316", "E5484D",
        "EC4899", "14B8A6", "F59E0B", "6366F1", "64748B"
    ]

    static func all(custom: [PlannerTag]) -> [TagDefinition] {
        let customDefinitions = custom
            .sorted { lhs, rhs in
                if lhs.createdAt == rhs.createdAt {
                    return lhs.name.localizedCompare(rhs.name) == .orderedAscending
                }
                return lhs.createdAt < rhs.createdAt
            }
            .map {
                TagDefinition(
                    id: $0.id,
                    name: $0.name,
                    colorHex: normalizedHex($0.colorHex),
                    isBuiltIn: false
                )
            }
        return builtIns + customDefinitions
    }

    static func normalizedHex(_ hex: String) -> String {
        hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
    }

    static func match(name: String, in definitions: [TagDefinition]) -> TagDefinition? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return definitions.first {
            $0.name.compare(trimmed, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
        }
    }

    static func resolve(names: [String], in definitions: [TagDefinition]) -> [UUID] {
        var seen = Set<UUID>()
        var result: [UUID] = []
        for name in names {
            guard let definition = match(name: name, in: definitions) else { continue }
            if seen.insert(definition.id).inserted {
                result.append(definition.id)
            }
        }
        return result
    }

    static func definitions(for ids: Set<UUID>, in definitions: [TagDefinition]) -> [TagDefinition] {
        definitions.filter { ids.contains($0.id) }
    }
}
