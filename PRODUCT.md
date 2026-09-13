# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Primary user: a single CHRIST (Deemed to be University) undergraduate tracking their own attendance and CIA/ESE grades on iPhone. Situation: mid-semester pressure around ~85% aggregate ESE eligibility and ~75% subject floors, plus claims for legitimate absences.

<!-- assumption: single Christite undergrad; no multi-programme or faculty roles confirmed -->

## Product Purpose

NPH lets one student mark class attendance, file claims, and track assessment marks so they always know where they stand against Christite Handbook rules—without coaching essays or invented grade ladders.

Success: open Today, see aggregate %, mark today’s classes, manage holidays via blackouts, and read subject so-far % from assessments.

## Positioning

Christite Handbook–faithful personal tracker (CIA attendance bands from 76%, ESE ~85% aggregate, subject floors often 75%). Not a generic university attendance app; not multi-user, sharing, export, or accounts.

## Operating Context

- First run: onboarding wizard — semester → all subjects → Mon–Sat shared timetable grid → generate `ClassInstance` rows.
- Daily: Today (day navigation for backfill), Subjects, Claims.
- Holidays / exam weeks: semester blackout ranges; “No classes today” for a single day.
- Private iCloud sync when signed in; offline-capable local store.

## Capabilities and Constraints

**Capabilities**

- SwiftData models: Semester, Subject, ClassInstance, TimetableSlot, Blackout, Claim, Assessment.
- Pure engines derive attendance % and grades at read time (no stored percentages).
- Christ CIA + ESE assessment template; attendance assessments auto from standing %.
- Local notifications with Present/Absent actions at class end.

**Constraints**

- iOS 18+, Swift 6, SwiftUI, SwiftData + CloudKit (`iCloud.com.krishg.NPH`); no third-party deps.
- Single-user personal utility only — no accounts, server, sharing, export, widget.
- Store: Application Support `NPH.store`; never wipe on CloudKit failure; wipe only if local store unreadable (backup first).
- Classes are always 60 minutes; cancelled = delete row; regenerate/bulk delete future-only by default.
- Grades UI: so-far % or official marksheet % + assessment list only — no letter grades, no 40–90% target ladder.

**Open**

- Sunday timetable columns (deferred).
- SchemaMigrationPlan before long-lived production data.
- Whether blackouts should suppress notifications (likely yes; not locked).

## Brand Commitments

- Name: NPH.
- Voice: sparse, factual, handbook-aligned; no fluff coaching on primary surfaces.
- Product rules and defaults follow Christite Handbook / Assessment Rules over inventiveness.

## Evidence on Hand

- Spec: `docs/superpowers/specs/2026-09-13-minimal-christ-ux-design.md`
- Preferences/facts: `AGENTS.md`
- Engines/tests: `NPH/Engine/*`, `NPHTests/*`
- No fabricated testimonials, screenshots, or marketing claims.

## Product Principles

1. Handbook truth over clever UI — defaults and copy must match Christite rules.
2. Operate mode: scanability and native affordances beat decorative expression.
3. Derive standing at read time; never invent stored percentages or letter grades.
4. Minimal chrome: large attendance signal, then the next mark action.
5. Private by design: one student’s iCloud data, no social or export surfaces.

## Accessibility & Inclusion

Target VoiceOver-usable primary paths and Dynamic Type for body UI. <!-- assumption: no legal a11y standard named beyond HIG; ship iPhone-first; iPad listed in project but not designed -->
