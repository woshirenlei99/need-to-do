import Foundation
import SwiftData

enum StorageMode: Equatable, Sendable {
    case cloud
    case localFallback(reason: String)
    case inMemory

    var isCloud: Bool {
        if case .cloud = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .cloud: return "iCloud 同步已开启"
        case .localFallback: return "本地存储"
        case .inMemory: return "临时内存存储"
        }
    }
}

struct PersistenceResult {
    let container: ModelContainer
    let mode: StorageMode
}

enum PersistenceController {
    static let schema = Schema([
        PlannerTask.self,
        PermanentTask.self,
        PlannerTag.self
    ])

    /// Uses the same store name for both configurations so a failed CloudKit
    /// setup does not silently switch to a different, empty database.
    static func make(inMemory: Bool = false) -> PersistenceResult {
        if inMemory {
            let configuration = ModelConfiguration(
                "DayFlowMemory",
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            do {
                let container = try ModelContainer(for: schema, configurations: [configuration])
                return PersistenceResult(container: container, mode: .inMemory)
            } catch {
                fatalError("无法创建预览数据库：\(error.localizedDescription)")
            }
        }

        var cloudErrorDescription = ""
        do {
            let configuration = ModelConfiguration(
                "DayFlow",
                schema: schema,
                cloudKitDatabase: .automatic
            )
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return PersistenceResult(container: container, mode: .cloud)
        } catch {
            cloudErrorDescription = error.localizedDescription
        }

        do {
            let configuration = ModelConfiguration(
                "DayFlow",
                schema: schema,
                cloudKitDatabase: .none
            )
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let reason = cloudErrorDescription.isEmpty ? "未获得 CloudKit 权限" : cloudErrorDescription
            return PersistenceResult(
                container: container,
                mode: .localFallback(reason: reason)
            )
        } catch {
            fatalError("无法创建本地数据库：\(error.localizedDescription)")
        }
    }
}
