//
//  SubjectsView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct SubjectsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Semester.number) private var semesters: [Semester]
    @Query private var allClasses: [ClassInstance]
    @Query private var allAssessments: [Assessment]

    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
    @State private var showCreateSemester = false
    @State private var showAddSubject = false
    @State private var showEditSemester = false
    @State private var rows: [(Subject, SubjectAttendanceResult, SubjectGradeResult)] = []

    private var selectedSemester: Semester? {
        SemesterSelection.resolve(
            from: semesters,
            preferredNumber: selectedSemesterNumber == 0 ? nil : selectedSemesterNumber
        )
    }

    /// Bumps when attendance marks change without changing row count (e.g. mark on Today).
    private var classStatusSignature: String {
        allClasses
            .map { "\($0.persistentModelID)|\($0.status.rawValue)|\($0.claim?.status.rawValue ?? "-")" }
            .sorted()
            .joined(separator: ";")
    }

    /// Bumps when assessment scores/weights change without adding/removing rows.
    private var assessmentScoreSignature: String {
        allAssessments
            .map {
                "\($0.persistentModelID)|\($0.scoredMarks ?? -1)|\($0.scaledToMarks)|\($0.maxMarks)|\($0.kind.rawValue)"
            }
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
            .onChange(of: allAssessments.count) { _, _ in refresh() }
            .onChange(of: classStatusSignature) { _, _ in refresh() }
            .onChange(of: assessmentScoreSignature) { _, _ in refresh() }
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
                Section {
                    ForEach(rows, id: \.0.persistentModelID) { subject, attendance, grade in
                        NavigationLink {
                            SubjectDetailView(subject: subject)
                                .onDisappear { refresh() }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(subject.name)
                                    .font(.headline)
                                HStack {
                                    if let pct = attendance.attendance {
                                        Text("Att \(AttendanceEngine.displayPercent(pct), specifier: "%.1f")%")
                                    } else {
                                        Text("Att —")
                                    }
                                    if let pct = grade.percent {
                                        Text("· Grade \(pct, format: .number.precision(.fractionLength(0)))%")
                                    } else {
                                        Text("· Grade —")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func refresh() {
        guard let semester = selectedSemester else {
            rows = []
            return
        }
        let subjects = semester.subjectList.sorted { $0.name < $1.name }
        let aggregate = AttendanceEngine.computeAggregate(
            subjects: subjects.map { $0.asAttendanceInput() },
            aggregateMinPercent: semester.aggregateMinPercent
        )
        rows = zip(subjects, aggregate.subjectResults).map { subject, attendance in
            (subject, attendance, GradeEngine.computeSubject(
                subject.asGradeInput(attendanceFraction: attendance.attendance)
            ))
        }
    }
}

#Preview {
    SubjectsView()
        .previewContainer()
}
