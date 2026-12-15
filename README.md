# Nil Hours Pending (NPH)

Personal iPhone attendance tracker for CHRIST (Deemed to be University) students.

Mark classes, file claims, and see standing against handbook floors (subject floors often ~75%, aggregate ESE context often ~85%). Data stays on your device with optional private iCloud sync. No accounts, sharing, grades UI, or server of yours.

Site: [nph.krishg.com](https://nph.krishg.com) · App Store: [id6811146182](https://apps.apple.com/app/id6811146182) · Support: [krish@krishg.com](mailto:krish@krishg.com)

Unofficial. Not affiliated with CHRIST University.

## Requirements

- Xcode 26+ / iOS 18+
- Apple Developer team for device and TestFlight builds
- Optional CloudKit container `iCloud.com.krishg.NPH`

## Build

```bash
open NPH.xcodeproj
# Scheme: NPH
```

CLI:

```bash
xcodebuild build -scheme NPH -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
xcodebuild test -scheme NPH -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:NPHTests
```

Screenshots (writes PNGs under `/tmp/NPH-build/screenshots`):

```bash
xcodebuild test -scheme NPH -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:NPHUITests/ScreenshotTests
```

## App structure

| Tab | Role |
|-----|------|
| Today | Aggregate standing, day heading, mark / claim / bulk actions |
| Subjects | Course codes + expected hours, sorted by lowest standing |
| Claims | Newest-first list; Needs attention for planned claims older than 5 days |

Onboarding: semester → subjects → Mon–Sat timetable → optional mid-semester standing (hours present / total; timetable backfill off by default).

## Product rules (short)

- Every class is 60 minutes; day hours 06:00–18:00
- Standing is derived at read time (`AttendanceEngine`); percentages are not stored
- Credited / submitted / planned claim bands; medical claims count only when the aggregate (incl. co-curricular credited) is above 74.50% and below 84.50%
- Cancelled classes are deleted; generator defaults to future-only
- Persistent store: Application Support `NPH.store` (Debug matches Release)

## Marketing site

Static pages under `site/`, deployed by `.github/workflows/pages.yml` to GitHub Pages at nph.krishg.com (custom-domain DNS cutover tracked on the repo's map issue; deploy auto-enables once the repo is public). Listing copy draft: `docs/asc-listing.md`.

## License

Private / personal project unless stated otherwise in the repository.
