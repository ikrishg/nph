//
//  DuplicateCleanup.swift
//  NPH
//
//  CloudKit forbids unique constraints, so the generator + this launch pass
//  are responsible for (subject, start) uniqueness.
//

import Foundation
import OSLog
import SwiftData

enum ModelContextSave {
    private static let log = Logger(subsystem: "com.krishg.NPH", category: "SwiftData")

    @discardableResult
    static func save(_ context: ModelContext, operation: String = #function) -> Bool {
        do {
            try context.save()
            return true
        } catch {
            log.error(
                "SwiftData save failed (\(operation, privacy: .public)): \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }
}

enum DuplicateCleanup {
    /// Deletes duplicate ClassInstance rows for the same (subject persistentModelID, start).
    /// Keeps the row whose status is not `.unmarked` when possible; otherwise keeps the first.
    @MainActor
    static func dedupeClassInstances(in context: ModelContext) {
        let descriptor = FetchDescriptor<ClassInstance>()
        guard let all = try? context.fetch(descriptor) else { return }

        var buckets: [String: [ClassInstance]] = [:]
        for instance in all {
            guard let subject = instance.subject else { continue }
            let key = "\(subject.persistentModelID)|\(instance.start.timeIntervalSince1970)"
            buckets[key, default: []].append(instance)
        }

        for (_, group) in buckets where group.count > 1 {
            let keeper =
                group.first { $0.status != .unmarked }
                ?? group.first!
            for instance in group where instance.persistentModelID != keeper.persistentModelID {
                context.delete(instance)
            }
        }

        ModelContextSave.save(context, operation: "dedupeClassInstances")
    }
}
