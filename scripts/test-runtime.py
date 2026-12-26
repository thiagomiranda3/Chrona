"""Launch only the synthetic preview and the protocol handshake from a packaged app."""
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time


def exercise(app, arch, env):
    cmd = ["/usr/bin/arch", "-" + arch]
    binary = app / "Contents/MacOS/Chrona"
    helper = app / "Contents/Helpers/chrona-mcp"
    version = subprocess.check_output(
        ["plutil", "-extract", "CFBundleShortVersionString", "raw", app / "Contents/Info.plist"], text=True
    ).strip()
    requests = [
        {"id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}},
        {"method": "notifications/initialized"},
        {"id": 2, "method": "tools/list"},
    ]
    response = subprocess.check_output(
        cmd + [helper], env=env, text=True, timeout=20,
        input="".join(json.dumps(dict(item, jsonrpc="2.0")) + "\n" for item in requests)
    )
    init, tools = [json.loads(line)["result"] for line in response.splitlines()]
    assert init["serverInfo"]["version"] == version, init
    assert len(tools["tools"]) == 4
    print(arch, "MCP", version, "four tools", flush=True)
    for page, mode in [("menu", []), ("menu", ["--professional"]), ("menu", ["--both"]),
                       ("dashboard", []), ("dashboard", ["--both", "--professional"])]:
        label = " ".join(mode) or "personal"
        args = cmd + [binary, "--preview", "--check-runtime", *mode]
        if page == "menu":
            args.append("--menu-only")
        started = time.monotonic()
        with subprocess.Popen(args, env=env, stdout=subprocess.PIPE, text=True) as proc:
            try:
                if not select.select([proc.stdout], [], [], 30)[0]:
                    raise RuntimeError("Preview timed out")
                line = proc.stdout.readline().strip()
                assert line == "Chrona preview ready: " + page, line
                elapsed = time.monotonic() - started
                time.sleep(3)
                assert proc.poll() is None
                rss = subprocess.check_output(["ps", "-p", str(proc.pid), "-o", "rss="], text=True)
                # RSS includes shared frameworks. Record the physical footprint separately when permitted.
                summary = subprocess.run(["vmmap", "-summary", str(proc.pid)], capture_output=True, text=True)
                footprint = next((line.split()[-1] for line in summary.stdout.splitlines()
                                  if line.startswith("Physical footprint:")), "unavailable")
                print(f"{arch} {label} {page} data ready {elapsed:.2f}s, RSS after 3s {int(rss)/1024:.1f} MiB, "
                      f"physical footprint {footprint}", flush=True)
            finally:
                if proc.poll() is None:
                    proc.terminate()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.kill()


if __name__ == "__main__":
    app = Path(sys.argv[1]).resolve()
    for arch in sys.argv[2:] or ["arm64", "x86_64"]:
        with tempfile.TemporaryDirectory() as folder:
            env = dict(os.environ, CFFIXED_USER_HOME=folder, HOME=folder, TMPDIR=folder + "/")
            exercise(app, arch, env)
            assert not (Path(folder) / "Library/Application Support/Chrona/history.sqlite").exists()
