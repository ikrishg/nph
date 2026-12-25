## Learned User Preferences

- Product focus is attendance and claims only — grades/assessments are out of the UI (SwiftData models may still exist for store compatibility).
- Users must be able to navigate to past dates to backfill classes and mark attendance for the semester so far; date control is one bar with previous-day on the left; Sundays are skipped entirely in day navigation.
- Add-subject defaults: without-claims minimum off; expected hours as keyboard entry labeled “expected hours” (not “contact hours”); credits start at 2, adjustable down to 0 for non-credit courses.
- Every class is 60 minutes — do not expose duration in the weekly pattern UI; keep that form uncongested. Class hours are 06:00–18:00 on a 24-hour clock.
- Timetable patterns may differ by weekday (different hour blocks per day); do not assume one shared hour set across Mon–Sat.
- Attendance on a class must stay editable after it is first marked.
- Form inputs need clear labels; users must be able to delete generated class rows, not only mark them.
- Product rules and copy should follow the Christite Handbook (Christ University).
- Attendance % display: big standing is present+credited (Today) or present+credited+submitted+planned (subject cards); also show submitted, planned, and without-claims lines. Color bands: >85 green, >80 orange, >75 yellow, else red.
- Subject cards use course code (not name); expected hours on the right; sort lowest standing % first. Without-claims floor subjects show without-claims big with no claim lines.
- “Needed for minimum %” uses without-claims standing when that floor exists, otherwise planned claims; future presents raise both numerator and denominator `(N+n)/(T+n)`.
- Skip slack copy: “Skipping the next {x} classes, puts you at {N/(T+x)%}” (denominator grows; numerator stays).
- Next to the big % show `(presentWithPlanned / hoursConducted)`. No credits in UI.
- Subject classes belong in a separate/openable view, not fully inline on the subject detail (keeps scroll short).
- Onboarding should be an easy wizard: create semester → add all subjects → shared Mon–Sat week timetable (cell = subject × hour).
- Semesters must be editable after creation; default date span should not assume a full year.
- Holidays and exam weeks use semester blackout date ranges (blackouts must be cancellable and always include a note shown on empty days), plus “No classes today” from Today’s classes ⋯ menu (required reason). Today ⋯ also has “Fill from timetable” and “Manage blackouts”; Subjects semester menu can open blackouts too.
- Semesters can be deleted from Edit semester (cascades subjects, classes, claims, timetable, blackouts).
- Today should lead with a large aggregate attendance %, then a “Day, date” heading, then today’s classes — no coaching/fluff copy; no settings entry on the home/Today screen.
- Add class prefills from the last class that day (subject + start at prior end); date is always the selected day.
- Claimed absences tint by type (yellow extracurricular, blue medical, pink placement); rejected stays red. Claims tab is newest-first with “Needs attention” for planned claims older than 5 days; continuous claims sharing event name + status + type are grouped; row title is Event Name.
- Subjects may set optional course start/end dates that clamp timetable generation.

## Learned Workspace Facts

- NPH is a single-student iOS attendance tracker: SwiftUI, SwiftData + CloudKit, iOS 18+, Swift 5 language mode on a Swift 6 toolchain (default MainActor isolation), one third-party dependency (Firebase Analytics, opt-in, no advertising ID).
- App display name is “Nil Pending Hours” (NPH); marketing/privacy/support live at https://ikrishg.github.io/nph (support contact: i@krishg.com).
- Single-user personal utility only — private CloudKit sync; no accounts, server of our own, sharing, or export. Opt-in analytics go to Google.
- Entitlements use iCloud container `iCloud.com.krishg.NPH` only (App Group removed with the widget).
- Persistent store is Application Support `NPH.store`; Debug builds persist like Release; CloudKit init failure falls back to the same local store without wiping; wipe only if the local store is unreadable (moved to a `.backup-…` first).
- No stored percentages: attendance/projections are derived at read time by `AttendanceEngine` over `ClassInstance` row counts (`withSubmitted` / `withPlanned` / credited standing).
- Shared `TimetableSlot` + `Blackout` generate `ClassInstance` rows; cancelled classes are deleted, not flagged; generator and bulk delete are future-only. Past timetable backfill is opt-in (onboarding toggle). Summary standing hours use `ClassOrigin.summary` (no time slots; hidden from Today).
- Manual add-class supports multiple periods (consecutive 60-minute blocks).
- Widget extension was removed from the product scope.
- Christite defaults in-app: subject floors often 75%; semester aggregate minimum commonly ~85% for ESE eligibility context; medical claim band still uses handbook-oriented 75–85 rules in the engine.
- Times in UI use `ClassTimeFormat` (24-hour, en_GB locale) only.
- Bulk attendance on Today uses `AttendanceMarking.markAll`.
- Delete and regenerate paths must never remove marked or claimed classes.
- Semester numbers must be unique within the store.
- User-initiated class deletion (Today bulk/swipe, Subject classes) goes through `ClassDeletion` and never removes marked or claimed classes.
- `ModelContainerFactory` opens the store with `NPHMigrationPlan` (baseline `NPHSchemaV1`) first and falls back to the no-plan open before any backup/recreate.
