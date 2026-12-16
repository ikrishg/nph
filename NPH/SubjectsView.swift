//
//  SubjectsView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct SubjectsView: View {
    @Query(sort: \Semester.number) private var semesters: [Semester]

    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
    @AppStorage(SemesterSelection.storageUUIDKey) private var selectedSemesterUUID = ""
    @State private var showCreateSemester = false
    @State private var showAddSubject = false
    @State private var showEditSemester = false
    @State private var showBlackouts = false
    @State private var rows: [(Subject, SubjectAttendanceResult)] = []

    private var selectedSemester: Semester? {
        SemesterSelection.resolveStored(from: semesters, storedNumber: selectedSemesterNumber, storedUUIDString: selectedSemesterUUID)
    }

    private func syncSemesterSelection() {
        _ = SemesterSelection.syncStoredSelection(storedNumber: &selectedSemesterNumber, storedUUIDString: &selectedSemesterUUID, semesters: semesters)
    }

    private func classChangeToken(for semester: Semester) -> Int {
        var hasher = Hasher()
        hasher.combine(semester.persistentModelID)
        for subject in semester.subjectList {
            hasher.combine(subject.persistentModelID)
            for cls in subject.classList {
                hasher.combine(cls.status.rawValue)
                hasher.combine(cls.claim?.status.rawValue ?? "")
                hasher.combine(cls.claim?.type.rawValue ?? "")
            }
        }
        return hasher.finalize()
    }

    var body: some View {
        NavigationStack {
            Group {
                if semesters.isEmpty {
                    ContentUnavailableView {
                        Label("No Semester", systemImage: "calendar.badge.plus")
                    } description: {
                        Text("Set up a semester to add subjects.")
                    } actions: {
                        Button("Start") { showCreateSemester = true }
                    }
                } else if let semester = selectedSemester {
                    subjectsList(semester: semester)
                }
            }
            .navigationTitle(selectedSemester?.name ?? "Subjects")
            .toolbar {
                if !semesters.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        SemesterSwitcherMenu(
                            semesters: semesters,
                            selectedSemesterNumber: $selectedSemesterNumber,
                            selectedSemesterUUID: $selectedSemesterUUID,
                            onSelected: { refresh() },
                            onNewSemester: { showCreateSemester = true },
                            onEditSemester: { showEditSemester = true },
                            onManageBlackouts: { showBlackouts = true }
                        )
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showAddSubject = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add subject")
                        .disabled(selectedSemester == nil)
                    }
                }
            }
            .sheet(isPresented: $showCreateSemester) {
                OnboardingWizardView()
            }
            .sheet(isPresented: $showEditSemester) {
                if let semester = selectedSemester {
                    EditSemesterView(semester: semester) {
                        syncSemesterSelection()
                        refresh()
                    }
                }
            }
            .sheet(isPresented: $showBlackouts) {
                if let semester = selectedSemester {
                    NavigationStack {
                        BlackoutsView(semester: semester)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showBlackouts = false }
                                }
                            }
                    }
                    .onDisappear { refresh() }
                }
            }
            .sheet(isPresented: $showAddSubject) {
                if let semester = selectedSemester {
                    CreateSubjectView(semester: semester)
                }
            }
            .onAppear {
                syncSemesterSelection()
                refresh()
            }
            .onChange(of: selectedSemesterNumber) { _, _ in refresh() }
            .onChange(of: semesters.count) { _, _ in
                syncSemesterSelection()
                refresh()
            }
            .onChange(of: showAddSubject) { _, isShowing in
                if !isShowing { refresh() }
            }
            .onChange(of: selectedSemester?.subjectList.count ?? 0) { _, _ in refresh() }
            .onChange(of: selectedSemester.map { classChangeToken(for: $0) } ?? 0) { _, _ in refresh() }
        }
    }

    private func subjectsList(semester: Semester) -> some View {
        List {
            if semester.subjectList.isEmpty {
                ContentUnavailableView {
                    Label("No Subjects", systemImage: "book.closed")
                } description: {
                    Text("Add a subject, then place it on the timetable.")
                } actions: {
                    Button("Add subject") { showAddSubject = true }
                }
            } else {
                ForEach(rows, id: \.0.persistentModelID) { subject, attendance in
                    NavigationLink {
                        SubjectDetailView(subject: subject)
                            .onDisappear { refresh() }
                    } label: {
                        SubjectAttendanceCard(subject: subject, attendance: attendance)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
    }

    private func refresh() {
        guard let semester = selectedSemester else {
            rows = []
            return
        }
        let subjects = semester.subjectList
        let aggregate = AttendanceEngine.computeAggregate(
            subjects: subjects.map { $0.asAttendanceInput() },
            aggregateMinPercent: semester.aggregateMinPercent
        )
        rows = Array(zip(subjects, aggregate.subjectResults))
            .sorted { lhs, rhs in
                standingSortKey(lhs.1, tracksWithout: lhs.0.minPercentWithoutClaims != nil)
                    < standingSortKey(rhs.1, tracksWithout: rhs.0.minPercentWithoutClaims != nil)
            }
    }

    private func standingSortKey(_ result: SubjectAttendanceResult, tracksWithout: Bool) -> Double {
        guard result.hasData else { return .greatestFiniteMagnitude }
        if tracksWithout {
            return result.withoutClaims ?? .greatestFiniteMagnitude
        }
        return result.withPlanned ?? .greatestFiniteMagnitude
    }
}

struct SubjectAttendanceCard: View {
    let subject: Subject
    let attendance: SubjectAttendanceResult

    @ScaledMetric(relativeTo: .largeTitle) private var bigPercentSize: CGFloat = 34

    private var tracksWithout: Bool {
        subject.minPercentWithoutClaims != nil
    }

    private var bigFraction: Double? {
        tracksWithout ? attendance.withoutClaims : attendance.withPlanned
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(subject.displayCode)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text("Expected hours: \(subject.expectedHours)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if attendance.hasData, let big = bigFraction {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%.1f%%", AttendanceEngine.displayPercent(big)))
                        .font(.system(size: bigPercentSize, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AttendanceStandingColor.textColor(forFraction: big))
                        .accessibilityLabel(
                            AttendanceEngine.standingBandAccessibilityLabel(
                                fraction: big,
                                minimumPercent: attendance.standingThresholdPercent
                            )
                        )
                    subjectFractionLabel
                }

                if !tracksWithout {
                    VStack(alignment: .leading, spacing: 4) {
                        if let submitted = attendance.withSubmitted {
                            Text(
                                "Submitted claims: \(String(format: "%.1f%%", AttendanceEngine.displayPercent(submitted)))"
                            )
                        }
                        if let planned = attendance.withPlanned {
                            Text(
                                "Planned claims: \(String(format: "%.1f%%", AttendanceEngine.displayPercent(planned)))"
                            )
                        }
                        if let without = attendance.withoutClaims {
                            Text("Without claims: \(String(format: "%.1f%%", AttendanceEngine.displayPercent(without)))")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }

                SubjectMissMessage(attendance: attendance)
            } else {
                Text("—")
                    .font(.largeTitle.weight(.semibold))
                    .fontDesign(.rounded)
                    .foregroundStyle(.secondary)
                Text("No marked classes yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var subjectFractionLabel: some View {
        let present = attendance.presentWithPlannedCount
        let conducted = attendance.total
        let full = "(\(present)/\(conducted) incl. planned)"
        let compact = "(\(present)/\(conducted))"
        ViewThatFits(in: .horizontal) {
            Text(full)
                .font(.title3.weight(.medium))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 0) {
                Text(compact)
                    .font(.title3.weight(.medium))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                Text("incl. planned")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(present) of \(conducted) hours including planned claims")
    }
}

#Preview {
    SubjectsView()
        .previewContainer()
}
