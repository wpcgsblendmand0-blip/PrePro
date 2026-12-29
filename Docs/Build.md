# Building and installing PrePro

Use a Mac with a compatible Xcode 26 installation and iOS 26 simulator runtime. The deployment floor is iOS 26.0. The Windows workspace contains the sources and project generator inputs. Check [Apple’s Xcode system requirements](https://developer.apple.com/support/xcode/) before selecting a Mac. The private workflow runs only on manual dispatch and requests GitHub’s [standard macOS 26 Apple Silicon runner](https://github.blog/changelog/2026-02-26-macos-26-is-now-generally-available-for-github-hosted-runners/). Check the private repository's Actions budget before dispatching additional runs.

## Private GitHub build

When the account has included runner minutes available, use **Actions → iOS verification → Run workflow**, choose **prepro/vector-room** and leave **Run domain tests only** unchecked. The workflow packages the iPhone app and extension, runs simulator tests and uploads a private artifact. Verify the run completed successfully before using its output. A GitHub account block prevents a job from starting regardless of the selected Mac image.

## Reproduce

```sh
git clone https://github.com/wpcgsblendmand0-blip/PrePro.git
cd PrePro
git switch prepro/vector-room
brew install xcodegen
swift test
xcodegen generate
xcodebuild -project PrePro.xcodeproj -scheme PrePro -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project PrePro.xcodeproj -scheme PrePro -destination 'generic/platform=iOS' -configuration Release CODE_SIGNING_ALLOWED=NO build
```

Run `bash Tools/ci.sh` from a clean checkout for both builds, unsigned packaging and the simulator tests. Its generated output goes under Build. The workflow uploads logs and available products into a private Actions artifact with seven-day retention. The script chooses an installed Xcode 26 and a matching iPhone simulator. Ensure an old Build/Tests.xcresult directory is moved aside before rerunning. To inspect packaging use `python3 Tools/verify.py Build/PrePro-unsigned.ipa`. An unsigned package is for inspection only. It cannot be directly installed.

The checked-in catalog requires no Python dependencies to build. Regeneration uses Python 3, Pillow and resvg-py with `python3 Tools/icons.py`. The optional syntax tool uses PyYAML, tree-sitter and tree-sitter-swift. Xcode's Swift compiler remains authoritative.

## Personal device installation

1. Generate the project, open PrePro.xcodeproj and sign in to Xcode with the development Apple Account. Select a team in Signing & Capabilities on **both** PrePro and PreProWidgets. Enable automatic signing.
2. If the app identifier is unavailable, change PREPRO_ID in project.yml to a unique reverse DNS identifier and regenerate. The extension adds .widgets. Register the matching group with the prefix group. followed by the app identifier. Enable the same App Groups capability for both targets. Verify the expanded entitlement and PreProGroup Info property agree. Changing a production bundle ID creates a different sandbox. Export data first.
3. Connect a compatible iPhone, trust the Mac, enable Developer Mode when requested and select that device in the PrePro scheme. Resolve signing diagnostics using Xcode. Build and Run installs the signed development build. Confirm the extension appears and shares the right data before relying on it.
4. Personal Teams use time-limited development profiles and may lack required capabilities. Distribution and capabilities depend on Apple program membership. See [Apple account guidance](https://developer.apple.com/help/account/basics/about-your-developer-account) and [testing on development devices](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices). Do not remove the group entitlement to disguise a provisioning failure.

## Signed export

With an eligible team, valid certificates and profiles for the app and extension, select the generic iOS device destination and choose Product → Archive. In Organizer, validate the archive and use Distribute App with the appropriate authorized development or registered-device export method. Choose Export locally. Do not upload or submit. Save the export options created for that team locally outside Git. The equivalent build commands after configuring signing are below.

```sh
xcodebuild -project PrePro.xcodeproj -scheme PrePro -configuration Release -destination 'generic/platform=iOS' -archivePath Build/PrePro.xcarchive DEVELOPMENT_TEAM="$TEAM_ID" archive
xcodebuild -exportArchive -archivePath Build/PrePro.xcarchive -exportOptionsPlist "$EXPORT_OPTIONS" -exportPath Build/Signed
shasum -a 256 Build/Signed/*.ipa
```

Use Xcode's Devices and Simulators window to install an appropriately signed development IPA on a provisioned device. See [Apple’s distribution documentation](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases/). No signing identity, provisioning profile or export credential is included here.
