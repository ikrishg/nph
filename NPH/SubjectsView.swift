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
        let subjects = semester.subjectList.sorted { $0.name < $1.name }
        let aggregate = AttendanceEngine.computeAggregate(
            subjects: subjects.map { $0.asAttendanceInput() },
            aggregateMinPercent: semester.aggregateMinPercent
        )
        rows = Array(zip(subjects, aggregate.subjectResults))
    }
}

struct SubjectAttendanceCard: View {
    let subject: Subject
    let attendance: SubjectAttendanceResult

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(subject.name)
                .font(.headline)
                .foregroundStyle(.primary)

            if attendance.hasData, let planned = attendance.withPlanned {
                Text(String(format: "%.1f%%", AttendanceEngine.displayPercent(planned)))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AttendanceStandingColor.forFraction(planned))

                VStack(alignment: .leading, spacing: 4) {
                    if let credited = attendance.attendance {
                        Text("Credited: \(String(format: "%.1f%%", AttendanceEngine.displayPercent(credited)))")
                    }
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
