"""Build opaque 1024px icons from original paths. Requires Pillow and resvg-py."""
from pathlib import Path
from io import BytesIO
import json, sys
sys.path.insert(0, ".checks")
from resvg_py import svg_to_bytes
from PIL import Image
colors = ["141836 415ef8 87ffe2","151718 30383e efbd72","180d23 ab2857 ffbe70","301341 665cee aaeafa",
          "053329 008985 c8fb72","191012 904532 ffe19a","111827 263497 6cf1f7","100e16 543462 eda7fe",
          "052742 00608e 4bf7de","31162a c63676 ffc185","161615 5d615a e2ff69","3b0e22 922b34 f3ae87",
          "04283e 157f9c fcf185","162541 824cf8 f997dc","1b112e 8540a6 febc54","050505 272728 ededed"]
# Distinct silhouettes, shared geometry and palette treatment.
marks = [
'<path d="M31 77V25h24a17 17 0 0 1 0 34H44"/><path fill="ACC" stroke="none" d="M46 33l16 9-16 9z"/>',
'<rect x="21" y="33" width="58" height="42" rx="6"/><path d="M21 32L76 20M39 29l-7-9M59 25l-7-9"/><path stroke="ACC" d="M35 54l10 10 20-20"/>',
'<circle cx="50" cy="50" r="30"/><circle stroke="ACC" cx="50" cy="50" r="14"/><path d="M50 12v14M50 74v14M12 50h14M74 50h14"/>',
'<path d="M21 44v-19h19m20 0h19v19m0 12v19H60m-20 0H21V56"/><path stroke="ACC" d="M43 37l19 13-19 13z"/>',
'<path d="M23 32l27-15 27 15v36L50 83 23 68zM23 32l27 16 27-16"/><path stroke="ACC" d="M50 48v35"/>',
'<path d="M25 68V23h45M35 78h40V34"/><path stroke="ACC" d="M37 58l10 8 18-25"/>',
'<path d="M27 22v56l47-28z"/><path stroke="ACC" d="M51 21l25 15M51 79l25-15"/>',
'<path d="M19 50h60M25 32h48M25 68h48"/><path stroke="ACC" d="M36 24v16M62 42v16M45 60v16"/>',
'<path d="M20 51v-4m12 15V38m12 36V26m12 38V36m12 33V31m12 23v-8"/><path stroke="ACC" d="M44 74V26"/>',
'<circle cx="50" cy="50" r="30"/><path stroke="ACC" d="M50 31v20l14 9M42 12h16"/>',
'<path d="M19 33l31-15 31 15-31 16zM19 49l31 16 31-16"/><path stroke="ACC" d="M19 65l31 16 31-16"/>',
'<path d="M24 24h52v52H24zM24 39h52M39 24v15M61 24v15"/><path stroke="ACC" d="M38 57h24"/>',
'<path d="M23 68l9-18 29-29 16 16-29 29-25 9zM52 31l16 16"/><path stroke="ACC" d="M56 75h21"/>',
'<path d="M22 48l15-19 13 15 12-15 16 19-28 31z"/><path stroke="ACC" d="M32 49h36"/>',
'<path d="M21 30h21l8 9h29v34H21z"/><path stroke="ACC" d="M41 49l16 8-16 8z"/>',
'<path d="M26 74V26h20a13 13 0 0 1 0 26H26"/><path stroke="ACC" d="M48 74V49h15a12 12 0 0 1 0 24H48"/>']
root = Path("App/Assets.xcassets")
def catalog(path, images=None):
    path.mkdir(parents=True,exist_ok=True)
    obj = {"info":{"author":"xcode","version":1}}
    if images: obj["images"]=images
    (path/"Contents.json").write_text(json.dumps(obj,indent=2)+"\n")
catalog(root)
Path("Artwork").mkdir(exist_ok=True)
for i, mark in enumerate(marks):
    a,b,c=colors[i].split()
    name = f"Mark{i}" if i else "AppIcon"
    svg=f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="1024" height="1024">
<defs><linearGradient id="g" x1="0" y1="1" x2="0.8" y2="0"><stop stop-color="#{a}"/><stop offset="1" stop-color="#{b}"/></linearGradient></defs>
<rect width="100" height="100" fill="url(#g)"/>
<g fill="none" stroke="#fff" stroke-width="{8 if i == 0 else 5}" stroke-linejoin="round" stroke-linecap="round">{mark.replace("ACC","#"+c)}</g>
</svg>'''
    Path("Artwork",name+".svg").write_text(svg)
    folder=root/(name+".appiconset")
    catalog(folder,[dict(filename="icon.png",idiom="universal",platform="ios",size="1024x1024")])
    img=Image.open(BytesIO(svg_to_bytes(svg_string=svg))).convert("RGB")
    assert img.size==(1024,1024)
    img.save(folder/"icon.png")
    preview=root/(f"Preview{i}.imageset")
    catalog(preview,[dict(filename="preview.png",idiom="universal",scale="1x")])
    img.resize((192,192),Image.Resampling.LANCZOS).save(preview/"preview.png")
