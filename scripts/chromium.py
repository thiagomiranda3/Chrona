#!/usr/bin/env python3
"""Build a timer-only popup or manage one browser's user-level native relay."""
import argparse
import json
import os
from pathlib import Path
import re

BROWSERS = {
    "chrome": ("Google/Chrome", "com.google.Chrome"),
    "edge": ("Microsoft Edge", "com.microsoft.edgemac"),
    "brave": ("BraveSoftware/Brave-Browser", "com.brave.Browser"),
}
HOST = "local.chrona.timer"
HELPER = Path("/Applications/Chrona.app/Contents/Helpers/chrona-mcp")
ROOT = Path(__file__).resolve().parents[1]


def build(browser, target, menu=False, inline=False):
    firefox = browser == "firefox"
    source = ROOT / "Browser"
    manifest = json.loads((source / "manifest.json").read_text())
    popup = (source / "options.html").read_text()
    start = popup.index('<details id="domains">')
    popup = popup[:start] + popup[popup.index("</details>", start) + len("</details>"):]
    popup = popup.replace(" Domains are optional.", "").replace(" Domínios são opcionais.", "")
    package = {
        "manifest_version": 3,
        "name": "Chrona Timer · " + browser.capitalize(),
        "description": "Start and stop Professional tasks in Chrona on this Mac.",
        "version": manifest["version"],
        "permissions": ["activeTab", "storage", "nativeMessaging"],
        "action": {"default_popup": "options.html"},
        "incognito": "not_allowed",
    }
    if firefox:
        package["browser_specific_settings"] = manifest["browser_specific_settings"]
        package["browser_specific_settings"]["gecko"]["strict_min_version"] = "149.0"
        js = "globalThis.chronaFirefoxTimer = true;\n"
    else:
        js = "globalThis.chronaTarget = " + json.dumps(BROWSERS[browser][1]) + ";\n"
    js += (source / "options.js").read_text()
    target.mkdir(parents=True, exist_ok=False)
    if firefox:
        package["background"] = {"scripts": ["revoke.js"], "persistent": False}
        (target / "revoke.js").write_text((source / "firefox-revoke.js").read_text())
    if menu or inline:
        package["permissions"].append("contextMenus")
        if firefox:
            package["background"]["scripts"].append("menu.js")
        else:
            package["minimum_chrome_version"] = "127"
            package["background"] = {"service_worker":"menu.js"}
        worker = (source / "chromium-menu.js").read_text()
        if inline:
            if firefox:
                popup = popup.replace("Task, project and optional site are saved as plain text in this browser.", "Task, project and optional site stay in memory until Firefox closes.")
                popup = popup.replace("Tarefa, projeto e site opcional ficam em texto simples neste navegador.", "Tarefa, projeto e site opcional ficam na memória até fechar o Firefox.")
                js = "globalThis.chronaSessionPairing = true;\n" + js
                marker = '<p id="consent"'
                note = '<p data-pt="O pareamento dura até fechar o Firefox.">Pair again after restarting Firefox.</p>'
                popup = popup.replace(marker, note + "\n" + marker, 1)
            package["permissions"].append("scripting")
            worker = "globalThis.chronaInline = true;\n" + worker
            anchor = '<label><span data-pt="Tarefa">'
            button = '<button id="pin" data-pt="Fixar botão nesta aba">Pin button to this tab</button>'
            popup = popup.replace(anchor, button + "\n" + anchor, 1)
            js += "\n" + (source / "chromium-inline.js").read_text()
        (target / "menu.js").write_text(worker)
        js = "globalThis.chronaMenu = true;\n" + js
    (target / "options.html").write_text(popup)
    (target / "options.js").write_text(js)
    (target / "manifest.json").write_text(json.dumps(package, indent=2) + "\n")
    return target


def register(browser, extension, remove=False, helper=HELPER):
    if not re.fullmatch("[a-p]{32}", extension):
        raise ValueError("Expected the 32-letter extension ID displayed by the browser.")
    folder = Path.home() / "Library/Application Support" / BROWSERS[browser][0] / "NativeMessagingHosts"
    target = folder / (HOST + ".json")
    config = {
        "name": HOST, "description": "Chrona Professional timer relay",
        "path": str(helper), "type": "stdio",
        "allowed_origins": ["chrome-extension://" + extension + "/"],
    }
    if target.is_symlink():
        raise ValueError("Refusing to modify a symbolic link.")
    if remove:
        if json.loads(target.read_text()) != config:
            raise ValueError("Registration does not match this ID and helper.")
        target.unlink()
    else:
        if not helper.is_file() or not os.access(helper, os.X_OK):
            raise ValueError("Install the current Chrona build in Applications first.")
        folder.mkdir(parents=True, exist_ok=True)
        with target.open("x") as stream:
            json.dump(config, stream, indent=2)
            stream.write("\n")
    return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("build", "register", "remove"))
    parser.add_argument("browser", choices=BROWSERS)
    parser.add_argument("value", help="New output directory for build, extension ID for register or remove")
    parser.add_argument("--menu", action="store_true", help="Include the optional page context menu for Chromium 127+")
    parser.add_argument("--inline", action="store_true", help="Include the page menu and on-demand review button")
    args = parser.parse_args()
    if (args.menu or args.inline) and args.action != "build":
        parser.error("--menu and --inline are build options")
    os.umask(0o077)
    try:
        if args.action == "build":
            print(build(args.browser, Path(args.value).expanduser(), menu=args.menu, inline=args.inline))
        else:
            print(register(args.browser, args.value, remove=args.action == "remove"))
    except (OSError, ValueError) as error:
        parser.error(str(error))
