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

// NPHSchemaV1 is frozen in NPHSchemaV1.swift as nested snapshot models.
// Future model changes: add `NPHSchemaV2`, append it to `NPHMigrationPlan.schemas`,
// and add a `MigrationStage` from V1.

enum NPHMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [NPHSchemaV1.self, NPHSchemaV2.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(
                fromVersion: NPHSchemaV1.self,
                toVersion: NPHSchemaV2.self
            )
        ]
    }
}

/// Whether the on-disk store opened successfully. When recovery is required,
/// `make()` returns an ephemeral in-memory container so the app can launch,
/// but no user-facing flow may treat it as the real store (see NPHApp).
enum StoreOpenState: Equatable {
    case ready
    case recoveryRequired(backupURL: URL?)
}

enum ModelContainerFactory {
    /// Live schema: built from the CURRENT (V2) model types. The migration
    /// plan's snapshots exist only for opening/migrating older stores.
    static let schema = Schema(
        [
            Semester.self,
            Subject.self,
            ClassInstance.self,
            Claim.self,
            TimetableSlot.self,
            Blackout.self,
        ],
        version: NPHSchemaV2.versionIdentifier
    )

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

    /// Test seam: drop the cached shared container (e.g. after a recovery
    /// test pointed it at a temporary store).
    @MainActor
    static func resetSharedForTesting() {
        _shared = nil
    }

    private(set) static var openState: StoreOpenState = .ready

    /// Test seam: redirect the store location to a temp directory.
    static var storeURLOverride: URL?

    static var storeURL: URL {
        if let storeURLOverride { return storeURLOverride }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("NPH.store")
    }

    static func make(inMemory: Bool = false, cloudKit: Bool = true) -> ModelContainer {
        if inMemory {
            // In-memory stores cannot mirror to CloudKit; the default
            // .automatic setup hangs without an iCloud account (simulator/
            // signed-out), which stalled every in-memory test and preview.
            let config = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            do {
                return try ModelContainer(for: schema, configurations: [config])
            } catch {
                fatalError("In-memory ModelContainer failed: \(error)")
            }
        }

        do {
            let container = try attemptOpen(cloudKit: cloudKit)
            openState = .ready
            return container
        } catch {
            // The store could not be opened (corrupt file or a failed future
            // migration). Never move or delete it automatically: copy a backup
            // aside, leave the original untouched, and surface recovery state
            // so the user chooses Retry vs Start Fresh in the UI. The returned
            // in-memory container is ephemeral — callers must gate on openState.
            log.fault("Store failed to open (\(error.localizedDescription, privacy: .public)); entering recovery, original store untouched.")
            let backup = copyStoreAside()
            openState = .recoveryRequired(backupURL: backup)
            return ephemeralContainer()
        }
    }

    /// CloudKit first (when requested), then local-only. Throws the local error.
    private static func attemptOpen(cloudKit: Bool) throws -> ModelContainer {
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
        let container = try open(localConfig)
        log.info("Opened local-only store at \(storeURL.path, privacy: .public)")
        return container
    }

    /// Re-attempts opening the untouched store (e.g. after the user fixes
    /// iCloud sign-in). On success this becomes the shared container.
    @MainActor
    static func retryOpen() -> ModelContainer? {
        do {
            let container = try attemptOpen(cloudKit: true)
            openState = .ready
            _shared = container
            return container
        } catch {
            log.error("Retry open failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Explicit user choice: move the unopenable store aside (a copy already
    /// exists from the recovery entry) and open a fresh empty store.
    /// Opens LOCAL-ONLY: attaching CloudKit here would immediately re-download
    /// the previously synced dataset into the "fresh" store, resurrecting the
    /// discarded semester. (A later launch will attach CloudKit again; full
    /// zone purge is out of scope — see ticket #12 notes.)
    @MainActor
    static func startFresh() -> ModelContainer? {
        guard moveStoreAside() else {
            // Partial move would orphan WAL/SHM beside a fresh DB — stay in recovery.
            log.fault("Start Fresh aborted: could not move all store files aside.")
            return nil
        }
        do {
            let container = try attemptOpen(cloudKit: false)
            openState = .ready
            _shared = container
            return container
        } catch {
            log.fault("Fresh store also failed to open: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func ephemeralContainer() -> ModelContainer {
        let memory = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, configurations: [memory])
        } catch {
            fatalError("Ephemeral in-memory ModelContainer failed: \(error)")
        }
    }

    private static var storeFiles: [URL] {
        let base = storeURL.deletingPathExtension()
        return [
            storeURL,
            base.appendingPathExtension("store-shm"),
            base.appendingPathExtension("store-wal"),
        ]
    }

    /// A non-colliding backup URL for `url` (timestamp + counter on repeats).
    private static func uniqueBackupURL(for url: URL) -> URL {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
        var candidate = url.appendingPathExtension("backup-\(stamp)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = url.appendingPathExtension("backup-\(stamp)-\(counter)")
            counter += 1
        }
        return candidate
    }

    /// Copies store files to timestamped backups; originals stay in place.
    /// Skips re-copying when an equal-size backup already exists, so repeated
    /// failed launches don't fill the disk with identical copies.
    private static func copyStoreAside() -> URL? {
        let fm = FileManager.default
        if let existing = existingBackup(matching: storeURL) {
            return existing
        }
        var primaryBackup: URL?
        for url in storeFiles {
            guard fm.fileExists(atPath: url.path) else { continue }
            let backup = uniqueBackupURL(for: url)
            do {
                try fm.copyItem(at: url, to: backup)
                if url == storeURL { primaryBackup = backup }
                log.warning("Copied \(url.lastPathComponent, privacy: .public) → \(backup.lastPathComponent, privacy: .public)")
            } catch {
                log.error("Backup copy failed for \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return primaryBackup
    }

    /// Moves store files aside. Only called from startFresh(), after the user
    /// explicitly chooses to discard the unopenable store. Returns false if
    /// any existing file could not be moved (partial moves corrupt WAL pairs).
    private static func moveStoreAside() -> Bool {
        let fm = FileManager.default
        var allMoved = true
        for url in storeFiles {
            guard fm.fileExists(atPath: url.path) else { continue }
            let backup = uniqueBackupURL(for: url)
            do {
                try fm.moveItem(at: url, to: backup)
                log.warning("Moved \(url.lastPathComponent, privacy: .public) → \(backup.lastPathComponent, privacy: .public)")
            } catch {
                allMoved = false
                log.error("Failed to move \(url.lastPathComponent, privacy: .public) aside: \(error.localizedDescription, privacy: .public)")
            }
        }
        return allMoved
    }

    /// Existing backup copy of `url` with identical size, if one was already made.
    private static func existingBackup(matching url: URL) -> URL? {
        let fm = FileManager.default
        guard let size = try? fm.attributesOfItem(atPath: url.path)[.size] as? Int,
              let names = try? fm.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        else { return nil }
        let prefix = url.lastPathComponent + ".backup-"
        return names
            .filter { $0.hasPrefix(prefix) }
            .map { url.deletingLastPathComponent().appendingPathComponent($0) }
            .first { (try? fm.attributesOfItem(atPath: $0.path)[.size] as? Int) == size }
    }
}
