---
name: NPH
description: Personal Christite attendance and claims — sparse Operate UI on system materials
colors:
  accent: "system accent (AccentColor asset)"
  label: "system label"
  secondary-label: "system secondaryLabel"
  tertiary-label: "system tertiaryLabel"
  background: "system background / grouped background"
  separator: "system separator"
  present: "system green"
  absent: "system red"
  warning: "system orange"
typography:
  large-title:
    fontFamily: "SF Pro (system)"
    fontWeight: 700
    textStyle: "largeTitle"
  title:
    fontFamily: "SF Pro (system)"
    textStyle: "headline"
  body:
    fontFamily: "SF Pro (system)"
    textStyle: "body"
  caption:
    fontFamily: "SF Pro (system)"
    textStyle: "caption"
  hero-metric:
    fontFamily: "SF Pro Rounded (system)"
    fontWeight: 600
    textStyle: "largeTitle"
    note: "Prefer Dynamic Type / scaledMetric over fixed pt"
  web-body:
    fontFamily: "Outfit"
    fontWeight: 400
    note: "Marketing site only (site/); app stays on SF Pro"
  web-display:
    fontFamily: "Outfit"
    fontWeight: 600
    note: "Marketing site headings only (site/)"
rounded:
  control: "8pt continuous"
  web-control: "12px"
  web-media: "16px"
  web-brand: "7.2px"
spacing:
  list-section: "system List / Form"
  tight: "4pt"
  group: "8–12pt"
components:
  tab-root:
    typography: "{typography.body}"
  list-row-primary:
    typography: "{typography.title}"
    textColor: "{colors.label}"
  list-row-secondary:
    typography: "{typography.caption}"
    textColor: "{colors.secondary-label}"
  attendance-present:
    textColor: "{colors.present}"
  attendance-absent:
    textColor: "{colors.absent}"
  empty-state:
    typography: "{typography.body}"
---

# Design System — NPH

## Overview

NPH is an **Operate** iOS app: TabView + NavigationStack + List/Form. Brand expresses through Christite-faithful defaults and sparse copy, not a custom visual world. Use system materials, SF Symbols, and semantic colors so Light/Dark Mode and accessibility settings work without a hand-rolled palette.

## Colors

- **Tint:** single app accent (`AccentColor`) for interactive chrome.
- **Structure:** `label` / `secondary` / `tertiary` / system backgrounds / separators.
- **Standing bands:** big attendance % uses green (&gt;85), orange (&gt;80), yellow (&gt;75), else red.
- **Marking:** green Present, red Absent/rejected claim; orange for unmarked backlog urgency.
- **Claims on absences:** extracurricular yellow tint, medical blue, placement pink; rejected stays red.
- **Don't:** invent brand hex palettes, purple gradients, or glassmorphism.

## Typography

- System text styles everywhere possible (`largeTitle` … `caption`).
- Hero aggregate % may use rounded SF with **Dynamic Type** (avoid fixed 48pt).
- Times display 24-hour via `ClassTimeFormat` (en_GB).
- No custom display faces for chrome; handbook voice is plain, not editorial.

## Layout

- Three tabs: Today, Subjects, Claims.
- **Today:** large aggregate standing card (List section), eligibility/minimum line when applicable, then “Day, date” heading, then today’s classes. Day navigation bar (previous day left; Sundays skipped). No settings on this screen.
- **Subjects:** semester menu; subject **card-style rows** (grouped List sections) showing course code, standing %, claim breakdown lines, expected hours; sort lowest standing first.
- **Subject detail:** attendance standing block → navigation link to **Classes** (not a long inline class list).
- **Claims:** segmented status filter, newest-first rows; continuous claims grouped by event name.
- Onboarding: wizard steps — semester → subjects → Mon–Sat timetable grid (per-day start/end blocks expanded into 60-minute hours; real timetables may start at :45).
- Prefer grouped `List`/`Form`. Card-like sections are fine where the product uses inset/grouped rows (Today aggregate, subject list); avoid web-style dashboard widget stacks.

## Elevation & Depth

- System navigation bars, sheets, and lists only.
- No custom shadows, floating glass, or decorative layering beyond standard grouped list backgrounds.

## Shapes

- Continuous corner radius ~8pt on timetable cells and compact controls.
- System buttons, steppers, menus, swipe actions — do not reinvent.

## Components

- **AttendanceStatusControl:** Menu + swipe; keep VoiceOver labels.
- **AttendanceBreakdownLines:** big standing mode (credited on Today; with-submitted/planned on subject cards); subsidiary lines for submitted, planned, without-claims.
- **Timetable grid:** Mon–Sat × hour rows; per-weekday hour sets; cell menus assign subject; min 44×44 pt targets.
- **Empty states:** short `ContentUnavailableView` copy — one line, no gesture tutorials.
- **Sheets:** Cancel / Done or Add; swipe-to-dismiss unless data loss.

## Marketing site (web, `site/`)

The website is a separate surface from the app chrome above and intentionally
uses its own tokens: Outfit (400/600, self-hosted) for headings and body,
12px control radius, app screenshots inside a CSS-drawn phone frame, flat paper
ground. This is a
documented brand addition for the web only — the app itself stays on system
type (SF Pro) and system materials per this document.

## Do's and Don'ts

**Do**

- Lead Today with aggregate % then mark actions.
- Keep subject detail focused on attendance standing and a Classes link.
- Use handbook-aligned footers on setup flows, not on Today.

**Don't**

- Surface grades, CIA/ESE marks, assessment lists, or grade ladders.
- Teach swipe/long-press in empty copy.
- Port web patterns (custom tab bars, hover, multi-column dashboards).
- Mix non–SF Symbol icon sets.
