#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$#" in
    0) exec python3 -B scripts/firefox.py --register ;;
    1) if [[ "$1" == remove ]]; then exec python3 -B scripts/firefox.py --remove; fi ;;
esac
echo "Usage: scripts/firefox-host.sh [remove]" >&2
exit 2
