#!/usr/bin/env bash
# Builds the plugin that hands out the web app from a Jellyfin server, in a container: tool/build_plugin.sh
# It lands in plugin/build: a package for Jellyfin 10.11 and everything newer, and manifest.json, the catalogue that Jellyfin
# finds it with. The addresses in there are those of the release on GitHub, but nothing is published here.
# For tests: WEB=<folder> puts another web app into it than the one of tool/build_web.sh, PLUGIN_VERSION another version, and
# PLUGIN_BUILD=<folder> is where it lands instead.
set -euo pipefail
source "$(dirname "$0")/env.sh"
version=${PLUGIN_VERSION:-$(sed -nE 's/^version: ([^+ ]+).*/\1/p' "$root/apps/client/pubspec.yaml")}
package=everyfin-$version-jellyfin.zip
folder=${PLUGIN_BUILD:-$root/plugin/build}
if [ -z "${WEB:-}" ]; then
  "$root/tool/build_web.sh"
  WEB=$root/apps/client/build/web
fi
[ -f "$WEB/index.html" ] || { echo "There is no web app in $WEB"; exit 1; }

rm -rf "$folder"
mkdir -p "$folder"
"$root/tool/describe_plugin.py" meta "$version" >"$folder/meta.json"
docker run --rm --network none --user "$(id -u):$(id -g)" -e HOME=/tmp \
  -v "$root/plugin:/plugin:ro" -v "$(realpath "$WEB"):/web:ro" -v "$root/tool/toolchain/plugin.sh:/plugin.sh:ro" -v "$folder:/out" \
  "$plugin_image" sh /plugin.sh "$version" "$package"
rm "$folder/meta.json"
"$root/tool/describe_plugin.py" catalogue "$folder/$package" "$version" >"$folder/manifest.json"
du -sh --apparent-size "$folder/$package"
sha256sum "$folder/$package"
