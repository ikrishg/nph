//
//  DuplicateCleanup.swift
//  NPH
//
//  CloudKit forbids unique constraints, so the generator + this launch pass
//  are responsible for (subject, start) uniqueness.
//

import Foundation
import SwiftData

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

        try? context.save()
    }
}
