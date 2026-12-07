#!/bin/sh
# Points <image>:latest at the released <image>:<version>, and changes nothing
# else: the manifest of the version is copied as it is (same digest), so
# `latest` is exactly that release. Refuses a version that was never published.
#
# Usage: scripts/promote-latest.sh <image> <version>   e.g. ghcr.io/o/r 1.2.3
set -eu

if [ $# -ne 2 ]; then
  echo "usage: $0 <image> <version>" >&2
  exit 2
fi
image=$1
version=${2#v}
if ! printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'; then
  echo "not a version: $2" >&2
  exit 1
fi

digest() {
  docker buildx imagetools inspect --format '{{.Manifest.Digest}}' "$1"
}

if ! want=$(digest "$image:$version" 2>/dev/null) || [ -z "$want" ]; then
  echo "$image:$version is not published" >&2
  exit 1
fi
before=$(digest "$image:latest" 2>/dev/null || echo none)

docker buildx imagetools create --prefer-index=false --tag "$image:latest" "$image:$version"

now=$(digest "$image:latest")
if [ "$now" != "$want" ]; then
  echo "$image:latest is $now, expected $want" >&2
  exit 1
fi
echo "$image:latest: $before -> $now ($version)"
