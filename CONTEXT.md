# Domain glossary — NPH

Terms for architecture and product seams. Keep in sync with PRODUCT.md and the Christite Handbook.

## Core entities

- **Semester** — Dated term with aggregate ESE floor (often 85%), owns subjects, timetable slots, and blackouts.
- **Subject** — Course within a semester; attendance floors; expected hours; optional course date clamp.
- **ClassInstance** — One scheduled hour; unmarked / present / absent; generated or manual; source of attendance counts.
- **TimetableSlot** — Mon–Sat weekly cell (subject × start time); hour sets may differ by weekday; drives generation.
- **Blackout** — Inclusive date range with no generated classes (holidays, exam weeks, “no classes today”).
- **Claim** — Justification attached to an absence (planned → submitted → credited/rejected).
- **Assessment** — Legacy SwiftData row kept for CloudKit/store compatibility; not shown in the app UI.

## Engines (pure)

- **AttendanceEngine** — Standing %, skip budget, aggregate binding from ClassInstance rows + claims.

## Product verbs

- **Generate** — Create unmarked generated ClassInstances from TimetableSlots, skipping blackouts.
- **Regenerate future** — Delete future generated rows and rebuild from current slots (never remove marked or claimed classes; never resurrect deleted past).
- **Standing** — Attendance % with claims (what Today and Subjects show).
