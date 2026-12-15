# NPH Minimal Christ UX — Design Spec

> **SUPERSEDED / historical:** Grades, CIA/ESE assessments, and marks UI were removed from NPH. The body below is kept for context only; attendance and claims are the current product.

**Date:** 2026-09-13  
**Status:** Approved in brainstorming (Approach A)  
**Product:** NPH — personal attendance + grades for CHRIST (Deemed to be University) students  
**Authority:** Christite Handbook / Assessment Rules supersede inventiveness in copy and defaults  

---

## 1. Goal

Make the app usable by someone with zero training: minimal chrome, no coaching essays, Christite defaults. Keep Approach A: shared week grid + blackouts, while still generating dense `ClassInstance` rows for the attendance engine.

### Non-goals (this pass)

- Live schedule without `ClassInstance` generation (Approach B)
- Widget, export, multi-user, accounts
- Redesigning Claims into another tab structure
- Letter grades / GPA letter scale

---

## 2. Information architecture

### Tabs

| Tab | Role |
|-----|------|
| **Today** | Large aggregate attendance %, then today’s classes. Day navigation. Add class. No classes today. Quiet unmarked badge when count > 0. |
| **Subjects** | Subject list: name + Att % + Grade %. |
| **Claims** | Existing claims list; keep. Empty state is one short line, not a tutorial. |

### Subject detail (short)

1. **Attendance** — standing % (with claims) + skips remaining if meaningful. No coaching paragraphs.  
2. **Grades** — so-far % *or* official final; assessment list only.  
3. **Classes** — `NavigationLink` to a pushed list (not inline).  
4. Overflow menu — edit subject, edit timetable, manage blackouts, regenerate future (existing semantics).

### Removed from UI

- Coaching empty copy (e.g. “No marked classes yet — mark sessions…”)  
- Milestone ladder (“For 40%”, “For 60%”, …)  
- Best/worst and marks-pending essay blocks on the subject grades section  
- Gesture-teaching footers (rely on platform swipe / long-press)  
- Skip-budget lists that show subjects with nothing to say  

---

## 3. Onboarding wizard

Triggered when there is **no semester** (Today empty state → Start).

### Step 1 — Semester

- Name, start/end dates  
- Aggregate minimum default **85%** (ESE eligibility)  
- Short footer allowed only if it states the handbook rule in one line  

### Step 2 — Subjects

- Add all subjects before continuing: name, code, credits (default 2), expected contact hours, min with claims (default 75%)  
- Without-claims minimum stays **off** by default  
- Primary actions: **Add another subject** / **Next: Timetable** (enabled when ≥1 subject)  

### Step 3 — Timetable (Mon–Sat grid)

- Columns: Mon–Sat (Sun omitted unless later needed)  
- Rows: user-defined hour starts (add row: time; each class **60 minutes**, duration not editable)  
- Cell tap → pick subject or clear  
- Each filled cell becomes a `TimetableSlot` for that subject  

### Finish

1. Persist semester, subjects, slots  
2. Generate `ClassInstance` rows across semester dates, **skipping blackout days** (none yet at first finish)  
3. For each graded subject with empty assessments: apply Christ CIA + ESE template (CIA I 10, CIA II MSE 50→25, CIA III 10, Attendance 5 auto, ESE 100→50)  
4. Land on **Today**  

Returning users who already have a semester never see the wizard unless they delete all semesters.

---

## 4. Data model (Approach A)

### New: `TimetableSlot`

- `weekday` (Calendar 2…7 for Mon–Sat; store Int)  
- `hour`, `minute`  
- `durationMinutes` = 60 (constant)  
- Optional `subject: Subject?`  
- Optional `semester: Semester?`  
- CloudKit: all relationships optional  

Inverse: semester owns `[TimetableSlot]?`.

### New: `Blackout`

- `startDate`, `endDate` (inclusive calendar days)  
- Optional `note: String` (e.g. “MSE week”)  
- Optional `semester: Semester?`  

Inverse: semester owns `[Blackout]?`.

### Existing: `ClassInstance`

- Still the source of truth for attendance marks  
- Generator creates unmarked generated rows from all `TimetableSlot`s in range  
- **Skip** any day that falls inside any semester blackout  
- Cancelled class = delete row (unchanged)  
- Regenerate / bulk delete remain **future-only** by default  

### Per-subject weekly pattern UI

- Onboarding and “Edit timetable” use the **shared semester grid**, not a separate per-subject slot editor  
- Create-subject sheet used mid-semester may still add a subject, then return user to timetable edit to place hours  

---

## 5. Today behavior

- **Hero:** large aggregate attendance %. If no marked data: show an em dash or hide the gauge numeral — **no** explanatory sentence.  
- **List:** classes for `selectedDay` with existing mark / claim / delete.  
- **Add class:** sheet — subject picker + start time → manual `ClassInstance` (60 min).  
- **No classes today:** create/update a one-day `Blackout` for `selectedDay`; delete **unmarked generated** classes on that day only (preserve marked rows and manual rows).  
- **Unmarked backlog:** badge/count when > 0 → existing list; support claim from that list.  
- Day outside all semesters: Jump to today / Create semester (already present; keep short).  

---

## 6. Grades behavior

- Official final % set → show official; assessments remain editable underneath.  
- Else → **So far** % + assessment rows (tap to edit, swipe/long-press delete).  
- Empty → **Add Christ CIA + ESE** and/or **Add assessment**.  
- UI must not render `requiredOnRemainder` milestones, best/worst, or marks-pending blocks.  
- Engine may retain helpers unused; UI is the contract for this pass.  

---

## 7. Classes pushed view

- `SubjectClassesView` (name flexible): sorted class rows, same swipe/menu behavior as today.  
- Subject detail does not embed the full history.  

---

## 8. Blackouts management

- List blackouts (range + note); add range; delete range.  
- Adding/editing a blackout: delete **future unmarked generated** classes that fall in the range; do not auto-delete past marked history.  
- Optional later: regenerate future after blackout change (same as timetable edit).  

---

## 9. Errors and edge cases

- Wizard: cannot advance subjects step with zero subjects; cannot finish timetable with zero slots (at least one cell filled) — or allow finish with warning? **Decision: require ≥1 filled cell** so generation is meaningful.  
- “No classes today” when day already blacked out: no-op / confirm already off.  
- CloudKit / store: keep non-destructive open policy (no wipe on CloudKit failure).  
- Timetable edit after term start: regenerate **future only**; never resurrect deleted past classes.  

---

## 10. Testing

- Generator skips blackout days (unit).  
- One-day blackout removes only unmarked generated for that day (unit or integration-style with in-memory container).  
- Grade UI contract covered by not calling milestones in views (manual / UI check).  
- Existing attendance / marks-scale / grade engine tests remain green.  

---

## 11. Implementation order (for the later plan)

1. Models: `TimetableSlot`, `Blackout` + bridges  
2. Generator: accept semester slots + blackouts  
3. Wizard UI  
4. Today minimal + add class + no classes today  
5. Subject detail strip + Classes push + grades strip  
6. Timetable / blackout editors  
7. Copy purge pass  

---

## 12. Decisions locked in brainstorming

| Topic | Choice |
|-------|--------|
| Grades surface | So far / official + assessment list only |
| Onboarding | Semester → all subjects → Mon–Sat grid |
| Timetable UI | Week grid, cell = subject |
| Holidays | Blackout ranges + No classes today |
| Today layout | Big aggregate % then classes |
| Architecture | Approach A: generate ClassInstances, skip blackouts |
| IA shell | Minimal tabs; Classes not inline |

---

## 13. Open follow-ups (out of this spec)

- Sunday columns if some programmes need them  
- Whether blackout should also suppress notifications for that day (likely yes; implement with reschedule after blackout)  
- SchemaMigrationPlan before shipping data worth keeping long-term  
