"""Source checks only. Run at repository root with tree-sitter and tree-sitter-swift installed."""
import sys, plistlib
from pathlib import Path
sys.path.insert(0,'.checks')
import yaml, tree_sitter_swift
from tree_sitter import Language, Parser
parser = Parser(Language(tree_sitter_swift.language()))
project=yaml.safe_load(Path('project.yml').read_text())
assert len(project['targets'])==4
assert plistlib.loads(Path('Config/App.plist').read_bytes())['UISupportedInterfaceOrientations']==['UIInterfaceOrientationPortrait']
errors=[]
def walk(node):
    if node.type=="ERROR" or node.is_missing:
        errors.append((str(path),node.start_point, node.text[:90]))
    elif node.has_error:
        for c in node.children: walk(c)
sources=[p for d in ['Core','Shared','App','Widgets','Tests','UITests'] for p in Path(d).rglob("*.swift")]
for path in sources: walk(parser.parse(path.read_bytes()).root_node)
print("Source check:", len(sources),"Swift files,",len(errors),"parser findings. Four targets and portrait plist checked.")
for e in errors[:25]: print(e)
sys.exit(bool(errors))
