"""Generate explicit Info and entitlement files. The build uses the checked-in output."""
import plistlib
from pathlib import Path
base = dict(CFBundleDisplayName="PrePro", CFBundleExecutable="$(EXECUTABLE_NAME)",
    CFBundleIdentifier="$(PRODUCT_BUNDLE_IDENTIFIER)", CFBundleName="$(PRODUCT_NAME)",
    CFBundlePackageType="$(PRODUCT_BUNDLE_PACKAGE_TYPE)", CFBundleShortVersionString="$(MARKETING_VERSION)",
    CFBundleVersion="$(CURRENT_PROJECT_VERSION)", PreProGroup="group.$(PREPRO_ID)")
def write(name, values):
    Path("Config").mkdir(exist_ok=True)
    Path("Config",name).write_bytes(plistlib.dumps(values))
write("App.plist", dict(base, UILaunchScreen={}, UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait"],
    UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False),
    CFBundleURLTypes=[dict(CFBundleURLName="$(PREPRO_ID)",CFBundleURLSchemes=["prepro"])],
    NSSupportsLiveActivities=True,
    NSCameraUsageDescription="Place planning panels in your room using AR.",
    NSMicrophoneUsageDescription="Dictate text while you use the microphone control.",
    NSSpeechRecognitionUsageDescription="Transcribe your commands and stories on this device.",
    NSFaceIDUsageDescription="Unlock your local PrePro workspace.",
    NSAlarmKitUsageDescription="Ring for events you explicitly mark as alarms."))
write("Widget.plist", dict(base,NSExtension=dict(NSExtensionPointIdentifier="com.apple.widgetkit-extension")))
write("Group.entitlements", {"com.apple.security.application-groups":["group.$(PREPRO_ID)"]})
