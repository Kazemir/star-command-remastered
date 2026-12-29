"""Compare the HUD and menu layout of an exported pack with the project.

  python3 tools/check_export.py "build/macOS/Star Command • Remastered.app"
  python3 tools/check_export.py build/web/index.pck
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
GODOT=os.environ.get('GODOT','/Applications/Godot.app/Contents/MacOS/Godot')

def layout(*source):
    # Outside the project folder, or Godot would prefer it to the pack.
    with tempfile.TemporaryDirectory() as tmp:
        run=subprocess.run([GODOT,'--headless',*source,'--script',str(ROOT/'tools/layout_dump.gd')],cwd=tmp,capture_output=True,text=True,timeout=60)
    rows=[l for l in run.stdout.splitlines() if l.startswith('RECT ')]
    if run.returncode or len(rows)<100: sys.exit(f'layout dump failed: {run.stdout[-500:]}{run.stderr[-500:]}')
    return rows

pack=Path(sys.argv[1]).resolve()
if pack.suffix=='.app': pack=next(pack.glob('Contents/Resources/*.pck'))
project,exported=layout('--path',str(ROOT/'game')),layout('--main-pack',str(pack))
lost=sorted(set(project)-set(exported))
extra=sorted(set(exported)-set(project))
for row in lost: print('project ',row[5:])
for row in extra: print('exported',row[5:])
if lost or extra: sys.exit('FAIL the exported layout differs')
print(f'OK {len(project)} controls match {pack.name}')
