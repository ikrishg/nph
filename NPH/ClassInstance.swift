//
//  ClassInstance.swift
//  NPH
//

import Foundation
import SwiftData

@Model
final class ClassInstance {
    var start: Date = Date()
    var end: Date = Date()
    var status: AttendanceStatus = AttendanceStatus.unmarked
    var origin: ClassOrigin = ClassOrigin.generated
    var generationBatchID: UUID?

    var subject: Subject?

    @Relationship(deleteRule: .cascade, inverse: \Claim.classInstance)
    var claim: Claim?

    init(
        start: Date,
        end: Date,
        status: AttendanceStatus = .unmarked,
        origin: ClassOrigin = .generated,
        generationBatchID: UUID? = nil,
        subject: Subject? = nil
    ) {
        self.start = start
        self.end = end
        self.status = status
        self.origin = origin
        self.generationBatchID = generationBatchID
        self.subject = subject
    }
}
