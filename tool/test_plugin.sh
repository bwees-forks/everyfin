#!/usr/bin/env bash
# Tests the plugin for Jellyfin by itself, in the container that it is built in. tool/test_plugin_in_jellyfin.py has real
# servers take it. Ends with 77 where there is no such container, which tool/check.sh counts as skipped.
set -euo pipefail
source "$(dirname "$0")/env.sh"
if ! docker image inspect "$plugin_image" >/dev/null 2>&1; then
  echo "The plugin for Jellyfin: the container that it is tested in is not here. tool/setup.sh plugin makes it."
  exit 77
fi
docker run --rm --network none --memory 2g --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$root/plugin:/plugin:ro" "$plugin_image" sh -c '
  dotnet format whitespace --folder /plugin --verify-no-changes &&
    dotnet run --project /plugin/Everyfin.Tests -p:ArtifactsPath=/tmp/build'
