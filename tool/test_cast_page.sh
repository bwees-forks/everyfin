#!/usr/bin/env bash
# Tries the page for Chromecasts in browsers, with real servers and a pretended Chromecast. Nothing is seen or heard.
#   tool/test_cast_page.sh [--google] <server.json>...
# The files are those that tool/test_server/start.py writes. BROWSERS has the paths of the browsers, with a colon between
# them. By itself that is the one that is installed, and those that tool/setup.sh browsers has fetched. --google fetches
# Google's own script and tries the page with it, in place of the one that stands in for it. That needs a browser that
# plays H.264 and AAC, so it takes only the one that is installed. ONLY picks checks by their names.
set -euo pipefail
source "$(dirname "$0")/env.sh"
mkdir -p "$root/.toolchain"
work=$(mktemp -d -p "${TMPDIR:-$root/.toolchain}")
trap 'rm -rf "$work"' EXIT
browsers=$(command -v chromium google-chrome chromium-browser | head -1 || true)
if [ "${1:-}" = --google ]; then
  shift
  export CAST_KEY=$work/key.pem CAST_CERTIFICATE=$work/certificate.pem
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=localhost -keyout "$CAST_KEY" -out "$CAST_CERTIFICATE" 2>/dev/null
else
  for browser in "$root"/.toolchain/browsers/*/chrome-linux/chrome; do
    [ ! -x "$browser" ] || browsers=$browser:$browsers
  done
fi
export CAST_BROWSERS=${BROWSERS:-$browsers} CAST_SERVERS=$(IFS=:; echo "$*")
# Node.js 20 has what speaks with the browser only when it is asked for that.
line=$(node -e 'globalThis.WebSocket || console.log("--experimental-websocket")')
reports=(--test-reporter=spec --test-reporter-destination=stdout)
[ -z "${GITHUB_ACTIONS:-}" ] || reports+=("--test-reporter=$root/tool/cast_page/annotate.mjs" --test-reporter-destination=stdout)
TMPDIR=$work node $line --test "${reports[@]}" ${ONLY:+--test-name-pattern="$ONLY"} "$root/tool/cast_page/walk.mjs"
