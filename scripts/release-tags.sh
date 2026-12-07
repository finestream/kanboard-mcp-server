#!/bin/sh
# Prints the image tags a release publishes, one per line:
#   <image>:<version>, <image>:<major>.<minor> (not for a pre-release) and <image>:edge.
# Never <image>:latest: that label moves only with .github/workflows/promote-latest.yml.
#
# Usage: scripts/release-tags.sh <image> <tag or version>   e.g. ghcr.io/o/r v1.2.3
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

echo "$image:$version"
case $version in
  *-*) ;;
  *) echo "$image:${version%.*}" ;;
esac
echo "$image:edge"
