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
    /// Keeper priority: claimed > marked > unmarked. A duplicate's claim or mark is
    /// merged onto the keeper before deletion — marked/claimed data is never lost.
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
            guard let keeper = group.min(by: { rank(of: $0) < rank(of: $1) }) else { continue }
            for instance in group where instance.persistentModelID != keeper.persistentModelID {
                merge(into: keeper, from: instance)
                context.delete(instance)
            }
        }

        ModelContextSave.save(context, operation: "dedupeClassInstances")
    }

    private static func rank(of instance: ClassInstance) -> Int {
        if instance.claim != nil { return 0 }
        if instance.status != .unmarked { return 1 }
        return 2
    }

    private static func merge(into keeper: ClassInstance, from duplicate: ClassInstance) {
        if let claim = duplicate.claim {
            if keeper.claim == nil {
                claim.classInstance = keeper
                keeper.claim = claim
            } else if let kept = keeper.claim {
                // Two claims for one slot: keep the keeper's, fold the other's note in.
                let extra = claim.note.trimmingCharacters(in: .whitespacesAndNewlines)
                if !extra.isEmpty, !kept.note.contains(extra) {
                    kept.note = kept.note.isEmpty ? extra : kept.note + "\n" + extra
                }
            }
        }
        // Never adopt a present mark onto a claimed keeper: present+claim is a
        // zombie state in-app paths never create (and the engine ignores the
        // claim until the row is later marked absent, resurrecting it).
        if keeper.status == .unmarked, duplicate.status != .unmarked, keeper.claim == nil {
            keeper.status = duplicate.status
        }
    }
}
