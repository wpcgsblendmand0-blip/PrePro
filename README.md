# PrePro

**Plan. Prepare. Produce.**

A private offline-first iPhone workspace for project planning, scripts, tasks, schedules and render estimates. Built in SwiftUI for iOS 26.0 or later in portrait, with a WidgetKit extension and an ARKit workspace. The application does not require an account. Web pages need internet access.

**Development build.** Review the [acceptance matrix](Docs/Matrix.md) before relying on the app. A signed distribution and physical device acceptance are outstanding.

## Open the project

On a compatible Mac with Xcode and XcodeGen installed, run the following at the checkout root.

```sh
swift test
xcodegen generate
open PrePro.xcodeproj
```

Choose the PrePro scheme and an iOS 26 iPhone simulator. For hardware use, configure signing and the shared App Group in both targets. See the [build and signing guide](Docs/Build.md). Xcode project files are generated from project.yml.

## Find your way around

- **Home** shows selected dashboard cards, scoped project data, search and voice review.
- **Projects** organizes work, production records and render estimates. The cube starts a new estimate inside a project.
- **Studio** covers structured text, version snapshots, research links and calculators.
- **Planner** includes an agenda, overdue recovery, conflict warnings and focus sessions.
- **AR** can place up to fifteen planning panels on supported hardware. Its list offers access without tracking.
- **Settings** controls appearance, alerts, privacy, lock, retention and local backup.

See the [user guide](Docs/Guide.md), [architecture](Docs/Architecture.md), [privacy and recovery notes](Docs/Privacy.md), [test plan](Docs/TestPlan.md) and [test report](Docs/Report.md). The repository includes original SVG sources in Artwork, compiled-catalog inputs in App/Assets.xcassets, build utilities in Tools and an opt-in workflow in .github/workflows.

## Operational limits

A countdown estimates work. Confirm actual completion yourself. Alerts and widgets are subject to OS scheduling. A saved room map needs a matching physical space. Model and speech features depend on on-device availability. Keep your backup passphrase separate. Plain exports require a private location. Keep separate backups of important work during evaluation.
