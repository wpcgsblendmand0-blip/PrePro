"""Build a local gallery from the unmodified XCUITest captures."""
from pathlib import Path
import html
import json
import sys

root = Path(sys.argv[1])
captures = root / 'Screens'
manifest = json.loads((captures / 'manifest.json').read_text(encoding='utf-8'))
images = {}
for result in manifest:
    for entry in result['attachments']:
        label = entry['suggestedHumanReadableName'].split('_', 1)[0]
        if not label.startswith('PrePro-'):
            continue
        image = Path(entry['exportedFileName']).name
        if (captures / image).is_file():
            images[label[7:]] = (image, entry['deviceName'])

order = ['Home', 'Studio', 'Project-list', 'Project-overview', 'Render', 'Dashboard', 'Creative-tools',
         'Planner', 'Agenda', 'Settings', 'Appearance', 'App icon', 'Dashboard-options', 'Reminders',
         'Widgets', 'Password', 'AR-fallback', 'Controls-hidden', 'Project-panel', 'Browser']
items = []
for key in order:
    if key not in images:
        continue
    file, device = images[key]
    label = 'AR panel list' if key == 'AR-fallback' else key.replace('-', ' ')
    items.append(f'<a href="Screens/{html.escape(file)}"><h2>{html.escape(label)}</h2>'
                 f'<img src="Screens/{html.escape(file)}" alt="{html.escape(label)}" loading="lazy"></a>')
if not items:
    raise SystemExit("No captures in the simulator test results")
page = """<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>PrePro · Simulator captures</title>
<style>
:root{font:17px/1.4 system-ui,sans-serif;background:#f0f6ff;color:#0f2444}
body{padding:3vw;margin:auto;max-width:1550px}
h1{letter-spacing:-.05em;margin:0;font-size:clamp(38px,6vw,64px)}
h2{font-size:1.15rem;letter-spacing:-.02em}
p{margin:.25em 0 1.5em;color:#485e7c}
main{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(290px,100%),1fr));gap:28px}
a{color:inherit;text-decoration:none}a:hover,a:focus-visible{color:#0069c8}
img{display:block;width:100%;aspect-ratio:1206/2622;border-radius:27px;box-shadow:0 10px 26px #14375920}
</style><body><h1>PrePro</h1>
"""
page += f'<p>{html.escape(device)} simulator · Open a capture for full resolution. The simulator shows the AR panel list without camera tracking.</p>'
page += '<main>' + '\n'.join(items) + '</main></body></html>'
(root / 'Screens.html').write_text(page, encoding='utf-8')
print('Gallery includes', len(items), 'simulator captures.')
