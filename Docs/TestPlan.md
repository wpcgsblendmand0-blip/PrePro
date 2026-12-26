# Release test plan

Record the commit, build number, hardware, OS, Xcode, locale, timezone, accessibility configuration and test data size for each run. Attach logs or a screen recording with private data removed. A successful compilation is insufficient for a behavior check. Run on the smallest supported iPhone size, a large iPhone, an iOS 26.0 device and a recent compatible release. Stop release for data loss, lock bypass, navigation failure, unsupported distribution or broken tracking.

## Repeatable automation

Run swift test and the PrePro scheme test action as described in Build.md. Verify the unsigned artifact with Tools/verify.py. Read the result bundle in Xcode. Repeat with airplane mode and after killing the app at each important save. Include large text, VoiceOver, contrast, Reduce Motion and Reduce Transparency on manual passes.

|Area|Exercise|Expected observation|
|---|---|---|
|Startup and navigation|Cold start offline, tap and drag all six destinations, reselect, open editor, open keyboard, rotate, dismiss, repeat after background and relaunch|No hidden destination, blocked touches or landscape layouts. Saved items survive.|
|Lock|Enable PIN with and without Face ID, retry bad input, background and idle, cancel biometrics, open a deep link, change then disable with current PIN|Retry delay persists, app switcher hides work, protected data stays unavailable until successful authentication. Verify group cache and Spotlight are cleared.|
|Dashboard|Empty library, add actual work, reorder, hide, reset and scope by project. Exercise all cards|Counts match filtered records. No synthetic values. Required completion excludes cancelled tasks.|
|Projects|Create, edit, duplicate with and without tasks, pin, favorite, archive, search, filter, change view, bulk delete, restore, and cancel permanent deletion|Relationships remain valid. Completion with pending required tasks warns. Final permanent deletion cascades after explicit confirmation.|
|Writing|Create each Studio kind, edit and close a draft, undo, snapshot, restore, verify former current text survives. Switch scene order and FPS|Native keyboard works. Text and version history persist. Positive frame count rounds up.|
|Planner|Adjacent and overlapping blocks, zero-task projects, dependencies, DST, late occurrences, one versus future edits, skipped and repeated notification actions|Conflicts exclude touching endpoints. No dependency cycles, fabricated completions or duplicate future instance.|
|Time|Start two renders and a focus session, pause one, terminate, resume, revise actual count, extend estimate, restart and cancel|Each timer retains its own elapsed intervals. Zero means confirmation. No project is implicitly finished.|
|Storage|Test valid, oversized, incompatible and truncated backups. Cancel a replacement. Force a failed write in a disposable test container. Relaunch and compare the original.|No changes after failure or cancel. Validate data protection attributes. Exercise database migration before adding a schema.|
|Retention|Inject times before and at each expiry date, including leap years. Delete descendants separately, then restore a parent. Test warning dates and batches above 50.|Eligible records alone expire. Active children and unrelated work survive.|
|Settings|Exercise every theme, primary and alternate icon, defaults, accessibility override, privacy switch, reset and separate erase confirmation|Choices survive restart, previews correspond to icons, and cancel is side-effect free.|

## Physical device gates

- Add every widget on each supported family with empty, populated, locked and stale snapshots. Check project filters, target routing, deleted targets, capture sheet, duplicate interactive actions, pause and resume from suspension. Exercise supported Live Activities with an active and a long job. Inspect Dynamic Island and stale dismissal.
- Independently deny, allow and revoke each permission. Check all 15 notification categories, request limits, time changes, snooze, foreground and terminated responses, obsolete request cancellation and explicit AlarmKit alerts. Test with Focus, a locked device and a paired watch if available. Do not infer guaranteed delivery.
- Test English, Hindi and Punjabi recognition on each available speech locale in airplane mode. Check unavailable states, edit/cancel transcript, preview and approve changes, voice feedback and microphone shutdown. Try model-disabled and unavailable states. Check that generated prose never changes work automatically.
- Load a real HTTPS page, search, navigate, reload, reject malformed and insecure addresses, lose connectivity, restore it, try a restricted site using Safari and play permitted media. Check muted and inactive behavior, keyboard, external links and orientation.
- On a physical iPhone without relying on LiDAR, add one panel of each of the 15 types. Reject a sixteenth via add, duplicate and import. Walk around the room, select, drag, resize, rotate, lock, minimize, show, reset, duplicate and close. Open each focus view, edit shared tasks and stories, complete work and verify panel updates. Take an allowed page preview, test offline and switch audio sources. Save a room map, interrupt tracking, relaunch in the same room and in a different room. Verify guidance and repositioning. Repeat after denying camera access using the list. Run a sustained 30-minute session and record thermal state, memory high-water mark, frame pacing, battery, leaks, stalls and tracking drift using Instruments. Record model and OS. No simulator result can pass this gate.
