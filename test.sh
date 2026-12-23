#!/usr/bin/env bash
# Runs simplever.sh against a throwaway repository.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/simplever.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unset GITHUB_OUTPUT INPUT_VERSION INPUT_START INPUT_CONFIG INPUT_TAG_PREFIX INPUT_MAX

git init -q --bare "$tmp/origin"
git init -q "$tmp/work"
cd "$tmp/work"
git config user.name test
git config user.email test@example.invalid
git config commit.gpgsign false
git config tag.gpgsign false
git remote add origin "$tmp/origin"
git commit -q --allow-empty -m init
mkdir .github

failed=0
report() { # name, expected, got
  if [[ $3 == "$2" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected '$2', got '$3'"
    failed=1
  fi
}
write_config() {
  rm -f .github/simplever.yml
  [[ -z $1 ]] || printf -- "$1" > .github/simplever.yml
}
check() { # name, expected version, config, [VAR=value...]
  local name="$1" want="$2" got
  write_config "$3"
  shift 3
  got="$(env "$@" bash "$script" 2> "$tmp/stderr")" || got="error: $(cat "$tmp/stderr")"
  report "$name" "$want" "$got"
}
check_error() { # name, expected message, config, [VAR=value...]
  local name="$1" want="$2" got
  write_config "$3"
  shift 3
  : > "$tmp/output"
  if got="$(env GITHUB_OUTPUT="$tmp/output" "$@" bash "$script" 2> "$tmp/stderr")"; then
    got="success: $got"
  else
    # The last line is ours, git may print its own errors first.
    got="$got$(tail -n 1 "$tmp/stderr")$(cat "$tmp/output")"
  fi
  report "$name" "::error title=simplever::$want" "$got"
}
check_outputs() { # name, expected outputs on one line, [VAR=value...]
  local name="$1" want="$2" got
  write_config ''
  shift 2
  : > "$tmp/output"
  env GITHUB_OUTPUT="$tmp/output" "$@" bash "$script" > /dev/null 2>&1 || true
  got="$(paste -sd ' ' "$tmp/output")"
  report "$name" "$want" "$got"
}
tag() {
  local t
  for t in "$@"; do git update-ref "refs/tags/$t" HEAD; done
  git push -q origin --tags
}

file=.github/simplever.yml
bad_line="expected 'version:', 'max:', 'tag-prefix:' or a 'start:' list"
bad_version="version must look like 2.0 or 2.0.1"
bad_start="start versions must look like 2.0.15 or 2.0.1.15"
bad_max="max must be a whole number like 255"

echo "# Tags and start"
check "new line starts at 0" 2.0.0 'version: 2.0\n'
check "start without tags" 2.0.15 'version: 2.0\nstart:\n  - 2.0.15\n'
tag v2.0.3 v2.1.0 v2.10.4 5.0.7
check "continues from the last tag" 2.0.4 'version: 2.0\n'
check "start skips ahead of tags" 2.0.15 'version: 2.0\nstart:\n  - 2.0.15\n'
tag v2.0.15 v2.0.9
check "tags pass start" 2.0.16 'version: 2.0\nstart:\n  - 2.0.15\n'
check "highest number wins, not the last in the alphabet" 2.0.16 'version: 2.0\n'
check "2.10 is not 2.1" 2.10.5 'version: 2.10\n'
check "2.1 is not 2.10" 2.1.1 'version: 2.1\n'
tag v2.0.99-rc.1 v2.0.098 v2.0.x v2.0.1234567890 xv2.0.97 v12.0.96
check "other tags are ignored" 2.0.16 'version: 2.0\n'
git tag -a v6.0.4 -m annotated
git push -q origin --tags
check "annotated tags" 6.0.5 'version: 6.0\n'
git tag v6.0.20
check "tags that are not pushed are ignored" 6.0.5 'version: 6.0\n'
git tag -d v6.0.4 v6.0.20 > /dev/null
check "tags missing from the checkout are used" 6.0.5 'version: 6.0\n'

echo "# Start list"
list='start:\n  - 2.0.15\n  - 2.1.7 # comment\n\n  - "2.10.20"\n'
check "first line" 2.0.16 "version: 2.0\n$list"
check "second line" 2.1.7 "version: 2.1\n$list"
check "third line" 2.10.20 "version: 2.10\n$list"
check "before version" 2.1.7 "${list}version: 2.1\n"
check "line missing from the list" 3.0.0 "version: 3.0\n$list"
check "only another line" 2.1.1 'version: 2.1\nstart:\n  - 2.0.15\n'
check "not indented" 2.1.7 'version: 2.1\nstart:\n- 2.1.7\n'
check "empty list" 2.0.16 'version: 2.0\nstart: # none\n'
check_error "same line twice" "start has more than one version for 2.0" 'version: 2.0\nstart:\n  - 2.0.15\n  - 2.0.20\n'
check_error "too few numbers, also for another line" "$bad_start" 'version: 2.0\nstart:\n  - 2.1\n'
check_error "too many numbers" "$bad_start" 'version: 2.0\nstart:\n  - 2.0.1.2.3\n'
check_error "leading zero" "$bad_start" 'version: 2.0\nstart:\n  - 2.0.015\n'
check_error "item outside the list" "$file:1: $bad_line" '- 2.0.15\nversion: 2.0\n'
check_error "item after another key" "$file:3: $bad_line" 'start:\nversion: 2.0\n  - 2.0.15\n'
check_error "item after max" "$file:4: $bad_line" 'version: 2.0\nstart:\nmax: 255\n  - 2.0.15\n'
check_error "not a list" "$file:2: $bad_line" 'version: 2.0\nstart: 2.0.15\n'

echo "# Max"
check "at the limit" 2.0.16 'version: 2.0\nmax: 16\n'
check_error "above the limit" "next version 2.0.16 is above max 15, move to a new release line" 'version: 2.0\nmax: 15\n'
check "start at the limit" 4.0.255 'version: 4.0\nstart:\n  - 4.0.255\nmax: 255\n'
check_error "start above the limit" "next version 4.0.256 is above max 255, move to a new release line" 'version: 4.0\nstart:\n  - 4.0.256\nmax: 255\n'
check "applies to the last number only" 300.300.0 'version: 300.300\nmax: 255\n'
check "after a start list" 2.0.16 'version: 2.0\nstart:\n  - 2.0.15\nmax: 255 # uint8\n'
check "limit of 0" 3.0.0 'version: 3.0\nmax: 0\n'
check_error "not a whole number" "$bad_max" 'version: 2.0\nmax: 2.5\n'
check_error "leading zero" "$bad_max" 'version: 2.0\nmax: 0255\n'
check_error "text" "$bad_max" 'version: 2.0\n' INPUT_MAX=lots

echo "# Four numbers"
check "new line starts at 0" 2.0.1.0 'version: 2.0.1\n'
tag v2.0.1.0 v2.0.1.7 v2.0.1.10
check "continues from the last tag" 2.0.1.11 'version: 2.0.1\n'
check "tags do not affect 2.0" 2.0.16 'version: 2.0\n'
check "start, mixed with three numbers" 2.0.1.15 'version: 2.0.1\nstart:\n  - 2.0.20\n  - 2.0.1.15\n'
check "start for four numbers does not affect 2.0" 2.0.20 'version: 2.0\nstart:\n  - 2.0.20\n  - 2.0.1.15\n'
check_error "start twice" "start has more than one version for 2.0.1" 'version: 2.0.1\nstart:\n  - 2.0.1.15\n  - 2.0.1.16\n'
check "at the limit" 2.0.1.11 'version: 2.0.1\nmax: 11\n'
check_error "above the limit" "next version 2.0.1.11 is above max 10, move to a new release line" 'version: 2.0.1\nmax: 10\n'

echo "# Version"
check "largest numbers" 999999999.0.0 'version: 999999999.0\n'
check_error "one number" "$bad_version" 'version: 2\n'
check_error "four numbers" "$bad_version" 'version: 2.0.1.0\n'
check_error "leading zero" "$bad_version" 'version: 2.01\n'
check_error "ten digits" "$bad_version" 'version: 1234567890.0\n'
check_error "missing number" "$bad_version" 'version: 2.\n'
check_error "only in start" "$bad_version" 'start:\n  - 2.0.15\n'

echo "# Config file"
check "quotes, comments and CRLF" 2.0.16 '# line\r\nversion: "2.0" # now\r\n'
check "single quotes" 2.0.16 "version: '2.0'\n"
check "document marker" 2.0.16 '---\nversion: 2.0\n'
check "document marker with CRLF" 2.0.16 '---\r\nversion: 2.0\r\n'
check "no newline at the end" 2.0.16 'version: 2.0'
check_error "unknown key" "$file:2: $bad_line" 'version: 2.0\nstrat:\n'
check_error "text as version" "$file:1: $bad_line" 'version: latest\n'
check_error "version twice" "$file:2: duplicate key 'version'" 'version: 2.0\nversion: 2.1\n'
check_error "start twice" "$file:3: duplicate key 'start'" 'version: 2.0\nstart:\nstart:\n'
check_error "max twice" "$file:3: duplicate key 'max'" 'version: 2.0\nmax: 255\nmax: 100\n'
check_error "missing file" "no version input and no config file at $file" ''
mkdir app
printf 'version: 2.1\n' > app/simplever.yml
check "other path" 2.1.1 'version: 2.0\n' INPUT_CONFIG=app/simplever.yml
check_error "missing file at other path" "no version input and no config file at nope.yml" 'version: 2.0\n' INPUT_CONFIG=nope.yml

echo "# Inputs"
check "version without a config file" 3.0.0 '' INPUT_VERSION=3.0
check "version overrides the config file" 2.1.1 'version: 2.0\n' INPUT_VERSION=2.1
check "version uses start from the config file" 2.1.7 "version: 2.0\n$list" INPUT_VERSION=2.1
check "start with one row" 2.0.40 'version: 2.0\n' INPUT_START=2.0.40
check "start with several rows" 2.1.9 'version: 2.1\n' INPUT_START=$'2.0.15\n2.1.9\n'
check "start replaces the config file" 2.1.1 'version: 2.1\nstart:\n  - 2.1.7\n' INPUT_START=2.0.40
check "max overrides the config file" 2.0.16 'version: 2.0\nmax: 15\n' INPUT_MAX=255
check "empty inputs are not set" 2.0.16 'version: 2.0\n' INPUT_VERSION= INPUT_START= INPUT_MAX= INPUT_CONFIG=
check_error "config file is still checked" "$file:1: $bad_line" 'strat:\n' INPUT_VERSION=2.0
check_error "unsafe version" "$bad_version" '' 'INPUT_VERSION=2.0;id'
check_error "unsafe start" "$bad_start" 'version: 2.0\n' 'INPUT_START=2.0.1;id'

echo "# Tag prefix"
tag release-2.0.30 app/v2.0.40
check "empty" 5.0.8 'version: 5.0\n' INPUT_TAG_PREFIX=
check "text" 2.0.31 'version: 2.0\n' INPUT_TAG_PREFIX=release-
check "path" 2.0.41 'version: 2.0\n' INPUT_TAG_PREFIX=app/v
check "upper case is different" 2.0.0 'version: 2.0\n' INPUT_TAG_PREFIX=V
check "in the config file" 2.0.31 'version: 2.0\ntag-prefix: release-\n'
check "in the config file with quotes and a comment" 2.0.41 'version: 2.0\ntag-prefix: "app/v" # app\r\n'
check "empty in the config file" 5.0.8 'version: 5.0\ntag-prefix: ""\n'
check "empty with single quotes" 5.0.8 "version: 5.0\ntag-prefix: ''\n"
check "after a start list" 2.0.50 'version: 2.0\nstart:\n  - 2.0.50\ntag-prefix: release-\n'
check "input overrides the config file" 2.0.41 'version: 2.0\ntag-prefix: release-\n' INPUT_TAG_PREFIX=app/v
check "input v overrides the config file" 2.0.16 'version: 2.0\ntag-prefix: release-\n' INPUT_TAG_PREFIX=v
check "empty input overrides the config file" 5.0.8 'version: 5.0\ntag-prefix: release-\n' INPUT_TAG_PREFIX=
check "input that is not set uses the config file" 2.0.31 'version: 2.0\ntag-prefix: release-\n' 'INPUT_TAG_PREFIX=*'
check "not set anywhere is v" 2.0.16 'version: 2.0\n' 'INPUT_TAG_PREFIX=*'
check_error "no value in the config file" "$file:2: $bad_line" 'version: 2.0\ntag-prefix: # none\n'
check_error "not allowed in the config file" "$file:2: $bad_line" 'version: 2.0\ntag-prefix: v*\n'
check_error "item after tag-prefix" "$file:4: $bad_line" 'version: 2.0\nstart:\ntag-prefix: v\n  - 2.0.15\n'
check_error "twice in the config file" "$file:3: duplicate key 'tag-prefix'" 'version: 2.0\ntag-prefix: ""\ntag-prefix: v\n'
check_error "not allowed" "invalid tag-prefix" 'version: 2.0\n' 'INPUT_TAG_PREFIX=v*'

echo "# Outputs"
check_outputs "three numbers" "version=2.0.16 tag=v2.0.16 previous-tag=v2.0.15 major=2 minor=0 patch=16 bugfix=" INPUT_VERSION=2.0
check_outputs "four numbers" "version=2.0.1.11 tag=v2.0.1.11 previous-tag=v2.0.1.10 major=2 minor=0 patch=1 bugfix=11" INPUT_VERSION=2.0.1
check_outputs "no tags" "version=3.0.0 tag=v3.0.0 previous-tag= major=3 minor=0 patch=0 bugfix=" INPUT_VERSION=3.0
tag v7.0.0
check_outputs "previous tag ends in 0" "version=7.0.1 tag=v7.0.1 previous-tag=v7.0.0 major=7 minor=0 patch=1 bugfix=" INPUT_VERSION=7.0
check_outputs "previous tag is below start" "version=2.0.50 tag=v2.0.50 previous-tag=v2.0.15 major=2 minor=0 patch=50 bugfix=" INPUT_VERSION=2.0 INPUT_START=2.0.50
check_outputs "tag prefix" "version=2.0.31 tag=release-2.0.31 previous-tag=release-2.0.30 major=2 minor=0 patch=31 bugfix=" INPUT_VERSION=2.0 INPUT_TAG_PREFIX=release-

echo "# Origin"
git remote set-url origin "$tmp/missing"
check_error "unreachable" "could not read tags from origin" 'version: 2.0\n'

exit "$failed"
