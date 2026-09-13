---
name: NPH
description: Personal Christite attendance and grades — sparse operate UI on system materials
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
rounded:
  control: "8pt continuous"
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
- **Status:** green Present, red Absent, orange only for unmarked backlog urgency — never decorative.
- **Don't:** invent brand hex palettes, purple gradients, or glassmorphism.

## Typography

- System text styles everywhere possible (`largeTitle` … `caption`).
- Hero aggregate % may use rounded SF with **Dynamic Type** (avoid fixed 48pt).
- No custom display faces for chrome; handbook voice is plain, not editorial.

## Layout

- Three tabs: Today, Subjects, Claims.
- Today: hero aggregate standing, then day’s classes, then quiet utilities (unmarked, no-classes).
- Subject detail: Attendance standing → Grades (so-far/official + assessments) → Classes push link.
- Onboarding: wizard steps in sheets/stacks — semester → subjects → Mon–Sat grid.
- Prefer grouped `List`/`Form`; no card stacks or dashboard widgets.

## Elevation & Depth

- System navigation bars, sheets, and lists only.
- No custom shadows, floating cards, or layered glass.

## Shapes

- Continuous corner radius ~8pt on timetable cells and compact controls.
- System buttons, steppers, menus, swipe actions — do not reinvent.

## Components

- **AttendanceStatusControl:** Menu + swipe; keep VoiceOver labels.
- **Timetable grid:** Mon–Sat × hour rows; cell menus assign subject; min 44×44 pt targets.
- **Empty states:** short `ContentUnavailableView` copy — one line, no gesture tutorials.
- **Sheets:** Cancel / Done or Add; swipe-to-dismiss unless data loss.

## Do's and Don'ts

**Do**

- Lead with aggregate % then mark actions.
- Keep grades as percentages + assessment rows only.
- Use handbook footers only on setup/settings, not Today.

**Don't**

- Show 40–90% grade ladders, best/worst essays, or coaching empty states.
- Teach swipe/long-press in empty copy.
- Port web patterns (custom tab bars, hover, card dashboards).
- Mix non–SF Symbol icon sets.
