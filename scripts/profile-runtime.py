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


def power_source():
    status = subprocess.check_output(["pmset", "-g", "batt"], text=True).splitlines()[0]
    return next((name for name in ("Battery Power", "AC Power", "UPS Power") if name in status), None)


def counters(helper, pid):
    result = subprocess.run([helper, str(pid)], capture_output=True, text=True, timeout=5)
    return tuple(map(int, result.stdout.split())) if result.returncode == 0 else None


def changes(first, last, elapsed):
    if not first or not last or first[0] != last[0]:
        return {}
    energy, idle, interrupts = [end - start for start, end in zip(first[1:], last[1:])]
    if min(energy, idle, interrupts) < 0:
        return {}
    # Unavailable energy counters may stay at zero. Never report this as zero power.
    return dict(process_mw=round(energy / 1_000_000 / elapsed, 4) if energy else None,
                package_idle_wakeups=idle, interrupt_wakeups=interrupts)


def sample(binary, mode, page, seconds, helper):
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
                initial_power = power_source()
                first = process_time(process.pid)
                initial = counters(helper, process.pid)
                start = time.monotonic()
                try:
                    process.wait(timeout=seconds)
                    raise RuntimeError("Premature exit during preview")
                except subprocess.TimeoutExpired:
                    pass
                final = counters(helper, process.pid)
                cpu = process_time(process.pid) - first
                elapsed = time.monotonic() - start
                final_power = power_source()
                after = footprint(process.pid)
                events = log.read_text().count("Chrona preview switch")
                if events < int(seconds / 15) - 1:
                    raise RuntimeError("Too few synthetic app changes")
                if list((root / "Library/Application Support/Chrona").rglob("*.sqlite")):
                    raise RuntimeError("Unexpected non-preview database")
                return dict(mode=mode, page=page, seconds=round(elapsed, 1), switches=events,
                            cpu_percent=round(100 * cpu / elapsed, 3),
                            footprint_mib=[before, after], power_source=[initial_power, final_power],
                            **changes(initial, final, elapsed))
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()


def idle_trace(binary, helper, adaptive):
    with tempfile.TemporaryDirectory() as path:
        env = {key: value for key, value in os.environ.items() if not key.startswith("CHRONA_")}
        env.update(HOME=path, CFFIXED_USER_HOME=path, TMPDIR=path + "/")
        args = [binary, "--preview", "--check-runtime", "--exercise-runtime", "--exercise-idle",
                "--menu-only", "--both"]
        if not adaptive:
            args.append("--no-adapt")
        log = Path(path) / "polls.log"
        with log.open("w") as output, subprocess.Popen(args, env=env, stdout=output) as process:
            try:
                deadline = time.monotonic() + 20
                while "poll professional " not in log.read_text():
                    if process.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("No scheduler readiness signal")
                    time.sleep(0.2)
                initial = counters(helper, process.pid)
                start = time.monotonic()
                try:
                    process.wait(timeout=82)
                    raise RuntimeError(f"Unexpected end of trace: {process.returncode} {log.read_text()}")
                except subprocess.TimeoutExpired:
                    pass
                final = counters(helper, process.pid)
                elapsed = time.monotonic() - start
                code = process.wait(timeout=35)
                lines = log.read_text().splitlines()
                if code or "Chrona preview idle verified" not in lines:
                    raise RuntimeError(f"Idle trace failed: {code} {lines}")
                polls = [line.split() for line in lines if line.startswith("poll ")]
                for mode in ("personal", "professional"):
                    rows = [row for row in polls if row[1] == mode]
                    if len(rows) < 4 or not any(row[5] == "true" for row in rows) or rows[-1][5] != "false":
                        raise RuntimeError(f"Missing idle or recovery sample: {mode} {rows}")
                    if adaptive and any(row[3] == "true" and row[4] != "true" for row in rows):
                        raise RuntimeError("Battery adaptation was not applied")
                if list((Path(path) / "Library/Application Support/Chrona").rglob("*.sqlite")):
                    raise RuntimeError("Unexpected non-preview database")
                return dict(adaptive=adaptive, polls=polls, sample_seconds=round(elapsed, 1),
                            **changes(initial, final, elapsed))
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait(timeout=5)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--seconds", type=int, default=125)
    parser.add_argument("--idle", action="store_true", help="Verify automatic idle detection and return in both modes")
    parser.add_argument("--no-adapt", action="store_true", help="Disable battery adaptation for the idle trace only")
    options = parser.parse_args()
    if options.no_adapt and not options.idle:
        parser.error("--no-adapt requires --idle")
    if options.seconds < 35:
        parser.error("At least 35 seconds per configuration")
    target = options.app.resolve() / "Contents/MacOS/Chrona"
    with tempfile.TemporaryDirectory() as directory:
        helper = Path(directory) / "counters"
        source = Path(__file__).with_name("preview-counters.c")
        subprocess.run(["xcrun", "clang", "-Wall", "-Werror", source, "-o", helper], check=True)
        if options.idle:
            print(json.dumps(idle_trace(target, helper, not options.no_adapt)), flush=True)
            raise SystemExit(0)
        for screen in ("menu", "dashboard"):
            for kind in ("personal", "professional", "both"):
                print(json.dumps(sample(target, kind, screen, options.seconds, helper)), flush=True)
