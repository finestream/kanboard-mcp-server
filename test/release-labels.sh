#!/bin/sh
# Tests the release labels against a local registry (localhost:5000, the
# `registry` service of the CI job release-labels):
#   - a release publishes <version>, <major>.<minor> and edge, and leaves latest unchanged;
#   - promote-latest.sh moves latest to the given version and nothing else;
#   - promote-latest.sh refuses a malformed or unpublished version and leaves latest as it was.
set -eu

REGISTRY=${REGISTRY:-localhost:5000}
repo=test/release-labels
image=$REGISTRY/$repo
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fails=0

digest() { # tag -> manifest digest, or "none"
  d=$(curl -fsSI \
    -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "http://$REGISTRY/v2/$repo/manifests/$1" | tr -d '\r' | awk 'tolower($1) == "docker-content-digest:" { print $2 }') || true
  echo "${d:-none}"
}
expect() { # description, actual, expected
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: $2, expected $3"; fails=$((fails + 1)); fi
}
state() { for t in 0.1.0 0.1 0.2.0 0.2 edge latest; do printf '%s=%s ' "$t" "$(digest $t)"; done; }
build() { # content -> local image id tag
  mkdir -p "$work/$1"
  echo "$1" > "$work/$1/content"
  printf 'FROM scratch\nCOPY content /content\n' > "$work/$1/Dockerfile"
  docker build -q -t "local/$1" "$work/$1" >/dev/null
}
release() { # content, version: what the release job pushes
  build "$1"
  for t in $("$here/scripts/release-tags.sh" "$image" "v$2"); do
    docker tag "local/$1" "$t"
    docker push -q "$t" >/dev/null
  done
}

# Before: 0.1.0 released and promoted to latest.
release one 0.1.0
"$here/scripts/promote-latest.sh" "$image" 0.1.0
old=$(digest 0.1.0)
expect "0.1.0 is latest" "$(digest latest)" "$old"

# A release publishes <version>, <major>.<minor> and edge, and leaves latest unchanged.
release two 0.2.0
new=$(digest 0.2.0)
[ "$new" != none ] && [ "$new" != "$old" ] || { echo "FAIL 0.2.0 was not published"; exit 1; }
expect "release: 0.2.0 published" "$(digest 0.2.0)" "$new"
expect "release: 0.2 published" "$(digest 0.2)" "$new"
expect "release: edge moved to 0.2.0" "$(digest edge)" "$new"
expect "release: latest unchanged" "$(digest latest)" "$old"
expect "release tags never include latest" "$("$here/scripts/release-tags.sh" "$image" v0.2.0 | grep -c ':latest$' || true)" 0
expect "pre-release: version and edge only" "$("$here/scripts/release-tags.sh" i v1.0.0-rc.1 | tr '\n' ' ')" "i:1.0.0-rc.1 i:edge "

# Refusals leave everything as it was.
before=$(state)
if "$here/scripts/promote-latest.sh" "$image" 9.9.9 2>/dev/null; then expect "unpublished version refused" accepted refused; else expect "unpublished version refused" refused refused; fi
if "$here/scripts/promote-latest.sh" "$image" 'latest' 2>/dev/null; then expect "malformed version refused" accepted refused; else expect "malformed version refused" refused refused; fi
expect "refusals change nothing" "$(state)" "$before"

# Promotion moves latest to the given version and nothing else.
"$here/scripts/promote-latest.sh" "$image" v0.2.0
expect "promote: latest is 0.2.0" "$(digest latest)" "$new"
expect "promote: nothing else moved" "$(state)" "$(echo "$before" | sed "s|latest=$old|latest=$new|")"

# Back to an older version works the same way.
"$here/scripts/promote-latest.sh" "$image" 0.1.0
expect "promote back: latest is 0.1.0" "$(digest latest)" "$old"
expect "promote back: edge stays at 0.2.0" "$(digest edge)" "$new"

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
