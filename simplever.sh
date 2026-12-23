#!/usr/bin/env bash
# Prints the next version of a release line, based on the tags on origin.
set -euo pipefail

fail() {
  echo "::error title=simplever::$1" >&2
  exit 1
}

num='(0|[1-9][0-9]{0,8})'
version=""
start=""
max=""
config="${INPUT_CONFIG:-.github/simplever.yml}"
# "*" means not set, as an empty prefix is allowed.
prefix="*"

# The config is read as text so that 2.10 does not become 2.1.
if [[ -f $config ]]; then
  value='["'\'']?([0-9.]+)["'\'']?[[:space:]]*(#.*)?$'
  version_key="^version:[[:space:]]+$value"
  max_key="^max:[[:space:]]+$value"
  prefix_key='^tag-prefix:[[:space:]]+(""|'\'\''|["'\'']?([A-Za-z0-9._/-]+)["'\'']?)[[:space:]]*(#.*)?$'
  start_key='^start:[[:space:]]*(#.*)?$'
  item="^[[:space:]]*-[[:space:]]+$value"
  blank='^[[:space:]]*(#.*)?$'
  n=0
  in_start=0
  seen_start=0
  while IFS= read -r line || [[ -n $line ]]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    if [[ $line =~ $version_key ]]; then
      [[ -z $version ]] || fail "$config:$n: duplicate key 'version'"
      version="${BASH_REMATCH[1]}"
      in_start=0
    elif [[ $line =~ $max_key ]]; then
      [[ -z $max ]] || fail "$config:$n: duplicate key 'max'"
      max="${BASH_REMATCH[1]}"
      in_start=0
    elif [[ $line =~ $prefix_key ]]; then
      [[ $prefix == "*" ]] || fail "$config:$n: duplicate key 'tag-prefix'"
      prefix="${BASH_REMATCH[2]}"
      in_start=0
    elif [[ $line =~ $start_key ]]; then
      ((seen_start == 0)) || fail "$config:$n: duplicate key 'start'"
      in_start=1
      seen_start=1
    elif ((in_start)) && [[ $line =~ $item ]]; then
      start+="${BASH_REMATCH[1]} "
    elif [[ ! $line =~ $blank && $line != '---' ]]; then
      fail "$config:$n: expected 'version:', 'max:', 'tag-prefix:' or a 'start:' list"
    fi
  done < "$config"
elif [[ -z ${INPUT_VERSION:-} ]]; then
  fail "no version input and no config file at $config"
fi

version="${INPUT_VERSION:-$version}"
start="${INPUT_START:-$start}"
max="${INPUT_MAX:-$max}"
if [[ ${INPUT_TAG_PREFIX-*} != "*" ]]; then
  prefix="$INPUT_TAG_PREFIX"
elif [[ $prefix == "*" ]]; then
  prefix=v
fi

[[ $version =~ ^$num\.$num(\.$num)?$ ]] || fail "version must look like 2.0 or 2.0.1"
[[ -z $max || $max =~ ^$num$ ]] || fail "max must be a whole number like 255"
[[ $prefix =~ ^[A-Za-z0-9._/-]*$ ]] || fail "invalid tag-prefix"

next=0
seen=" "
read -r -d '' -a starts <<< "$start" || true
for entry in ${starts[@]+"${starts[@]}"}; do
  [[ $entry =~ ^$num\.$num\.$num(\.$num)?$ ]] || fail "start versions must look like 2.0.15 or 2.0.1.15"
  release="${entry%.*}"
  [[ $seen != *" $release "* ]] || fail "start has more than one version for $release"
  seen+="$release "
  if [[ $release == "$version" ]]; then
    next="${entry##*.}"
  fi
done

# Ask the remote, so shallow checkouts without tags still work.
# awk finds the highest number, as a Bash loop is slow with many tags.
last="$(
  git ls-remote --tags --refs origin |
    awk -v start="refs/tags/$prefix$version." '
      BEGIN { last = -1 }
      index($2, start) == 1 {
        number = substr($2, length(start) + 1)
        if (number ~ /^(0|[1-9][0-9]*)$/ && length(number) <= 9 && number + 0 > last) last = number + 0
      }
      END { print last }
    '
)" || fail "could not read tags from origin"

if ((last >= next)); then
  next=$((last + 1))
fi
previous=""
if ((last >= 0)); then
  previous="$prefix$version.$last"
fi

if [[ -n $max ]] && ((next > max)); then
  fail "next version $version.$next is above max $max, move to a new release line"
fi

result="$version.$next"
IFS=. read -r major minor patch bugfix <<< "$result"
echo "$result"
if [[ -n ${GITHUB_OUTPUT:-} ]]; then
  {
    echo "version=$result"
    echo "tag=$prefix$result"
    echo "previous-tag=$previous"
    echo "major=$major"
    echo "minor=$minor"
    echo "patch=$patch"
    echo "bugfix=$bugfix"
  } >> "$GITHUB_OUTPUT"
fi
