#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --product Chrona
binary="$(swift build --show-bin-path)/Chrona"
python3 - "$binary" <<'PY'
import os, subprocess, sys, tempfile
from pathlib import Path
with tempfile.TemporaryDirectory() as temp:
    env = dict(os.environ, HOME=temp, CFFIXED_USER_HOME=temp, TMPDIR=temp+"/")
    result=subprocess.run([sys.argv[1],"--preview","--check-modes"],capture_output=True,
                          text=True,env=env,timeout=30)
    assert result.returncode==0 and "Mode isolation checks passed" in result.stdout, result
    assert not (Path(temp)/"Library/Application Support/Chrona/history.sqlite").exists()
    print(result.stdout.strip())
PY
