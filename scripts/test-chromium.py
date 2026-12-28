"""Test packaging and registration with a fake home and a fake helper."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import os
import subprocess
import sys

from chromium import BROWSERS, build, register

with TemporaryDirectory() as temp:
    root = Path(temp)
    helper = root / "Chrona.app/Contents/Helpers/chrona-mcp"
    helper.parent.mkdir(parents=True)
    helper.touch(mode=0o700)
    os.environ["HOME"] = str(root)
    for browser, (folder, app) in BROWSERS.items():
        popup = build(browser, root / browser)
        manifest = json.loads((popup / "manifest.json").read_text())
        assert sorted(manifest["permissions"]) == ["activeTab", "nativeMessaging", "storage"]
        assert manifest["incognito"] == "not_allowed"
        assert not set(manifest).intersection({"background", "host_permissions", "content_scripts"})
        assert 'id="domains"' not in (popup / "options.html").read_text()
        menu = build(browser, root / (browser + "-menu"), menu=True)
        extra = json.loads((menu / "manifest.json").read_text())
        assert set(extra["permissions"]) == set(manifest["permissions"]) | {"contextMenus"}
        assert extra["background"] == {"service_worker":"menu.js"}
        assert not set(extra).intersection({"host_permissions", "content_scripts", "externally_connectable"})
        assert extra["minimum_chrome_version"] == "127" and extra["incognito"] == "not_allowed"
        subprocess.run(["node", "scripts/test-menu.js", str(menu)], check=True)
        pin = build(browser, root / (browser + "-inline"), inline=True)
        button = json.loads((pin / "manifest.json").read_text())
        assert set(button["permissions"]) == set(extra["permissions"]) | {"scripting"}
        assert not set(button).intersection({"host_permissions", "content_scripts", "externally_connectable"})
        assert 'id="pin"' in (pin / "options.html").read_text()
        assert 'id="pin"' not in (menu / "options.html").read_text()
        assert 'id="pin"' not in (popup / "options.html").read_text()
        subprocess.run(["node", "scripts/test-menu.js", str(pin)], check=True)
        extension = "ap" * 16
        host = register(browser, extension, helper=helper)
        assert host.parent == root / "Library/Application Support" / folder / "NativeMessagingHosts"
        config = json.loads(host.read_text())
        assert config["allowed_origins"] == ["chrome-extension://" + extension + "/"]
        assert config["path"] == str(helper)
        for bad, remove in [("*", False), ("b" * 32, True), ("c" * 32, False)]:
            try:
                register(browser, bad, remove=remove, helper=helper)
            except (ValueError, FileExistsError):
                pass
            else:
                raise AssertionError("unexpected registration change")
        register(browser, extension, remove=True, helper=helper)
        assert not host.exists()
        subprocess.run(["node", "scripts/test-browser.js", sys.argv[1], str(popup / "options.js"), app],
                       check=True)
print("Verified isolated Chrome, Edge and Brave packages and registrations")
