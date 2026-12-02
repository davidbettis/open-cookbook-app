//
//  ImportKeyEntryTests.swift
//  OpenCookbookTests
//
//  Tests for ImportKeyEntry display text
//

import Foundation
import Testing
@testable import OpenCookbook

@Suite("ImportKeyEntry Tests")
struct ImportKeyEntryTests {
    static func entry(_ source: ImportKeyEntry.Source = .own, addedAt: Date) -> ImportKeyEntry {
        ImportKeyEntry(id: UUID(), source: source, fingerprint: "f", maskedKey: "sk-ant-…AAAA", addedAt: addedAt)
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    func date(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }

    @Test("Display names say whose key it is")
    func displayNames() {
        #expect(Self.entry(.own, addedAt: .now).displayName == "My Key")
        #expect(Self.entry(.shared(from: "David"), addedAt: .now).displayName == "Shared by David")
        #expect(Self.entry(.shared(from: nil), addedAt: .now).displayName == "Shared Key")
    }

    @Test("Keys added on different days show only the date")
    func differentDays() throws {
        let a = Self.entry(addedAt: try date(1, 9))
        let b = Self.entry(addedAt: try date(2, 9))

        let labels = ImportKeyEntry.addedLabels(for: [a, b], calendar: calendar)

        #expect(labels[a.id] == "Added \(a.addedAt.formatted(date: .abbreviated, time: .omitted))")
        #expect(labels[b.id] == "Added \(b.addedAt.formatted(date: .abbreviated, time: .omitted))")
    }

    @Test("Keys added the same day also show the time")
    func sameDay() throws {
        let a = Self.entry(addedAt: try date(1, 9))
        let b = Self.entry(addedAt: try date(1, 15, 5))
        let c = Self.entry(addedAt: try date(3, 9))

        let labels = ImportKeyEntry.addedLabels(for: [a, b, c], calendar: calendar)

        #expect(labels[a.id] == "Added \(a.addedAt.formatted(date: .abbreviated, time: .shortened))")
        #expect(labels[b.id] == "Added \(b.addedAt.formatted(date: .abbreviated, time: .shortened))")
        #expect(labels[c.id] == "Added \(c.addedAt.formatted(date: .abbreviated, time: .omitted))")
        #expect(labels[a.id] != labels[b.id])
    }
}
