//
//  TimetablePersistenceTests.swift
//  NPHTests
//

import Foundation
import SwiftData
import Testing
@testable import NPH

struct TimetablePersistenceTests {

    private func block(
        weekday: Int = 2,
        startH: Int,
        startM: Int,
        endH: Int,
        endM: Int,
        id: UUID = UUID()
    ) -> TimetableBlockDraft {
        TimetableBlockDraft(
            id: id,
            weekday: weekday,
            startHour: startH,
            startMinute: startM,
            endHour: endH,
            endMinute: endM,
            subjectID: nil
        )
    }

    @Test func expandedStarts_countsHourlySlots() {
        let draft = block(startH: 9, startM: 45, endH: 13, endM: 45)
        let starts = draft.expandedStarts()
        #expect(starts.count == 4)
        #expect(starts[0] == (9, 45))
        #expect(starts[1] == (10, 45))
        #expect(starts[3] == (12, 45))
    }

    @Test func expandedStarts_emptyWhenEndNotAfterStart() {
        let draft = block(startH: 10, startM: 0, endH: 10, endM: 0)
        #expect(draft.expandedStarts().isEmpty)
    }

    @Test func overlappingBlockIDs_detectsOverlapSameDay() {
        let a = block(weekday: 2, startH: 9, startM: 0, endH: 11, endM: 0)
        let b = block(weekday: 2, startH: 10, startM: 0, endH: 12, endM: 0)
        let ids = TimetablePersistence.overlappingBlockIDs([a, b])
        #expect(ids.count == 2)
        #expect(ids.contains(a.id))
        #expect(ids.contains(b.id))
    }

    @Test func overlappingBlockIDs_validOnlyIgnoresSubjectlessPlaceholders() {
        // block() helper leaves subjectID nil (invalid placeholder): detection
        // sees the overlap, save gating (validOnly) must not.
        let a = block(weekday: 2, startH: 9, startM: 0, endH: 11, endM: 0)
        let b = block(weekday: 2, startH: 10, startM: 0, endH: 12, endM: 0)
        #expect(TimetablePersistence.overlappingBlockIDs([a, b], validOnly: true).isEmpty)
        #expect(TimetablePersistence.overlappingBlockIDs([a, b]).count == 2)
    }

    @Test func overlappingBlockIDs_ignoresAdjacentBlocks() {
        let a = block(weekday: 2, startH: 9, startM: 0, endH: 10, endM: 0)
        let b = block(weekday: 2, startH: 10, startM: 0, endH: 11, endM: 0)
        #expect(TimetablePersistence.overlappingBlockIDs([a, b]).isEmpty)
    }

    @Test func overlappingBlockIDs_ignoresDifferentWeekdays() {
        let a = block(weekday: 2, startH: 9, startM: 0, endH: 11, endM: 0)
        let b = block(weekday: 3, startH: 9, startM: 0, endH: 11, endM: 0)
        #expect(TimetablePersistence.overlappingBlockIDs([a, b]).isEmpty)
    }

    @Test func copyDayBlocks_copiesWithNewIDs() {
        let source = block(weekday: 2, startH: 9, startM: 45, endH: 10, endM: 45)
        let tuesday = block(weekday: 3, startH: 14, startM: 0, endH: 15, endM: 0)
        let result = TimetablePersistence.copyDayBlocks(from: 2, to: [3], in: [source, tuesday])

        let mondayBlocks = result.filter { $0.weekday == 2 }
        let tuesdayBlocks = result.filter { $0.weekday == 3 }
        #expect(mondayBlocks.count == 1)
        #expect(tuesdayBlocks.count == 1)
        #expect(tuesdayBlocks[0].startHour == 9)
        #expect(tuesdayBlocks[0].startMinute == 45)
        #expect(tuesdayBlocks[0].id != source.id)
    }

    @Test func clearWeekday_removesOnlyThatDay() {
        let mon = block(weekday: 2, startH: 9, startM: 0, endH: 10, endM: 0)
        let tue = block(weekday: 3, startH: 9, startM: 0, endH: 10, endM: 0)
        let result = TimetablePersistence.clearWeekday(2, in: [mon, tue])
        #expect(result.count == 1)
        #expect(result[0].weekday == 3)
    }

    @Test func earliestStartOnOtherDays_excludesCurrentWeekday() {
        let mon = block(weekday: 2, startH: 10, startM: 30, endH: 11, endM: 30)
        let wed = block(weekday: 4, startH: 9, startM: 45, endH: 10, endM: 45)
        let earliest = TimetablePersistence.earliestStartOnOtherDays(excluding: 2, blocks: [mon, wed])
        #expect(earliest == 9 * 60 + 45)
    }

    @Test func defaultBlock_usesPreviousEndThenOtherDaysThenNineAM() {
        let mon = block(weekday: 2, startH: 9, startM: 45, endH: 10, endM: 45)
        let after = TimetableDayEditor.defaultBlock(weekday: 2, blocks: [mon])
        #expect(after.startHour == 10)
        #expect(after.startMinute == 45)

        let onEmptyDay = TimetableDayEditor.defaultBlock(weekday: 3, blocks: [mon])
        #expect(onEmptyDay.startHour == 9)
        #expect(onEmptyDay.startMinute == 45)

        let fresh = TimetableDayEditor.defaultBlock(weekday: 2, blocks: [])
        #expect(fresh.startHour == 9)
        #expect(fresh.startMinute == 0)
    }

    @Test func classTimeGrid_usesFifteenMinuteSteps() {
        let options = ClassTimeGrid.options(in: 540...600)
        #expect(options == [540, 555, 570, 585, 600])
        #expect(ClassTimeGrid.options(in: 540...600, including: 547).contains(547))
        #expect(ClassTimeGrid.options(in: 540...600, including: 700).contains(700) == false)
        #expect(ClassTimeGrid.snapUp(541) == 555)
        #expect(ClassTimeGrid.snapUp(555) == 555)
        #expect(ClassTimeGrid.label(9 * 60 + 5) == "09:05")
    }

    @Test func subjectFormDraft_rejectsDuplicateCode() {
        let draft = SubjectFormDraft(code: "MAT101")
        #expect(draft.codeError(existingCodes: ["mat101"]) != nil)
        #expect(draft.isValid(existingCodes: ["mat101"]) == false)
        #expect(draft.isValid(existingCodes: ["MAT101"], editingCode: "MAT101") == true)
    }

    @Test func filledBlockCount_countsValidOnly() {
        let invalid = block(startH: 9, startM: 0, endH: 10, endM: 0)
        #expect(TimetablePersistence.filledBlockCount([invalid]) == 0)
    }
}

@MainActor
struct TimetableLoadBlocksTests {

    private func makeContainer() -> ModelContainer {
        ModelContainerFactory.make(inMemory: true, cloudKit: false)
        }

    @Test func loadBlocks_mergesConsecutiveSlots() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let semester = Semester(
            name: "Test",
            number: 1,
            startDate: Date(),
            endDate: Date(),
            instructionEndDate: Date()
        )
        let subject = Subject(
            name: "MAT",
            code: "MAT",
            credits: 2,
            gradingType: .notGraded,
            countsTowardCGPA: false,
            minPercentWithClaims: 75,
            expectedHours: 60,
            semester: semester
        )
        context.insert(semester)
        context.insert(subject)
        context.insert(TimetableSlot(weekday: 2, hour: 9, minute: 45, subject: subject, semester: semester))
        context.insert(TimetableSlot(weekday: 2, hour: 10, minute: 45, subject: subject, semester: semester))

        let blocks = TimetablePersistence.loadBlocks(from: semester)
        #expect(blocks.count == 1)
        #expect(blocks[0].startHour == 9)
        #expect(blocks[0].startMinute == 45)
        #expect(blocks[0].endHour == 11)
        #expect(blocks[0].endMinute == 45)
    }
}
