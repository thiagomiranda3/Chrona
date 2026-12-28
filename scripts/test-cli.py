"""Exercise the debug helper with a synthetic grant and isolated SQLite database."""
import base64
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import uuid

with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    path = root / "test.sqlite"
    env = dict(os.environ, HOME=temp, CFFIXED_USER_HOME=temp, TMPDIR=temp+"/", CHRONA_TEST_DATABASE=str(path))
    key = str(uuid.uuid4()) + str(uuid.uuid4())
    grant = dict(id=str(uuid.uuid4()), name="Example", scopes=["totals", "applications"], days=7,
                 expires=2_000_000_000, digest=base64.b64encode(hashlib.sha256(key.encode()).digest()).decode())
    db = sqlite3.connect(path)
    db.executescript("""
        CREATE TABLE apps(id TEXT PRIMARY KEY, name TEXT, category TEXT, tags TEXT, groupName TEXT, color TEXT, rating TEXT, ignored BOOLEAN, idleMinutes INTEGER, project TEXT);
        CREATE TABLE sessions(id TEXT PRIMARY KEY, app TEXT, start DATETIME, end DATETIME, project TEXT, domain TEXT, reason TEXT);
        CREATE TABLE settings(key TEXT PRIMARY KEY, value BLOB);
        INSERT INTO apps VALUES ('sample.id','Sample','Development','','','','Neutral',0,0,'');
    """)
    now = datetime.now(timezone.utc).replace(microsecond=0,tzinfo=None)
    db.execute("INSERT INTO sessions VALUES ('1','sample.id',?,?,'private-client','secret.example','switch')",
               (str(now-timedelta(minutes=35)),str(now-timedelta(minutes=5))))
    db.execute("INSERT INTO settings VALUES ('clients.v1',?)",(json.dumps([grant]).encode(),))
    db.commit()

    def run(*args, ok=True):
        result = subprocess.run([sys.argv[1], "--cli", *args], env=env, text=True,
                                input=key+"\n", capture_output=True, timeout=10)
        assert (result.returncode == 0) == ok, result.stderr
        assert all(item not in result.stdout+result.stderr for item in [key,"private-client","secret.example"])
        if not ok:
            assert not result.stdout
        return result.stdout

    assert json.loads(run("total","--days","2"))["rows"][0]["seconds"] == 1800
    assert '"sample.id","Sample",1800' in run("app","--format","csv","--days","2")
    assert "Sample · 30m" in run("app","--days","2","--format","text")
    for args in [("total","--professional"),("total","--days","8"),("week",),
                 ("app","--category","Development"),("total","--offset","-1"),("app","--app","x","--app","y")]:
        run(*args, ok=False)
    assert not (root / "Professional").exists()
    log = json.loads(db.execute("SELECT value FROM settings WHERE key='access.v1'").fetchone()[0])
    assert len(log) == 3 and log[0]["permissions"] == ["applications","totals"]
    db.execute("DELETE FROM settings WHERE key='clients.v1'")
    db.commit()
    run("total",ok=False)
    db.close()
    print("Local API scopes, filters, audit, formats and revocation passed")
