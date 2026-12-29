# PrePro

**Plan. Prepare. Produce.**

A private offline-first iPhone workspace for project planning, scripts, tasks, schedules and render estimates. Built in SwiftUI for iOS 26.0 or later in portrait, with a WidgetKit extension and an ARKit workspace. The application does not require an account. Web pages need internet access.

**Development source · version 1.0.0 (9).** The latest verified unsigned IPA is build 7. Build 9 is awaiting Xcode verification. Review the [acceptance matrix](Docs/Matrix.md) before relying on the app. A signed distribution and physical device acceptance are outstanding.

## Open the project

On a compatible Mac with Xcode and XcodeGen installed, run the following at the checkout root.

```sh
git switch prepro/vector-room
swift test
xcodegen generate
open PrePro.xcodeproj
```

Choose the PrePro scheme and an iOS 26 iPhone simulator. For hardware use, configure signing and the shared App Group in both targets. See the [build and signing guide](Docs/Build.md). Xcode project files are generated from project.yml.

## Find your way around

- **Home** shows Quick Actions and populated dashboard cards. Search and voice review are available from the toolbar.
- **Studio** opens the project list. The plus menu offers Project or Studio. Creative tools include stories, scripts, voiceover, research and calculators. The cube opens the render editor inside a project.
- **Planner** includes an agenda, day drop targets, overdue recovery, conflict warnings and focus sessions.
- **AR** supports 15 room panels and up to five live browser windows. Use **+ → Saved tabs** to reopen or select a saved window. Ordinary tabs are private. Swipe down on empty camera space to hide controls and tap or swipe up to restore them. More → Place in front centers the selected window at normal size.
- **Settings** controls appearance, alerts, privacy, lock, retention and local backup.

See the [user guide](Docs/Guide.md), [architecture](Docs/Architecture.md), [privacy and recovery notes](Docs/Privacy.md), [test plan](Docs/TestPlan.md) and [test report](Docs/Report.md). The repository includes original SVG sources in Artwork, compiled-catalog inputs in App/Assets.xcassets, build utilities in Tools and an opt-in workflow in .github/workflows.

## Operational limits

A countdown estimates work. Confirm actual completion yourself. Alerts and widgets are subject to OS scheduling. A saved room map needs a matching physical space. Model and speech features depend on on-device availability. Keep your backup passphrase separate. Plain exports require a private location. Keep separate backups of important work during evaluation.
