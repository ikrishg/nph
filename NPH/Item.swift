//
//  Item.swift
//  NPH
//
//  Created by Krish Gupta on 12/09/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
