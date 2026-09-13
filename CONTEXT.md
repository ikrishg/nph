# Domain glossary — NPH

Terms for architecture and product seams. Keep in sync with PRODUCT.md and the Christite Handbook.

## Core entities

- **Semester** — Dated term with aggregate ESE floor (often 85%), owns subjects, timetable slots, and blackouts.
- **Subject** — Course within a semester; attendance floor (often 75% with claims); assessments; optional official final %.
- **ClassInstance** — One scheduled hour; unmarked / present / absent; generated or manual; source of attendance counts.
- **TimetableSlot** — Shared Mon–Sat weekly cell (subject × start time); drives generation.
- **Blackout** — Inclusive date range with no generated classes (holidays, exam weeks, “no classes today”).
- **Claim** — Justification attached to an absence (planned → submitted → credited/rejected).
- **Assessment** — Graded component with max marks, scaled-to marks; attendance kind derives CIA marks from standing %.

## Engines (pure)

- **AttendanceEngine** — Standing %, skip budget, aggregate binding from ClassInstance rows + claims.
- **GradeEngine** — So-far / official subject % and semester averages from assessments.
- **AttendanceMarksScale** — Christite CIA bands 76–79 → 1 … 95–100 → 5.

## Product verbs

- **Generate** — Create unmarked generated ClassInstances from TimetableSlots, skipping blackouts.
- **Regenerate future** — Delete future generated rows and rebuild from current slots (never resurrect deleted past).
- **Standing** — Attendance % with claims (what Today and Subjects show).
