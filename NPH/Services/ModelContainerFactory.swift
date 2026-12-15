//
//  ModelContainerFactory.swift
//  NPH
//
//  Persistent Application Support store. Never wipe on first failure —
//  CloudKit init often fails (unsigned, schema churn); local store must survive.
//

import Foundation
import SwiftData
import OSLog

/// Baseline schema. Future model changes: add `NPHSchemaV2` (copy models as nested snapshots),
/// append it to `NPHMigrationPlan.schemas`, and add a `MigrationStage`.
enum NPHSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Semester.self,
            Subject.self,
            ClassInstance.self,
            Claim.self,
            Assessment.self,
            TimetableSlot.self,
            Blackout.self,
        ]
    }
}

enum NPHMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [NPHSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum ModelContainerFactory {
    static let schema = Schema(NPHSchemaV1.models, version: NPHSchemaV1.versionIdentifier)

    /// Opens with the migration plan first. If the on-disk store predates versioning and its hash does not
    /// match V1, retry without the plan (the previous behaviour) so existing data still opens.
    private static func open(_ config: ModelConfiguration) throws -> ModelContainer {
        do {
            return try ModelContainer(for: schema, migrationPlan: NPHMigrationPlan.self, configurations: [config])
        } catch {
            log.error("Opening with migration plan failed, retrying without: \(error.localizedDescription, privacy: .public)")
            return try ModelContainer(for: schema, configurations: [config])
        }
    }

    static let cloudKitContainerID = "iCloud.com.krishg.NPH"

    private static let log = Logger(subsystem: "com.krishg.NPH", category: "ModelContainer")

    private static var _shared: ModelContainer?

    /// Process-wide container. Notification actions and the app must share this —
    /// calling `make()` twice used to wipe the store on the second CloudKit failure.
    @MainActor
    static var shared: ModelContainer {
        if let _shared { return _shared }
        let container = make()
        _shared = container
        return container
    }

    static var storeURL: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("NPH.store")
    }

    static func make(inMemory: Bool = false, cloudKit: Bool = true) -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                fatalError("In-memory ModelContainer failed: \(error)")
            }
        }

        if cloudKit {
            let cloudConfig = ModelConfiguration(
                schema: schema,
                url: storeURL,
                cloudKitDatabase: .automatic
            )
            do {
                let container = try open(cloudConfig)
                log.info("Opened store with CloudKit at \(storeURL.path, privacy: .public)")
                return container
            } catch {
                log.error("CloudKit ModelContainer failed — keeping local data, falling back. \(error.localizedDescription, privacy: .public)")
            }
        }

        let localConfig = ModelConfiguration(
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        do {
            let container = try open(localConfig)
            log.info("Opened local-only store at \(storeURL.path, privacy: .public)")
            return container
        } catch {
            log.error("Local store failed to open: \(error.localizedDescription, privacy: .public). Backing up then recreating empty store.")
            backupCorruptStore()
            do {
                return try open(localConfig)
            } catch {
                log.fault("Recreated store also failed; using in-memory. \(error.localizedDescription, privacy: .public)")
                let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                return try! ModelContainer(for: schema, configurations: [memory])
            }
        }
    }

    /// Moves aside a store that cannot be opened so the next launch starts clean —
    /// only used after local open fails, never after a CloudKit-only failure.
    private static func backupCorruptStore() {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
        let base = storeURL.deletingPathExtension()
        let candidates = [
            storeURL,
            base.appendingPathExtension("store-shm"),
            base.appendingPathExtension("store-wal"),
        ]
        for url in candidates {
            guard fm.fileExists(atPath: url.path) else { continue }
            let backup = url.appendingPathExtension("backup-\(stamp)")
            try? fm.moveItem(at: url, to: backup)
            log.warning("Moved \(url.lastPathComponent, privacy: .public) → \(backup.lastPathComponent, privacy: .public)")
        }
    }
}
