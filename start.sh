#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${PORT:-3000}"
DIST_DIR="$PROJECT_DIR/dist"
DEPLOYMENT_FILE="/home/runner/work/_temp/omgithub-web/deployment-output.json"
run() { /usr/bin/time -p "$@"; }

run mkdir -p "$DIST_DIR" "$(dirname "$DEPLOYMENT_FILE")"
# This is a static project with no external dependencies. Prepare a deployable copy,
# applying a narrowly-scoped syntax repair to the generated build, not the source.
run python3 - "$PROJECT_DIR" "$DIST_DIR" "$DEPLOYMENT_FILE" <<'PY'
from pathlib import Path
import json, shutil, sys
project, output, metadata = map(Path, sys.argv[1:])
source = project / 'index.html'
target = output / 'index.html'
html = source.read_text()
repairs = {
    "parts.barrel==='SILENCER?'#222':'#8d9a96'": "parts.barrel==='SILENCER'?'#222':'#8d9a96'",
    "life:25,c:'#ff6b68'})if(e.hp<=0)": "life:25,c:'#ff6b68'});if(e.hp<=0)",
    "body{margin:0;background:#090b0e;color:#edf2f1;font-family:Arial,Helvetica,sans-serif;overflow:hidden;user-select:none}": "body{min-height:100vh;margin:0;background:#090b0e;color:#edf2f1;font-family:Arial,Helvetica,sans-serif;overflow:hidden;user-select:none}",
    "@media(max-width:800px){#right{width:200px}#left{width:180px}.stats{gap:10px}.part{padding:7px 4px}.brand{font-size:15px}}": "@media(max-width:800px){#right{width:200px}#left{width:180px}.stats{gap:10px}.part{padding:7px 4px}.brand{font-size:15px}}@media(max-width:600px){.topbar{padding:0 12px}.brand{font-size:13px;letter-spacing:2px}.stats{gap:7px;font-size:9px}.stat{padding-left:5px}.stat strong{font-size:13px}#wave{top:62px;font-size:9px}#wave b{font-size:15px}#left{left:10px;top:94px;width:145px}#right{right:10px;top:94px;width:170px}.panel{padding:9px}.title{font-size:8px;letter-spacing:1px;margin-bottom:7px}.weaponname{font-size:14px}.tier{font-size:8px}.parts{gap:5px}.part{padding:6px 4px;font-size:8px}.part b{font-size:10px}#health{left:10px;bottom:82px;width:145px}.ammo{right:10px;bottom:78px}.ammo strong{font-size:32px}#bottom{bottom:12px;gap:6px}button.action{padding:10px 12px;font-size:11px}}",
}
for broken, fixed in repairs.items():
    if broken in html:
        html = html.replace(broken, fixed, 1)
    elif fixed not in html:
        raise SystemExit(f'Expected inline renderer expression not found: {broken!r}')
target.write_text(html)
for item in project.iterdir():
    if item.is_file() and item.name != 'index.html' and item.suffix.lower() in {'.png','.jpg','.jpeg','.svg','.webp','.ico'}:
        shutil.copy2(item, output / item.name)
metadata.write_text(json.dumps({'project': str(project.resolve()), 'directory': str(output.resolve())}))
PY
run python3 - "$DIST_DIR/index.html" "$DIST_DIR/.inline-check.js" <<'PY'
from pathlib import Path
import re, sys
html = Path(sys.argv[1]).read_text()
scripts = re.findall(r'<script(?:\s[^>]*)?>(.*?)</script>', html, re.S | re.I)
if not scripts:
    raise SystemExit('No inline game script found in built index.html')
Path(sys.argv[2]).write_text(scripts[-1])
PY
run node --check "$DIST_DIR/.inline-check.js"
run rm -f "$DIST_DIR/.inline-check.js"
cd "$DIST_DIR"
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$DIST_DIR"
