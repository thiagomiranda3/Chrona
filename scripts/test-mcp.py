from pathlib import Path
import json, sqlite3, subprocess, tempfile
from datetime import datetime, timedelta, timezone
with tempfile.TemporaryDirectory() as temp:
    db = Path(temp)/'test.sqlite'
    conn = sqlite3.connect(db)
    conn.executescript("""
        CREATE TABLE apps(id TEXT PRIMARY KEY, name TEXT, category TEXT, tags TEXT, groupName TEXT, color TEXT, rating TEXT, ignored BOOLEAN, idleMinutes INTEGER, project TEXT);
        CREATE TABLE sessions(id TEXT PRIMARY KEY, app TEXT, start DATETIME, end DATETIME, project TEXT, domain TEXT, reason TEXT);
        CREATE TABLE settings(key TEXT PRIMARY KEY, value BLOB);
        INSERT INTO apps VALUES ('sample.id','Sample','Development','','','','Neutral',0,0,'');
    """)
    now = datetime.now(timezone.utc).replace(microsecond=0,tzinfo=None)
    conn.execute("INSERT INTO sessions VALUES ('1','sample.id',?,?,'private-client','secret.example','switch')", (str(now-timedelta(minutes=35)),str(now-timedelta(minutes=5))))
    conn.commit()
    import os
    app = subprocess.Popen([os.sys.argv[1]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,env={**os.environ,'CHRONA_TEST_DATABASE':str(db)})
    def send(method,**params):
        app.stdin.write(json.dumps(dict(jsonrpc="2.0",id=1,method=method,params=params))+"\n")
        app.stdin.flush()
        response=json.loads(app.stdout.readline())
        assert "error" not in response,response
        return response['result']
    send("initialize",protocolVersion="2025-11-25")
    assert send("tools/call",name="usage_summary")["isError"]
    conn.execute("INSERT INTO settings VALUES ('mcp',?)",(b'true',))
    conn.commit()
    results = {}
    for tool in send("tools/list")["tools"]:
        name=tool["name"]
        result=send("tools/call", name=name,arguments={"days":7})
        raw=result["content"][0]["text"]
        assert "private-client" not in raw and "secret.example" not in raw
        results[name]=json.loads(raw)
    audits = json.loads(conn.execute("SELECT value FROM settings WHERE key='access.v1'").fetchone()[0])
    assert len(audits) == 4 and {row["operation"] for row in audits} == set(results)
    assert all(row["client"] == "MCP" and row["permissions"] for row in audits)
    assert not any(text in json.dumps(audits) for text in ("sample.id", "secret.example", "private-client"))
    assert results["usage_summary"]["seconds"]==1800
    assert results["application_journey"]["journeys"]["sample.id"]["visits"]==1
    assert results["focus_summary"]["focusSeconds"]==1800
    assert sum(x["seconds"] for x in results["weekend_analysis"].values())==1800
    conn.execute("INSERT INTO apps VALUES ('demo.second','Demo','Communication','','','','Neutral',0,0,'')")
    at = now - timedelta(minutes=5)
    for i, bundle, begin, end in [('2', 'demo.second', 0, 6), ('3', 'sample.id', 6, 25)]:
        conn.execute("INSERT INTO sessions VALUES (?,?,?,?,'','','switch')",
                     (i, bundle, str(at + timedelta(seconds=begin)), str(at + timedelta(seconds=end))))
    conn.commit()
    stats = send("tools/call", name="focus_summary", arguments={"days":7})
    focus = json.loads(stats["content"][0]["text"])
    assert focus["returns"] == focus["quickReturns"] == focus["shortSessions"] == 1
    assert focus["quickReturnSeconds"] == 6 and focus["contextChanges"] == 2
    assert "demo.second" not in stats["content"][0]["text"]
    conn.execute("DELETE FROM settings")
    conn.commit()
    assert send("tools/call",name="usage_summary")["isError"]
    app.stdin.close()
    assert app.wait(timeout=5)==0
    conn.close()
    print("All four MCP tools, consent, redaction and revocation passed")

    # Both processes receive the same test root. The client cannot switch modes in tool arguments.
    work = db.parent / "Professional" / "history.sqlite"
    work.parent.mkdir()
    with sqlite3.connect(db) as source, sqlite3.connect(work) as office:
        source.backup(office)
        office.execute("PRAGMA application_id = 0x43485250")
        office.execute("DELETE FROM sessions WHERE id <> '1'")
        office.execute("UPDATE sessions SET app = 'work.only'")
        office.execute("UPDATE apps SET id='work.only', name='Office' WHERE id='sample.id'")
        office.execute("INSERT INTO settings VALUES ('mcp',?)",(b'true',))
        office.commit()
        def query(flags):
            global app
            app = subprocess.Popen([os.sys.argv[1],*flags],stdin=subprocess.PIPE,stdout=subprocess.PIPE,
                                   text=True,env={**os.environ,'CHRONA_TEST_DATABASE':str(db)})
            send("initialize",protocolVersion="2025-11-25")
            result=send("tools/call",name="application_journey",arguments={"days":7})
            app.stdin.close()
            assert app.wait(timeout=5)==0
            return result
        assert query([])["isError"]
        result=query(["--professional"])["content"][0]["text"]
        assert "work.only" in result and "sample.id" not in result
        assert query(["--unknown"])["isError"]
        office.execute("DELETE FROM settings")
        office.commit()
        source.execute("INSERT INTO settings VALUES ('mcp',?)",(b'true',))
        source.commit()
        assert query(["--professional"])["isError"]
        assert "work.only" not in query([])["content"][0]["text"]
        print("Personal and Professional MCP isolation passed")
