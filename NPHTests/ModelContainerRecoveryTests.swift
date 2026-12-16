//
//  ModelContainerRecoveryTests.swift
//  NPHTests
//

import Foundation
import SwiftData
import Testing
@testable import NPH

@MainActor
struct ModelContainerRecoveryTests {
    @Test func unopenableStoreEntersRecoveryWithoutTouchingOriginal() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NPHRecoveryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            ModelContainerFactory.storeURLOverride = nil
            ModelContainerFactory.resetSharedForTesting()
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appendingPathComponent("NPH.store")
        let garbage = Data("not a sqlite store".utf8)
        try garbage.write(to: url)
        ModelContainerFactory.storeURLOverride = url

        // Opening garbage must not move/delete it: backup copy + recovery state.
        _ = ModelContainerFactory.make(cloudKit: false)
        #expect(ModelContainerFactory.openState != .ready)
        #expect((try? Data(contentsOf: url)) == garbage)

        let dirContents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(dirContents.contains { $0.contains("backup-") })

        // Explicit Start Fresh: fresh store opens, state ready, garbage preserved aside.
        let fresh = ModelContainerFactory.startFresh()
        #expect(fresh != nil)
        #expect(ModelContainerFactory.openState == .ready)
        if let fresh {
            let fetched = try fresh.mainContext.fetch(FetchDescriptor<Semester>())
            #expect(fetched.isEmpty)
        }
        let afterContents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(afterContents.contains { $0.contains("backup-") })
    }
}
