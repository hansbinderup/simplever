#!/usr/bin/env bash
# Times simplever.sh against local repositories with many tags.
# Usage: bash benchmark.sh [number of tags...]
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/simplever.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unset GITHUB_OUTPUT INPUT_START INPUT_CONFIG INPUT_TAG_PREFIX INPUT_MAX
export INPUT_VERSION=2.0
export LC_ALL=C
TIMEFORMAT=%R

[[ $# -gt 0 ]] || set -- 1000 10000 100000 1000000

git init -q "$tmp/work"
cd "$tmp/work"
git -c user.name=benchmark -c user.email=benchmark@example.invalid -c commit.gpgsign=false \
  commit -q --allow-empty -m init
commit="$(git rev-parse HEAD)"
git clone -q --bare . "$tmp/origin"
git remote add origin "file://$tmp/origin"

# Writes the tags straight to packed-refs, as creating them one by one takes too long.
create_tags() { # count, "one" line or "many" lines
  {
    echo "# pack-refs with: peeled fully-peeled sorted "
    awk -v count="$1" -v lines="$2" -v commit="$commit" 'BEGIN {
      for (i = 0; i < count; i++) {
        if (lines == "one") tag = "2.0." i
        else tag = int(i / 1000) "." int(i / 100) % 10 "." i % 100
        print commit " refs/tags/v" tag
      }
    }' | sort -k 2
  } > "$tmp/origin/packed-refs"
}

# Prints the fastest of three runs, and checks the result.
measure() { # expected version
  local best="" seconds i
  for i in 1 2 3; do
    seconds="$({ time bash "$script" > "$tmp/version"; } 2>&1)"
    if [[ "$(cat "$tmp/version")" != "$1" ]]; then
      echo "expected $1, got $(cat "$tmp/version") $seconds" >&2
      return 1
    fi
    best="$(printf '%s\n' $best "$seconds" | sort -n | head -n 1)"
  done
  echo "$best"
}

echo "| Tags | On many lines | On one line |"
echo "| ---: | ---: | ---: |"
for count in "$@"; do
  create_tags "$count" many
  # Every line has 100 tags, and 2.0 starts after the first 2000.
  next=$((count - 2000))
  if ((next < 0)); then next=0; fi
  if ((next > 100)); then next=100; fi
  many="$(measure "2.0.$next")"
  create_tags "$count" one
  one="$(measure "2.0.$count")"
  echo "| $count | $many s | $one s |"
done
