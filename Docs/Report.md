# PrePro 1.0.0 (9) source status

[App source](https://github.com/wpcgsblendmand0-blip/PrePro/tree/15cd7a8f21e26fc2ea343caf6140892c834ba936) · [Private build attempt](https://github.com/wpcgsblendmand0-blip/PrePro/actions/runs/52542338056) · [Build instructions](Build.md)

**No build 9 IPA was produced.** GitHub rejected both requests for the [standard Apple Silicon macOS 26 runner](https://github.blog/changelog/2026-02-26-macos-26-is-now-generally-available-for-github-hosted-runners/) before assigning a machine. The reported cause was an account billing or spending restriction. No payment setting was changed. This Windows workspace has no Xcode and the private repository has no registered self-hosted runners. Build 7 is the last verified IPA. It predates these changes.

## Changes awaiting iOS verification

- Five live web windows share a 15-panel AR room. Changing selection mutes other compatible players. A page script handles inline sizing, frame expansion and return. The least recently selected live page makes room for a sixth.
- **+ → Saved tabs** supports search, rename, reopening an existing window and deletion. Saved addresses have no separate count limit. Website sign-ins depend on the site and WebKit. Private windows are excluded from the app journal and backups. See [privacy](Privacy.md).
- Swipe down on empty AR space to hide the controls. Tap or swipe up to restore. Live pages can receive the restoring tap. Touch rotation remains available. Hand and body masks are smoothed. Vector gesture controls have been removed.
- **Place in front** requests the same camera-relative location every time and resets size, zoom state and rotation. Brief tracking loss holds the last pose. Sub-three-point changes are damped.
- A future reminder requests an AlarmKit alarm with the default sound. The reminder screen compares scheduled IDs and times to the saved records.

## Local checks

The syntax checker parsed 36 Swift files with no parser findings and checked the target count and portrait configuration. A reference calculation checked the normalized 5 by 5 filter for symmetry and monotonic transitions at 360 edge angles. This does not execute the Accelerate code.

On Windows, `python Tools/test_media.py --4k` injected the app's page script into five headless Chrome pages. Each played a generated 3840 × 2160, 24 fps H.264 video with an audio track inside a 560 × 340 viewport. Across six selection changes, all five advanced 2.24–2.27 seconds and their frame counters increased by 54–55 in the final run. Exactly one player's mute flag was off after each switch. Fit and exit, inline video and an embedded frame passed. Audio output was disabled. The desktop test did not measure iPhone decoding, dropped frames, speaker output, YouTube or WebKit compatibility.

The new Swift unit tests and simulator workflows require Xcode. Test camera tracking, hand edges, real sign-ins, simultaneous sound, video controls and alarms on a signed iPhone. See the [physical checks](TestPlan.md) and [acceptance log](Matrix.md). Prior test results below apply only to build 7.

---

# PrePro build 7 verification

[Private source at the tested commit](https://github.com/wpcgsblendmand0-blip/PrePro/tree/ea6e34deae8f83bed7ea28bc4efd31e3a42a0111) · [Xcode build and test logs](https://github.com/wpcgsblendmand0-blip/PrePro/actions/runs/52312618597) · [Signing guide](Build.md)

|Item|Result|
|---|---|
|Build|1.0.0 (7), iPhone portrait, iOS 26.0 or later|
|Source branch|prepro/vector-room|
|Commit|ea6e34deae8f83bed7ea28bc4efd31e3a42a0111|
|Release SDK|iphoneos26.2|
|Automated iPhone simulator tests|28 unit and integration tests plus 8 UI workflows passed|
|Package|PrePro-1.0.0-7-unsigned.ipa|
|SHA-256|0760d43e734ddbf63d219c7332bb93a9425b14752b507c3cc392a07d9b3a288a|
|Installation|Unsigned. Both targets need Apple signing and the same App Group.|

The private workflow builds the Release iPhone app and verifies the packaged extension separately from the simulator tests. The downloaded file passed the local archive check and its checksum matches the build runner. Tools/verify.py checks device family, deployment target, orientation, app identifiers, compiled catalog, 15 alternate icon entries, widget extension and unsigned status. The project has 16 SVG sources and 32 catalog images including previews.

## What changed

- Restored the newer app source, artwork and icons from the private feature branch after the local workspace reverted to the initial version. The original local snapshot is preserved separately.
- Removed the site header and thick window frame. A tracked panel retains its anchor while the native view updates. Both sides of the window are readable. The user can lock, drag, resize or rotate with touch. Focus and the plane use the same WebKit view. The most recent three web panels can remain loaded.
- Added camera-based Vector gestures, optional person and hand layering, automatic room mapping and automatic placement when the saved space cannot be matched. See the [interaction guide](Guide.md#hands-and-depth).
- Separated password changes from removal, verified Keychain deletion before showing the lock as disabled, and added a full simulator setup, restart, unlock, removal and second restart test.
- Added Projects and Renders to the quick panel choices, creation inside Focus and a way to report actual frame counts from an external renderer.

## What the tests establish

The simulator covers project and story creation, saved settings across launch, Planner drag and drop, render transitions, password setup, password removal, URL entry, Focus dismissal and project detail navigation from an AR panel. A live WebKit form transfer test checks page state. Synthetic tests exercise gesture timing, window scale restoration, camera projection and occlusion by nearer pixels. Simulator captures show the fallback panel list because camera tracking needs a supported iPhone.

The simulator ran iOS 26.2 on an iPhone 17 Pro profile using Xcode 26.3. The release compiler issued a Swift concurrency warning for handing a camera pixel buffer to the Vision queue. The current code processes one read-only frame at a time. Review this boundary before moving the project to strict Swift 6 checking.

## Remaining device checks

The camera, exact tracking precision, backside alignment, jitter, finger recognition, people occlusion, map recovery and sustained frame rate need a physical device. Hand-only depth is approximate. ARKit can relocalize when it recognizes the same physical room. Changing rooms or missing the match can replace the last saved map with a fresh layout. No universal 4K at 60 fps, zero flicker or protected streaming compatibility was established. Test Face ID, Siri, notifications, AlarmKit, shared widgets and Live Activities on a provisioned iPhone. See the [acceptance matrix](Matrix.md) and [device plan](TestPlan.md).

To reproduce the local screenshot gallery after downloading the workflow artifact, run `python3 Tools/screens.py Build/52312618597` with its files in that directory. The gallery links directly to the unmodified captures.
