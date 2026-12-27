#!/bin/bash
set -euo pipefail
mkdir -p Build
export DEVELOPER_DIR="$(find /Applications -maxdepth 1 -name 'Xcode_26*.app' | sort -V | tail -1)/Contents/Developer"
if [[ ! -d "$DEVELOPER_DIR" ]]; then export DEVELOPER_DIR="$(xcode-select -p)"; fi
stage=${1:-all}
common=(-project PrePro.xcodeproj -scheme PrePro -derivedDataPath Build/DD)
if [[ "$stage" == all || "$stage" == simulator ]]; then
xcodebuild -version
xcodebuild -showsdks
xcrun simctl list devices available
command -v xcodegen || HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
xcodegen generate
xcodebuild "${common[@]}" -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build 2>&1 | tee Build/simulator.log
fi
if [[ "$stage" == all || "$stage" == device ]]; then
xcodebuild "${common[@]}" -destination 'generic/platform=iOS' -configuration Release CODE_SIGNING_ALLOWED=NO build 2>&1 | tee Build/device.log
mkdir -p Build/Payload
ditto Build/DD/Build/Products/Release-iphoneos/PrePro.app Build/Payload/PrePro.app
(cd Build && ditto -c -k --keepParent Payload PrePro-unsigned.ipa && shasum -a 256 PrePro-unsigned.ipa | tee SHA256SUMS)
python3 Tools/verify.py Build/PrePro-unsigned.ipa | tee Build/package.log
fi
if [[ "$stage" == all || "$stage" == test ]]; then
phone=$(xcrun simctl list devices available -j | python3 -c 'import sys,json
devices=json.load(sys.stdin)["devices"]
print(next(d["udid"] for k in sorted(devices,reverse=True) if "iOS-26" in k for d in devices[k] if "iPhone" in d["name"]))')
xcodebuild "${common[@]}" -destination "platform=iOS Simulator,id=$phone" -parallel-testing-enabled NO -resultBundlePath Build/Tests.xcresult test 2>&1 | tee Build/tests.log
fi
