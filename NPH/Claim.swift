//
//  Claim.swift
//  NPH
//

import Foundation
import SwiftData

@Model
final class Claim {
    var type: ClaimType = ClaimType.extracurricular
    var status: ClaimStatus = ClaimStatus.planned
    var filedOn: Date?
    var note: String = ""

    var classInstance: ClassInstance?

    init(
        type: ClaimType,
        status: ClaimStatus = .planned,
        filedOn: Date? = nil,
        note: String = "",
        classInstance: ClassInstance? = nil
    ) {
        self.type = type
        self.status = status
        self.filedOn = filedOn
        self.note = note
        self.classInstance = classInstance
    }
}
