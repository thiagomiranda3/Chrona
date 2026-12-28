#!/usr/bin/env python3
"""Build a Firefox timer popup with optional page controls and no domain bridge."""
import argparse
import json
import os
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from chromium import HELPER, build


def register(remove=False, helper=HELPER):
    folder = Path.home() / "Library/Application Support/Mozilla/NativeMessagingHosts"
    path = folder / "local.chrona.domains.json"
    settings = {
        "name": "local.chrona.domains",
        "description": "Local encrypted domain relay for Chrona",
        "path": str(helper),
        "type": "stdio",
        "allowed_extensions": ["domains@chrona.local"],
    }
    if path.is_symlink():
        raise ValueError("Refusing to change a symbolic link.")
    if path.exists():
        if not path.is_file() or path.stat().st_size > 4096 or json.loads(path.read_text()) != settings:
            raise ValueError("Existing registration differs. Left it unchanged.")
        if remove:
            path.unlink()
    elif not remove:
        if not helper.is_file() or not os.access(helper, os.X_OK):
            raise ValueError("Install a current Chrona build in Applications first.")
        folder.mkdir(parents=True, exist_ok=True)
        with path.open("x") as output:
            json.dump(settings, output, indent=2)
            output.write("\n")
    return path


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--register", action="store_true", help="Register the installed helper for Firefox")
    group.add_argument("--remove", action="store_true", help="Remove only Chrona's matching registration")
    group.add_argument("target", nargs="?", type=Path, help="New directory for the Firefox extension")
    parser.add_argument("--menu", action="store_true", help="Include the optional HTTPS page menu")
    parser.add_argument("--inline", action="store_true", help="Include the menu and removable review button with session pairing")
    args = parser.parse_args()
    os.umask(0o077)
    try:
        if args.target:
            print(build("firefox", args.target, menu=args.menu, inline=args.inline))
        elif args.menu or args.inline:
            parser.error("--menu and --inline require an output directory")
        else:
            print(register(remove=args.remove))
    except (ValueError, OSError) as error:
        parser.error(str(error))
