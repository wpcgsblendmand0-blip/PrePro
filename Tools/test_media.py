"""Optional offline check of the actual page script in five desktop video pages.

Requires Python, Playwright, Chrome and FFmpeg. This cannot test iPhone decoding
limits, iOS sound output, protected streams or WebKit's native media controls.
"""
from pathlib import Path
import subprocess
import sys
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]
swift = (root / "App/WindowMedia.swift").read_text(encoding="utf-8")
script = swift.split('script = #"""', 1)[1].split('"""#', 1)[0]
uhd = "--4k" in sys.argv
size = "3840x2160" if uhd else "160x90"
rate = 24 if uhd else 12
media = subprocess.run([
    "ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"testsrc2=s={size}:r={rate}",
    "-f", "lavfi", "-i", "sine=frequency=440", "-t", "24",
    "-c:v", "libx264", "-preset", "ultrafast", "-crf", "43" if uhd else "36", "-c:a", "aac",
    "-movflags", "frag_keyframe+empty_moov", "-f", "mp4", "pipe:1"
], check=True, capture_output=True).stdout
source = "https://fixture.invalid/local.mp4"
html = '<!doctype html><div style="transform:scale(.8)"><video id="v" src="' + source + '"></video></div>'
with sync_playwright() as pw:
    browser = pw.chromium.launch(channel="chrome", headless=True,
        args=["--mute-audio", "--autoplay-policy=no-user-gesture-required"])
    context = browser.new_context(viewport={"width": 560, "height": 340}, offline=True)
    # Respond from memory. A data: URL large enough for 4K can swamp driver logs.
    context.route("https://fixture.invalid/**", lambda route: route.fulfill(
        content_type="video/mp4",body=media) if route.request.url == source else route.fulfill(
        content_type="text/html",body=html))
    pages = []
    errors = []
    for index in range(5):
        page = context.new_page()
        page.add_init_script(script.replace("__initialQuiet__", "false" if index == 0 else "true"))
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.set_default_timeout(15000)
        page.goto(f"https://fixture.invalid/page/{index}")
        page.evaluate("v.loop=true; v.play()")
        assert page.evaluate("v.videoWidth + 'x' + v.videoHeight") == size
        assert page.evaluate("v.muted") == (index != 0)
        page.evaluate("v.requestFullscreen()")
        assert page.evaluate("document.fullscreenElement === v && v.playsInline")
        assert page.evaluate("v.getBoundingClientRect().width === 560 && v.getBoundingClientRect().height === 340")
        pages.append(page)
    frames = [p.evaluate("v.getVideoPlaybackQuality().totalVideoFrames") for p in pages]
    initial = [p.evaluate("v.currentTime") for p in pages]
    for selected in [0, 3, 4, 2, 1, 0]:
        for i, p in enumerate(pages):
            p.evaluate("quiet=>preproWindow.select(quiet)", i != selected)
        pages[selected].wait_for_timeout(350 if uhd else 180)
        states = [p.evaluate("[v.muted,v.paused,document.fullscreenElement===v]") for p in pages]
        assert states == [[i != selected, False, True] for i in range(5)], states
    progress = [round(p.evaluate("v.currentTime") - before, 2) for p, before in zip(pages, initial)]
    assert all(delta > 0.5 for delta in progress), progress
    print("Five", size, "inline videos, six selection changes. Playback advances in seconds:", progress)
    deltas = [p.evaluate("v.getVideoPlaybackQuality().totalVideoFrames") - n for p,n in zip(pages,frames)]
    print("Frame counter increases:", deltas)
    assert all(d > 0 for d in deltas), deltas
    for p in pages:
        p.evaluate("document.exitFullscreen()")
        assert p.evaluate("document.fullscreenElement === null && !document.querySelector('[data-prepro-fit]')")
    page = pages[0]
    page.evaluate("preproWindow.select(true); v.muted=false;")
    assert page.evaluate("v.muted")
    page.evaluate("preproWindow.select(false);")
    assert page.evaluate("!v.muted")
    page.evaluate("v.webkitEnterFullscreen()")
    page.get_by_role("button", name="Exit window fullscreen").click()
    assert page.evaluate("!document.fullscreenElement")
    page.evaluate("""() => { let frame=document.createElement('iframe');frame.srcdoc='<video></video>';document.body.append(frame) }""")
    inner = page.frame_locator("iframe").locator("video")
    inner.wait_for(state="attached")
    inner.evaluate("v => v.requestFullscreen()")
    page.wait_for_function("document.fullscreenElement?.tagName==='IFRAME'")
    page.evaluate("preproWindow.select(true)")
    page.wait_for_function("document.querySelector('iframe').contentDocument.querySelector('video').muted")
    page.evaluate("document.exitFullscreen()")
    page.wait_for_function("!document.querySelector('iframe').contentDocument.fullscreenElement")
    assert not errors, errors
    print("Passed selected-only mute flags, playback continuity, fit/exit, new media and embedded frame controls.")
    browser.close()
