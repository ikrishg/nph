# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Primary user: a single CHRIST (Deemed to be University) undergraduate tracking their own attendance and claims on iPhone. Situation: mid-semester pressure around ~85% aggregate ESE eligibility and ~75% subject floors, plus claims for legitimate absences.

<!-- assumption: single Christite undergrad; no multi-programme or faculty roles confirmed -->

## Product Purpose

NPH lets one student mark class attendance, plan claims, and see standing against Christite Handbook attendance rules—without coaching essays or decorative dashboards.

Success: open Today, see aggregate % and eligibility context, mark today’s classes, manage holidays via blackouts, and scan subject standing from the Subjects tab.

## Positioning

Christite Handbook–faithful personal attendance tracker (ESE ~85% aggregate context, subject floors often 75%). Not a generic university app; not multi-user, sharing, export, accounts, or grades/assessment marks UI.

## Operating Context

- First run: onboarding wizard — semester → all subjects → Mon–Sat timetable (per-weekday blocks on a 15-minute grid) → generate `ClassInstance` rows.
- Daily: Today (day navigation for backfill), Subjects, Claims.
- Holidays / exam weeks: semester blackout ranges; “No classes today” for a single day.
- Private iCloud sync when signed in; offline-capable local store.

## Capabilities and Constraints

**Capabilities**

- SwiftData models: Semester, Subject, ClassInstance, TimetableSlot, Blackout, Claim (plus legacy `Assessment` rows kept for store compatibility only).
- `AttendanceEngine` derives attendance % and projections at read time (no stored percentages).
- Local notifications with Present/Absent actions at class end.

**Constraints**

- iOS 18+, Swift 5 language mode on a Swift 6 toolchain, SwiftUI, SwiftData + CloudKit (`iCloud.com.krishg.NPH`); one third-party dependency (Firebase Analytics, opt-in, no advertising ID).
- Single-user personal utility only — no accounts, server, sharing, export, widget.
- Store: Application Support `NPH.store`; never wipe on CloudKit failure; wipe only if local store unreadable (backup first).
- Classes are always 60 minutes; cancelled = delete row; regenerate/bulk delete future-only by default; never drop marked or claimed classes on delete/regenerate paths.
- Attendance UI only — no CIA/ESE marks, grade ladders, or assessment editors.

**Open**

- Sunday timetable columns (deferred).
- Whether blackouts should suppress notifications (likely yes; not locked). `NotificationScheduler` currently has no blackout awareness; manual/marked classes on a blacked-out day still notify.

## Brand Commitments

- Name: NPH.
- Voice: sparse, factual, handbook-aligned; no fluff coaching on primary surfaces.
- Product rules and defaults follow Christite Handbook attendance rules over inventiveness.

## Evidence on Hand

- Spec (historical): `docs/superpowers/specs/2026-09-13-minimal-christ-ux-design.md`
- Preferences/facts: `AGENTS.md`
- Engine/tests: `NPH/Engine/AttendanceEngine.swift`, `NPHTests/*`
- No fabricated testimonials, screenshots, or marketing claims.

## Product Principles

1. Handbook truth over clever UI — defaults and copy must match Christite attendance rules.
2. Operate mode: scanability and native affordances beat decorative expression.
3. Derive standing at read time; never invent stored percentages.
4. Minimal chrome: large attendance signal, then the next mark action.
5. Private by design: one student’s iCloud data, no social or export surfaces.

## Accessibility & Inclusion

Target VoiceOver-usable primary paths and Dynamic Type for body UI. <!-- assumption: no legal a11y standard named beyond HIG; iPhone-only target (TARGETED_DEVICE_FAMILY=1) -->
