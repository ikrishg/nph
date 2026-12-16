//
//  SchemaFreezeTests.swift
//  NPHTests
//

import Foundation
import SwiftData
import Testing
@testable import NPH

@MainActor
struct SchemaFreezeTests {
    /// A store written with the frozen V1 snapshot schema must migrate to the
    /// live (V2) schema via the migration plan, user data intact. If a future
    /// live-model edit drifts from the V2 snapshot without a new migration,
    /// this fails instead of the app wiping a store.
    @Test func v1StoreMigratesToLiveSchemaWithDataIntact() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NPHSchemaFreezeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("v1.store")

        let v1Schema = Schema(NPHSchemaV1.models, version: NPHSchemaV1.versionIdentifier)
        do {
            let v1 = try ModelContainer(
                for: v1Schema,
                configurations: [ModelConfiguration(schema: v1Schema, url: url, cloudKitDatabase: .none)]
            )
            let semester = NPHSchemaV1.Semester()
            semester.name = "Sem 1"
            semester.number = 1
            let subject = NPHSchemaV1.Subject()
            subject.name = "Maths"
            subject.code = "MAT"
            subject.semester = semester
            let instance = NPHSchemaV1.ClassInstance()
            instance.status = .present
            instance.subject = subject
            let claim = NPHSchemaV1.Claim()
            claim.type = .medical
            claim.status = .credited
            claim.classInstance = instance
            instance.claim = claim
            v1.mainContext.insert(semester)
            v1.mainContext.insert(subject)
            v1.mainContext.insert(instance)
            v1.mainContext.insert(claim)
            try v1.mainContext.save()
        }

        let live = try ModelContainer(
            for: ModelContainerFactory.schema,
            migrationPlan: NPHMigrationPlan.self,
            configurations: [
                ModelConfiguration(schema: ModelContainerFactory.schema, url: url, cloudKitDatabase: .none)
            ]
        )
        let semesters = try live.mainContext.fetch(FetchDescriptor<Semester>())
        #expect(semesters.count == 1)
        #expect(semesters.first?.subjectList.count == 1)
        let classes = semesters.first?.subjectList.first?.classList ?? []
        #expect(classes.count == 1)
        #expect(classes.first?.status == .present)
        #expect(classes.first?.claim?.status == .credited)
        // V2 additions backfilled by lightweight migration.
        #expect(semesters.first?.subjectList.first?.isValueAdded == false)
    }
}
