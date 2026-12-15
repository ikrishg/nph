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
                merge(into: keeper, from: instance, in: context)
                context.delete(instance)
            }
        }

        ModelContextSave.save(context, operation: "dedupeClassInstances")
    }

    /// Deterministic keeper ranking (lower is better). Fetch order must never
    /// decide which duplicate survives — CloudKit can merge two devices' marks
    /// for the same slot, and an arbitrary pick silently flips attendance.
    /// claim tier: credited/submitted/planned claim < rejected claim < none;
    /// then absent < present < unmarked; then manual < generated < summary.
    private static func rank(of instance: ClassInstance) -> (Int, Int, Int) {
        let claimTier: Int
        switch instance.claim?.status {
        case .credited, .submitted, .planned: claimTier = 0
        case .rejected: claimTier = 1
        case nil: claimTier = 2
        }
        let statusTier: Int
        switch instance.status {
        case .absent: statusTier = 0
        case .present: statusTier = 1
        case .unmarked: statusTier = 2
        }
        let originTier: Int
        switch instance.origin {
        case .manual: originTier = 0
        case .generated: originTier = 1
        case .summary: originTier = 2
        }
        return (claimTier, statusTier, originTier)
    }

    private static func claimTier(of claim: Claim) -> Int {
        switch claim.status {
        case .credited: return 0
        case .submitted: return 1
        case .planned: return 2
        case .rejected: return 3
        }
    }

    private static func merge(into keeper: ClassInstance, from duplicate: ClassInstance, in context: ModelContext) {
        if let claim = duplicate.claim {
            if keeper.claim == nil {
                claim.classInstance = keeper
                keeper.claim = claim
            } else if let kept = keeper.claim {
                if claimTier(of: claim) < claimTier(of: kept) {
                    // Duplicate's claim outranks the keeper's: swap, folding the
                    // replaced claim's note in and deleting that orphaned claim.
                    let extra = kept.note.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !extra.isEmpty, !claim.note.contains(extra) {
                        claim.note = claim.note.isEmpty ? extra : claim.note + "\n" + extra
                    }
                    claim.classInstance = keeper
                    keeper.claim = claim
                    context.delete(kept)
                } else {
                    // Two claims for one slot: keep the keeper's, fold the other's note in.
                    let extra = claim.note.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !extra.isEmpty, !kept.note.contains(extra) {
                        kept.note = kept.note.isEmpty ? extra : kept.note + "\n" + extra
                    }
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
