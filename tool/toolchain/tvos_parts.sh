#!/usr/bin/env bash
# Fetches what the app for the Apple TV is built with, on a Mac, and checks it. tool/setup.sh runs this. Safe to run again.
set -euo pipefail
source "$(dirname "$0")/../env.sh"

if [ ! -d "$FLUTTER_TVOS_ROOT" ]; then
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$flutter_tvos_version" https://github.com/fluttertv/flutter-tvos.git "$FLUTTER_TVOS_ROOT"
fi
if [ "$(git -C "$FLUTTER_TVOS_ROOT" rev-parse HEAD)" != "$flutter_tvos_commit" ]; then
  echo "$FLUTTER_TVOS_ROOT is not version $flutter_tvos_version. Remove it and run this again."
  exit 1
fi
# It leaves Flutter as it is, so the one that is here already will do. It would fetch another version into its place.
if [ "$(cat "$FLUTTER_TVOS_ROOT/bin/internal/flutter.version")" != "$flutter_commit" ]; then
  echo "flutter-tvos $flutter_tvos_version is not made for Flutter $flutter_version."
  exit 1
fi
ln -sfn "$OFFICIAL_FLUTTER_ROOT" "$FLUTTER_TVOS_ROOT/flutter"

# It takes the engine from the folder "artifacts" beside it before it fetches any. That may be somebody else's, who keeps all
# that was in there. An engine that is not whole goes too: the next time the tool would fetch one itself, and check nothing.
engine=$FLUTTER_TVOS_ROOT/engine_artifacts
downloads=$(dirname "$FLUTTER_TVOS_ROOT")/artifacts
fetched=()
tidy() {
  local code=$? file
  # The bash of a Mac takes an empty list for one that was never set.
  for file in ${fetched[@]+"${fetched[@]}"}; do rm -f "$file"; done
  [ -z "$is_ours" ] || rmdir "$downloads" || true
  [ "$code" = 0 ] || rm -rf "$engine"
}
if [ ! -d "$engine" ]; then
  is_ours=$([ -d "$downloads" ] || echo yes)
  trap tidy EXIT
  mkdir -p "$downloads"
  release=https://github.com/fluttertv/engine-artifacts/releases/download/$(cat "$FLUTTER_TVOS_ROOT/bin/internal/engine.version")
  while read -r _ name sum; do
    file=$downloads/$name
    if [ ! -e "$file" ]; then
      fetched+=("$file")
      curl -fsSL "$release/$name" -o "$file"
    fi
    echo "$sum  $file" | shasum -a 256 -c - >/dev/null || { echo "$file is not what $release/$name was"; exit 1; }
  done < <(grep -v '^#' "$root/tool/toolchain/tvos.txt")
fi
"$flutter_tvos" --no-version-check precache --tvos --no-ios --no-android --no-macos --no-web
# These two would be another 400 MB that no build here needs. It fetches all again as long as it misses one of them.
mkdir -p "$engine"/{tvos_debug_arm64,tvos_profile_arm64}
