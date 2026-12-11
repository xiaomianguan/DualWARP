#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
  android|ios) platform=$1 ;;
  *) printf 'Usage: %s android|ios\n' "$0" >&2; exit 2 ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/core"
tools_dir=$(mktemp -d "${TMPDIR:-/tmp}/dualwarp-tools.XXXXXX")
trap 'rm -rf "$tools_dir"' EXIT
GOBIN="$tools_dir" go install github.com/sagernet/gomobile/cmd/gomobile@v0.1.13 github.com/sagernet/gomobile/cmd/gobind@v0.1.13
export PATH="$tools_dir:$PATH"

if [[ "$platform" == android ]]; then
  mkdir -p "$root/android/app/libs"
  gomobile bind -target="${ANDROID_BIND_TARGET:-android/arm,android/arm64,android/amd64}" \
    -androidapi=24 -tags=no_easytier,cmfa -ldflags='-s -w' \
    -o "$root/android/app/libs/dualwarp.aar" ./engine
else
  mkdir -p "$root/ios/Native"
  gomobile bind -target="${IOS_BIND_TARGET:-ios/arm64,iossimulator/arm64,iossimulator/amd64}" \
    -iosversion=15.0 -tags=no_easytier -ldflags='-s -w' \
    -o "$root/ios/Native/DualWarpCore.xcframework" ./engine
fi
