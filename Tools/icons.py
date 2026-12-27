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
'''<defs>
<radialGradient id="night" cx=".25" cy=".05" r="1.18"><stop stop-color="#244280"/><stop offset=".6" stop-color="#0c183d"/><stop offset="1" stop-color="#090b24"/></radialGradient>
<linearGradient id="edge" x1="0" y1="0" x2=".74" y2="1"><stop stop-color="#f8feff"/><stop offset=".42" stop-color="#6dfaff"/><stop offset="1" stop-color="#be8aff"/></linearGradient>
<linearGradient id="lens" x1="0" x2=".94" y1="0" y2="1"><stop stop-color="#22e6ee"/><stop offset=".44" stop-color="#0876ff"/><stop offset=".76" stop-color="#5640e3"/><stop offset="1" stop-color="#ad65ed"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#a0ffff"/><stop offset=".5" stop-color="#91cdff" stop-opacity=".08"/><stop offset="1" stop-color="#fff" stop-opacity=".45"/></linearGradient>
<linearGradient id="slate" x1=".25" y1="0" x2=".6" y2="1"><stop stop-color="#a7fcff"/><stop offset="1" stop-color="#19b5f6"/></linearGradient>
</defs>
<g stroke="none">
<rect width="100" height="100" fill="url(#night)"/>
<rect x="23" y="33" width="61" height="49" rx="11" fill="#aa4aea" transform="rotate(11 53 57)"/>
<rect x="19" y="32" width="63" height="49" rx="11" fill="url(#lens)" stroke="url(#edge)" stroke-width="1.4"/>
<path d="M20 49v18q0 13 12 13h38q9 0 11-8C56 83 41 54 20 49z" fill="url(#rim)" opacity=".42"/>
<path d="M19 43h63v2H19z" fill="#0a3173" opacity=".6"/>
<g transform="rotate(-12 19 34)">
<path d="M19 34V29Q19 21 27 21H74Q82 21 82 29V34Z" fill="url(#slate)" stroke="#d0ffff" stroke-width="1.2"/>
<path d="M28 34l9-13h9l-9 13zm18 0l9-13h9l-9 13zm18 0l9-13q5 0 7 3l-7 10z" fill="#112d68"/>
</g>
<path d="M43 52Q43 49 46 50L63 60Q66 62 63 64L46 74Q43 75 43 72Z" fill="#172679" opacity=".42"/>
<path d="M43 51Q43 48 46 49L63 59Q66 61 63 63L46 73Q43 74 43 71Z" fill="#fff"/>
</g>''',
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
