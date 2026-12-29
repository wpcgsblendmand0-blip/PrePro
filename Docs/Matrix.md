# Acceptance log

## Build 9 source

[Source report](Report.md) · [Private workflow](https://github.com/wpcgsblendmand0-blip/PrePro/actions/runs/52542338056)

|Area|Checked behavior|Evidence|Result|
|---|---|---|---|
|F|Swift syntax and reference calculation of foreground filter weights|Local source and kernel checks|PASS|
|F|Five synthetic 4K clips in desktop Chrome, six selection changes, mute flags, fit and embedded frame|Tools/test_media.py --4k|PASS|
|F|WebKit playback, private and saved tab isolation, app alarm and slot policy|BrowserTests, WindowPolicyTests|NOT RUN|
|F|Control visibility, restoration and menu selection|WorkflowTests.testCleanViewSwipeAndTap|NOT RUN|
|F|Swipe thresholds, panel reset, lock and camera pose|PortalTests|NOT RUN|
|F|Synthetic people and hand edges, depth transitions|LayeringTests|NOT RUN|
|F|Physical tracking and camera interaction|TestPlan.md|NOT RUN|
|G|iOS builds, tests and IPA|GitHub account restriction before job start|BLOCKED|

## Build 7 results

[Build 7 evidence](Report.md) · [Workflow 52312618597](https://github.com/wpcgsblendmand0-blip/PrePro/actions/runs/52312618597)

PASS applies only to the named checks. Hardware claims require separate tests.

|Area|Checked behavior|Evidence|Result|
|---|---|---|---|
|A|iPhone portrait app and widget extension, compiled catalog, 15 alternate icons|Tools/verify.py, package.log|PASS|
|A|Launch, navigation, saved appearance, project persistence|WorkflowTests.testSettingsRoutesAndPersistence and testDestinationsAndCreation|PASS|
|A|Four and six digit entry, password setup, relaunch, unlock, disable, relaunch|WorkflowTests.testUncommittedLockSetup and testZPasswordRemovalPersists|PASS|
|B|Project and story creation, project panel navigation and render access|WorkflowTests.testStudioAndStory and testWorkspaceProjectPanel|PASS|
|B|Parent restore, duplicate, data validation, dependencies and backup protection|DomainTests, IntegrityTests, AppleIntegrationTests|PASS|
|B|Every filter, bulk action, text revision and production metadata combination|TestPlan.md|NOT TESTED|
|C|Stepped estimates, actual frame reports, pause, resume and confirmation|DomainTests, WorkflowTests.testDestinationsAndCreation|PASS|
|C|Planner drag, calendar changes, deadlines, caps, retention and empty Home cards|PlanningTests, WorkflowTests.testPlannerMove|PASS|
|D|Screen navigation, widget filtering, sensitive details excluded from snapshot|AppleIntegrationTests and WorkflowTests|PASS|
|D|Widget and icon installation, Dynamic Island, notification and alarm delivery, Face ID|Requires a signed iPhone build|BLOCKED|
|E|Input policy, exact browser destination, WebKit page transfer, swipe and reopen Focus|BrowserTests, WorkflowTests.testWebPanelAndFocusDismissal|PASS|
|E|Siri commands, speech locales, Spotlight and protected players|TestPlan.md|NOT TESTED|
|F|Fifteen panel types round trip, limit, front projection, inverse hits, gesture state and synthetic person depth|DomainTests, ProjectionTests, VectorTests, LayeringTests|PASS|
|F|World tracking, hand detection, actual person layering, room relocalization, thermals and jitter|Requires a supported physical iPhone|BLOCKED|
|G|Simulator and device compilation, tests and unsigned packaging|Workflow 52312618597 and local checksum|PASS|
|G|Signed installation and distribution|No signing identity or profiles supplied|BLOCKED|
