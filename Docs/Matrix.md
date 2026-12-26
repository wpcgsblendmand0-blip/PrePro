# Acceptance log

PASS requires observed behavior or a specific checked artifact. Each group includes all of its unverified interactions. A source check alone never establishes runtime behavior.

|Gate|Scope|Evidence|Result|
|---|---|---|---|
|A|iPhone app, extension, unit and UI test declarations, portrait plist|Tools/check.py|PASS|
|A|Local store, navigation, lock, launch|Awaiting Apple build|NOT TESTED|
|B|Parent restore, task progress, cyclic prerequisites, invalid backup|Docs/Core.log testIntegrity|PASS|
|B|Editors, Studio versioning, filters, contextual and bulk actions|App/Editor.swift and Records.swift|NOT TESTED|
|C|Inclusive and stepped ranges, examples, paused clock, estimate revision and confirmation|Docs/Core.log testRange and testClockAndRevision|PASS|
|F|15 distinct panel types survive round trip and 16th rejected|Docs/Core.log testPanels|PASS|
|C|Dashboard, Planner, conflict lists and bounded alert planning|PlanningTests and App/Dashboard.swift|NOT TESTED|
|C|Recurrence DST and month boundary, conflicts, reminders capped at 48, leap day expiry|Docs/Planning.log|PASS|
|D|Themes, original icons, widgets, App Intents, Live Activity views|Artwork, Shared and Widgets|NOT TESTED|
|E|On-device recognition, voice preview, insights, Spotlight, HTTPS browser, local permissions, ActivityKit|App/Assistant.swift Browser.swift Services.swift|NOT TESTED|
|F|ARKit world tracking, manipulations, ARWorldMap, privacy controls, workload|Supported physical iPhone unavailable|BLOCKED|
|G|App and extension integration, simulator, unsigned build and UI workflow|CI to run|NOT TESTED|
