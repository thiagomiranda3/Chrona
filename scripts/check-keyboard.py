"""After swift build, exercise shortcuts on synthetic dashboard windows only."""
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import subprocess

root = Path(__file__).resolve().parents[1]
binary = root / ".build/debug/Chrona"
expected = [
    "period week", "command-2 true false", "period month", "command-3 true false",
    "period year", "command-4 true false", "period day", "command-1 true false",
    "today false", "command-previous true false", "today true", "command-next true false",
    "period month", "command-3 true false", "period day", "command-0 true false", "command-/ true true",
]
for page, arguments in [("overview", []), ("timesheet", ["--professional"])]:
    for language in ["en", "pt-BR"]:
        with TemporaryDirectory() as folder:
            env = {k: v for k, v in os.environ.items() if not k.startswith("CHRONA_")}
            env.update(HOME=folder, TMPDIR=folder + "/", CFFIXED_USER_HOME=folder,
                       CHRONA_PAGE=page, CHRONA_PERIOD="seven", CHRONA_SMALL="narrow", CHRONA_KEYS="1")
            result = subprocess.run([binary, "--preview", "--check-runtime", "-language", language, *arguments],
                                    env=env, capture_output=True, check=True, text=True, timeout=25)
            lines = iter(result.stdout.splitlines())
            for match in expected:
                if match not in lines:
                    raise SystemExit(f"{page} {language} missing {match}\n{result.stdout}")
            print(page, language, "period, date and shortcut guide checks passed")

for mode in ["calendar", "pixels"]:
    for language in ["en", "pt-BR"]:
        with TemporaryDirectory() as folder:
            env = {k: v for k, v in os.environ.items() if not k.startswith("CHRONA_")}
            env.update(HOME=folder, TMPDIR=folder + "/", CFFIXED_USER_HOME=folder,
                       CHRONA_PAGE="atlas", CHRONA_PERIOD="year", CHRONA_SMALL="narrow",
                       CHRONA_ATLAS=mode, CHRONA_KEYS="1", CHRONA_YEAR_KEYS="1")
            result = subprocess.run([binary, "--preview", "--check-runtime", "-language", language],
                                    env=env, capture_output=True, check=True, text=True, timeout=25)
            moves = [s for s in result.stdout.splitlines() if s.startswith("year ")]
            if moves != ["year move -7", "year move 1", "year move 7", "year move -1", "year select 30"]:
                raise SystemExit(f"{mode} {language} unexpected grid movement {moves}")
            print(mode, language, "year navigation and selection passed")

for page in ["routine", "journey", "discover"]:
    for language in ["en", "pt-BR"]:
        with TemporaryDirectory() as folder:
            env = {key: value for key, value in os.environ.items() if not key.startswith("CHRONA_")}
            env.update(HOME=folder, TMPDIR=folder + "/", CFFIXED_USER_HOME=folder,
                       CHRONA_PAGE=page, CHRONA_SMALL="narrow", CHRONA_KEYS="1", CHRONA_PLAN_VALUES="1")
            if page == "discover":
                env.update(CHRONA_DISCOVER="1", CHRONA_DISCOVER_VALUES="1")
            if page == "journey":
                env.update(CHRONA_JOURNEY="streak", CHRONA_JOURNEY_SEARCH="Safari", CHRONA_JOURNEY_VALUES="1")
            result = subprocess.run([binary, "--preview", "--check-runtime", "-language", language],
                                    env=env, capture_output=True, check=True, text=True, timeout=25)
            rows = [line for line in result.stdout.splitlines() if line.startswith("interval row ")]
            if rows != ["interval row 1", "interval row 0"]:
                raise SystemExit(f"{page} {language} missing arrow navigation\n{result.stdout}")
            print(page, language, "interval keyboard selection passed")

for page in ["ask", "weekend", "journey", "discover"]:
    for language in ["en", "pt-BR"]:
        with TemporaryDirectory() as folder:
            env = {key: value for key, value in os.environ.items() if not key.startswith("CHRONA_")}
            env.update(HOME=folder, TMPDIR=folder + "/", CFFIXED_USER_HOME=folder,
                       CHRONA_PAGE=page, CHRONA_SMALL="narrow", CHRONA_KEYS="1", CHRONA_RANGE_KEYS="1")
            if page == "ask":
                env.update(CHRONA_ASK="Total last week", CHRONA_ASK_CHART="1")
            elif page == "discover":
                env.update(CHRONA_DISCOVER="1")
            elif page == "journey":
                env.update(CHRONA_JOURNEY="returns", CHRONA_JOURNEY_SEARCH="Safari")
            result = subprocess.run([binary, "--preview", "--check-runtime", "-language", language],
                                    env=env, capture_output=True, check=True, text=True, timeout=25)
            moves = [line for line in result.stdout.splitlines() if line.startswith("chart ")]
            if moves != ["chart move 1 1", "chart move -1 2", "chart move 1 2", "chart move 1 3",
                         "chart move -1 2", "chart selected 2"]:
                raise SystemExit(f"chart {language} unexpected range selection {moves}")
            if page in ("weekend", "journey", "discover") and "period custom" not in result.stdout.splitlines():
                raise SystemExit(f"{page} {language} did not apply the selected interval")
            print("chart", page, language, "keyboard range, cancellation and activation passed")

for layout in ["0", "1"]:
    for language in ["en", "pt-BR"]:
        with TemporaryDirectory() as folder:
            env = {key: value for key, value in os.environ.items() if not key.startswith("CHRONA_")}
            env.update(HOME=folder, TMPDIR=folder + "/", CFFIXED_USER_HOME=folder, CHRONA_PAGE="planning",
                       CHRONA_SMALL="narrow", CHRONA_KEYS="1", CHRONA_PLANNER="calendar", CHRONA_WEEK=layout,
                       CHRONA_AGENDA_KEYS="1")
            result = subprocess.run([binary, "--preview", "--check-runtime", "--professional", "-language", language],
                                    env=env, capture_output=True, check=True, text=True, timeout=25)
            moves = [line for line in result.stdout.splitlines() if line.startswith("agenda move ")]
            if moves != ["agenda move 1 2 1", "agenda move 7 2 8", "agenda move -1 2 7", "agenda move -7 1 31"]:
                raise SystemExit(f"agenda {layout} {language} unexpected day navigation {moves}")
            print("agenda", layout, language, "day and week arrows across periods passed")
