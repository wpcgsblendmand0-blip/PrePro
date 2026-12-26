"""Validate the unsigned artifact without extracting it. Only use with your own build."""
import sys,hashlib,plistlib,zipfile,json
from pathlib import Path
path=Path(sys.argv[1])
with zipfile.ZipFile(path) as ipa:
    assert ipa.testzip() is None
    app="Payload/PrePro.app/"
    wid=app+"PlugIns/PreProWidgets.appex/"
    names=ipa.namelist()
    for base,exe in [(app,"PrePro"),(wid,"PreProWidgets")]:
        info=plistlib.loads(ipa.read(base+"Info.plist"))
        assert info['MinimumOSVersion'].startswith("26.")
        assert info["UIDeviceFamily"]==[1]
        assert info["CFBundleExecutable"]==exe
        assert ipa.getinfo(base+exe).file_size > 0
        assert base+"embedded.mobileprovision" not in names
        assert base+"_CodeSignature/CodeResources" not in names
        assert info["PreProGroup"]=="group.com.groviasta.prepro"
        report={key:info.get(key) for key in ["CFBundleIdentifier","CFBundleVersion","DTSDKName","DTXcode","MinimumOSVersion","UIDeviceFamily"]}
        print(json.dumps(report))
        if exe=="PrePro":
            assert info["UISupportedInterfaceOrientations"]==["UIInterfaceOrientationPortrait"]
            icons=info['CFBundleIcons']['CFBundleAlternateIcons']
            assert set(icons)=={f"Mark{i}" for i in range(1,16)},list(icons)
            assert app+"Assets.car" in names
            print("Verified 15 named alternate icons, portrait app and compiled catalog")
        else:
            assert info["NSExtension"]["NSExtensionPointIdentifier"]=="com.apple.widgetkit-extension"
    print("Unsigned packaging verified. Signing and device validation required.")
    print(hashlib.sha256(path.read_bytes()).hexdigest(),path.name)
