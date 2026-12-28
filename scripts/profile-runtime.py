"""Profile only Chrona's isolated synthetic preview. No Accessibility or real app sampling."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time


def process_time(pid):
    # TIME is cumulative user + system CPU. macOS reports hundredths of a second.
    fields = subprocess.check_output(["ps", "-p", str(pid), "-o", "time="], text=True).strip().split(":")
    result = 0.0
    for field in fields:
        result = result * 60 + float(field)
    return result


def footprint(pid):
    report = subprocess.run(["vmmap", "-summary", str(pid)], capture_output=True, text=True, timeout=20)
    for line in report.stdout.splitlines():
        if line.startswith("Physical footprint:"):
            value = line.split()[-1]
            return round(float(value[:-1]) * {"K": 1/1024, "M": 1.0, "G": 1024}[value[-1]], 2)
    return None


def sample(binary, mode, page, seconds):
    with tempfile.TemporaryDirectory() as path:
        root = Path(path)
        env = dict(os.environ, HOME=path, CFFIXED_USER_HOME=path, TMPDIR=path+"/")
        env.pop("CHRONA_SNAPSHOT", None)
        args = [binary, "--preview", "--check-runtime", "--exercise-runtime"]
        if mode != "personal":
            args.append("--" + mode)
        if page == "menu":
            args.append("--menu-only")
        elif mode == "both":
            args.append("--professional")
        log = root / "events.log"
        with log.open("w") as output, subprocess.Popen(args, env=env, stdout=output) as process:
            try:
                deadline = time.monotonic() + 30
                while "Chrona preview ready: " + page not in log.read_text():
                    if process.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("No preview readiness signal")
                    time.sleep(0.2)
                time.sleep(4)
                before = footprint(process.pid)
                first = process_time(process.pid)
                start = time.monotonic()
                try:
                    process.wait(timeout=seconds)
                    raise RuntimeError("Premature exit during preview")
                except subprocess.TimeoutExpired:
                    pass
                cpu = process_time(process.pid) - first
                elapsed = time.monotonic() - start
                after = footprint(process.pid)
                events = log.read_text().count("Chrona preview switch")
                if events < int(seconds / 15) - 1:
                    raise RuntimeError("Too few synthetic app changes")
                if list((root / "Library/Application Support/Chrona").rglob("*.sqlite")):
                    raise RuntimeError("Unexpected non-preview database")
                return dict(mode=mode, page=page, seconds=round(elapsed, 1), switches=events,
                            cpu_percent=round(100 * cpu / elapsed, 3),
                            footprint_mib=[before, after])
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--seconds", type=int, default=125)
    options = parser.parse_args()
    if options.seconds < 35:
        parser.error("At least 35 seconds per configuration")
    target = options.app.resolve() / "Contents/MacOS/Chrona"
    for screen in ("menu", "dashboard"):
        for kind in ("personal", "professional", "both"):
            print(json.dumps(sample(target, kind, screen, options.seconds)), flush=True)
