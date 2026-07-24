#!/usr/bin/env bash
# List immediate subdirectories by disk usage, largest first.
set -euo pipefail
export LC_ALL=C

VERSION="2.0.0"
INCLUDE_HIDDEN=0
TARGET="."
TARGET_SET=0

usage() {
  printf '%s\n' \
    'Usage: directory-sizes.sh [--all] [DIRECTORY]' \
    '' \
    'List immediate subdirectories by allocated disk usage, largest first.' \
    'Hidden directories are excluded unless --all is supplied.' \
    '' \
    'Options:' \
    '  --all      Include hidden immediate subdirectories' \
    '  -h, --help Show this help' \
    '  --version  Print the script version'
}

while (($#)); do
  case "$1" in
    --all) INCLUDE_HIDDEN=1 ;;
    -h|--help) usage; exit 0 ;;
    --version) printf '%s\n' "$VERSION"; exit 0 ;;
    --) shift; break ;;
    -*) printf 'ERROR: unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    *)
      if ((TARGET_SET)); then
        printf 'ERROR: only one directory may be supplied\n' >&2
        exit 2
      fi
      TARGET="$1"
      TARGET_SET=1
      ;;
  esac
  shift
done

if (($#)); then
  if ((TARGET_SET)) || (($# > 1)); then
    printf 'ERROR: only one directory may be supplied\n' >&2
    exit 2
  fi
  TARGET="$1"
fi

if [[ "$TARGET" == -* ]]; then
  TARGET="./$TARGET"
fi

if [[ ! -d "$TARGET" ]]; then
  printf 'ERROR: not a directory: %s\n' "$TARGET" >&2
  exit 1
fi

find_args=("$TARGET" -mindepth 1 -maxdepth 1 -type d)
if (( ! INCLUDE_HIDDEN )); then
  find_args+=('!' -name '.*')
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
DIRECTORIES_FILE="$TMP_DIR/directories"
RECORDS_FILE="$TMP_DIR/records"
: >"$RECORDS_FILE"

if ! find "${find_args[@]}" -print0 >"$DIRECTORIES_FILE"; then
  printf 'ERROR: could not enumerate directories under: %s\n' "$TARGET" >&2
  exit 1
fi

while IFS= read -r -d '' directory; do
  if ! du_output="$(du -s -B1 -- "$directory")"; then
    printf 'ERROR: could not measure directory: %s\n' "$directory" >&2
    exit 1
  fi
  if [[ "$du_output" =~ ^([0-9]+)[[:space:]] ]]; then
    bytes="${BASH_REMATCH[1]}"
  else
    printf 'ERROR: unexpected du output for: %s\n' "$directory" >&2
    exit 1
  fi
  printf '%s\t%s\0' "$bytes" "$directory" >>"$RECORDS_FILE"
done <"$DIRECTORIES_FILE"

sort -z -nr "$RECORDS_FILE" | while IFS=$'\t' read -r -d '' bytes directory; do
  if command -v numfmt >/dev/null 2>&1; then
    size="$(numfmt --to=iec-i --suffix=B "$bytes")"
  else
    size="${bytes}B"
  fi
  printf '%s\t%s\n' "$size" "$directory"
done
