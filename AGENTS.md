## Learned User Preferences

- Grades are percentages, not letter grades (no O / A+ / A / B+ style display).
- Users must be able to navigate to past dates to backfill classes and mark attendance for the semester so far.
- Add-subject defaults: without-claims minimum off; expected hours as keyboard entry; credits start at 2 and adjust up/down.
- Every class is 60 minutes — do not expose duration in the weekly pattern UI; keep that form uncongested.
- Attendance on a class must stay editable after it is first marked.
- Assessments need maximum marks, scaled-to marks, and Christite attendance-mark bands (5 marks from attendance %, starting at 76% → 1); assessments must stay editable and deletable after creation.
- Form inputs need clear labels; users must be able to delete generated class rows, not only mark them.
- Product rules and copy should follow the Christite Handbook (Christ University).
- Subject grades UI: show so-far % (or official marksheet value) plus the assessment list only — no 40/60/70/80/90 target ladder.
- Onboarding should be an easy wizard: create semester → add all subjects → shared Mon–Sat week timetable (cell = subject × hour).
- Holidays and exam weeks use semester blackout date ranges, plus “No classes today” from Today for a single day.
- Today should lead with a large aggregate attendance %, then today’s classes — no coaching/fluff copy.

## Learned Workspace Facts

- NPH is a single-student iOS attendance and grades tracker: SwiftUI, SwiftData + CloudKit, iOS 18+, Swift 6, no third-party dependencies.
- Single-user personal utility only — private CloudKit sync; no accounts, server, sharing, or export.
- Entitlements use iCloud container `iCloud.com.krishg.NPH` only (App Group removed with the widget).
- Persistent store is Application Support `NPH.store`; Debug builds persist like Release; CloudKit init failure falls back to the same local store without wiping; wipe only if the local store is unreadable (moved to a `.backup-…` first).
- No stored percentages: attendance/GPA/projections are derived at read time by pure engines (`AttendanceEngine`, `GradeEngine`) over `ClassInstance` row counts.
- Shared `TimetableSlot` + `Blackout` generate `ClassInstance` rows; cancelled classes are deleted, not flagged; generator and bulk delete are future-only.
- Widget extension was removed from the product scope.
- Christite defaults in-app: CIA attendance marks via `AttendanceMarksScale` (76–79% → 1 through 95–100% → 5), ~85% aggregate for ESE eligibility, subject floors often 75%; official marksheet values short-circuit computed grades when set.
