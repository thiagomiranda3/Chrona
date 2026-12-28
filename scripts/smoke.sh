#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --product chrona-mcp
result=$("$(swift build --show-bin-path)/chrona-mcp" <<'JSON'
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}
{"jsonrpc":"2.0","method":"notifications/initialized"}
{"jsonrpc":"2.0","id":2,"method":"tools/list"}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"usage_summary","arguments":{"days":-1}}}
JSON
)
echo "$result" | python3 -c '
import sys,json
init,tools,invalid=map(json.loads,sys.stdin)
assert init["result"]["protocolVersion"] == "2025-11-25"
assert len(tools["result"]["tools"]) == 4
assert invalid["error"]["code"] == -32602'
python3 scripts/test-mcp.py "$(swift build --show-bin-path)/chrona-mcp"
node scripts/test-browser.js "$(swift build --show-bin-path)/chrona-mcp"
python3 -B scripts/test-chromium.py "$(swift build --show-bin-path)/chrona-mcp"
python3 scripts/test-cli.py "$(swift build --show-bin-path)/chrona-mcp"
