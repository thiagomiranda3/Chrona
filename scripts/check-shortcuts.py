"""Inspect Xcode's extracted actions and compiled Brazilian Portuguese labels offline."""
import json
from pathlib import Path
import subprocess
import sys


def check(app):
    resources = app / "Contents/Resources"
    metadata = json.loads((resources / "Metadata.appintents/extract.actionsdata").read_text())
    actions = metadata["actions"]
    draft = actions["DraftProjectIntent"]
    assert draft["isDiscoverable"] and draft["openAppWhenRun"]
    assert draft["authenticationPolicy"] != 0
    assert [arg["name"] for arg in draft["parameters"]] == ["name"]
    keys = set()
    for action in actions.values():
        keys.add(action["title"]["key"])
        for arg in action.get("parameters", []):
            keys.add(arg["title"]["key"])
    for action in metadata["autoShortcuts"]:
        keys.add(action["shortTitle"]["key"])
    translations = json.loads(subprocess.check_output([
        "plutil", "-convert", "json", "-o", "-", resources / "pt-BR.lproj/Localizable.strings"
    ]))
    missing = sorted(key for key in keys if not translations.get(key, "").strip())
    assert not missing, missing
    print(f"Verified {len(actions)} actions and {len(keys)} Portuguese labels in the Mac app.")


if __name__ == "__main__":
    check(Path(sys.argv[1] if len(sys.argv) > 1 else "dist/.build.noindex/Chrona.app"))
