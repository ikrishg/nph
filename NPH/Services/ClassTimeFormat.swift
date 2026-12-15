//
//  ClassTimeFormat.swift
//  NPH
//
//  Single source of truth for class time labels: always 24-hour, independent of
//  the device region (classes run 06:00–18:00; "1:00" without AM/PM is ambiguous).
//

import Foundation

enum ClassTimeFormat {
    static let locale = Locale(identifier: "en_GB")

    /// "09:00"
    static func time(_ date: Date) -> String {
        // .minute(.twoDigits) is load-bearing: plain .minute() renders
        // single-digit minutes ("09:5", "00:0") on current OS versions.
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(locale))
    }

    /// "09:00–10:00"
    static func range(start: Date, end: Date) -> String {
        "\(time(start))–\(time(end))"
    }

    /// "Fri 11 Sep"
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
    }

    /// "Fri 11 Sep 09:00"
    static func dayAndTime(_ date: Date) -> String {
        "\(day(date)) \(time(date))"
    }
}
