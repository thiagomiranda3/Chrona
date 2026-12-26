#!/bin/bash
set -eu
helper="/Applications/Chrona.app/Contents/Helpers/chrona-mcp"
folder="$HOME/Library/Application Support/Mozilla/NativeMessagingHosts"
target="$folder/local.chrona.domains.json"
if [[ "${1:-}" == remove ]]; then
  rm -f "$target"
  exit
fi
[[ -x "$helper" ]] || { echo "Install Chrona 2.0 in Applications first." >&2; exit 1; }
mkdir -p "$folder"
umask 077
cat > "$target" <<JSON
{
  "name":"local.chrona.domains",
  "description":"Local encrypted domain relay for Chrona",
  "path":"$helper",
  "type":"stdio",
  "allowed_extensions":["domains@chrona.local"]
}
JSON
