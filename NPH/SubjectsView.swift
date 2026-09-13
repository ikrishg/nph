//
//  SubjectsView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct SubjectsView: View {
    @Query(sort: \Semester.number) private var semesters: [Semester]
    @Query private var allClasses: [ClassInstance]

    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
    @State private var showCreateSemester = false
    @State private var showAddSubject = false
    @State private var showEditSemester = false
    @State private var showBlackouts = false
    @State private var rows: [(Subject, SubjectAttendanceResult)] = []

    private var selectedSemester: Semester? {
        SemesterSelection.resolve(
            from: semesters,
            preferredNumber: selectedSemesterNumber == 0 ? nil : selectedSemesterNumber
        )
    }

    private var classStatusSignature: String {
        allClasses
            .map { "\($0.persistentModelID)|\($0.status.rawValue)|\($0.claim?.status.rawValue ?? "-")" }
            .sorted()
            .joined(separator: ";")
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
                        Menu {
                            ForEach(semesters, id: \.persistentModelID) { sem in
                                Button(sem.name) {
                                    selectedSemesterNumber = sem.number
                                    refresh()
                                }
                            }
                            Divider()
                            if selectedSemester != nil {
                                Button("Edit semester", systemImage: "pencil") {
                                    showEditSemester = true
                                }
                                Button("Manage blackouts", systemImage: "calendar.badge.minus") {
                                    showBlackouts = true
                                }
                            }
                            Button("New semester", systemImage: "plus") {
                                showCreateSemester = true
                            }
                        } label: {
                            Label("Semester", systemImage: "calendar")
                        }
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
                    EditSemesterView(semester: semester) { refresh() }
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
                if selectedSemesterNumber == 0, let resolved = selectedSemester {
                    selectedSemesterNumber = resolved.number
                }
                refresh()
            }
            .onChange(of: selectedSemesterNumber) { _, _ in refresh() }
            .onChange(of: semesters.count) { _, _ in refresh() }
            .onChange(of: showAddSubject) { _, isShowing in
                if !isShowing { refresh() }
            }
            .onChange(of: selectedSemester?.subjectList.count ?? 0) { _, _ in refresh() }
            .onChange(of: allClasses.count) { _, _ in refresh() }
            .onChange(of: classStatusSignature) { _, _ in refresh() }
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
                Text("Expected Hours: \(subject.expectedHours)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            if attendance.hasData, let big = bigFraction {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%.1f%%", AttendanceEngine.displayPercent(big)))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AttendanceStandingColor.forFraction(big))
                    Text("(\(attendance.presentWithPlannedCount)/\(attendance.total))")
                        .font(.title3.weight(.medium))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }

                if !tracksWithout {
                    VStack(alignment: .leading, spacing: 4) {
                        if let submitted = attendance.withSubmitted {
                            Text("Submitted Claims: \(String(format: "%.1f%%", AttendanceEngine.displayPercent(submitted)))")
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
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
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
}

#Preview {
    SubjectsView()
        .previewContainer()
}
