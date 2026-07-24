#!/usr/bin/env bash
# Report privacy-safe Exim queue counts without displaying message metadata.
set -euo pipefail
export LC_ALL=C

VERSION="2.0.0"

usage() {
  printf '%s\n' \
    'Usage: exim-queue-health.sh' \
    '' \
    'Print total, frozen, older-than-one-hour, and older-than-one-day' \
    'Exim queue counts. Message contents and addresses are never displayed.' \
    '' \
    'Options:' \
    '  -h, --help Show this help' \
    '  --version  Print the script version'
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --version) printf '%s\n' "$VERSION"; exit 0 ;;
  '') ;;
  *) printf 'ERROR: unsupported argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac
if (($# > 1)); then
  printf 'ERROR: this script accepts no positional arguments\n' >&2
  exit 2
fi

resolve_command() {
  local override="$1" name="$2" fallback="$3"
  if [[ -n "$override" ]]; then
    [[ -x "$override" ]] || return 1
    printf '%s\n' "$override"
  elif command -v "$name" >/dev/null 2>&1; then
    command -v "$name"
  elif [[ -x "$fallback" ]]; then
    printf '%s\n' "$fallback"
  else
    return 1
  fi
}

numeric_count() {
  local output="$1"
  if [[ "$output" =~ ^[[:space:]]*([0-9]+)[[:space:]]*$ ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  elif [[ "$output" =~ ^(Count:[[:space:]]+)?([0-9]+)[[:space:]]+matches[[:space:]]+out[[:space:]]+of[[:space:]]+[0-9]+[[:space:]]+messages[[:space:]]*$ ]]; then
    printf '%s\n' "${BASH_REMATCH[2]}"
  else
    return 1
  fi
}

collect_count() {
  local label="$1" output count
  shift
  if ! output="$("$@" 2>&1)"; then
    printf 'ERROR: %s command failed\n' "$label" >&2
    return 1
  fi
  if ! count="$(numeric_count "$output")"; then
    printf 'ERROR: %s returned an unexpected count format\n' "$label" >&2
    return 1
  fi
  printf '%s\n' "$count"
}

EXIM="$(resolve_command "${EXIM_BIN:-}" exim /usr/sbin/exim || true)"
EXIQGREP="$(resolve_command "${EXIQGREP_BIN:-}" exiqgrep /usr/sbin/exiqgrep || true)"

if [[ -z "$EXIM" ]]; then
  printf 'ERROR: Exim was not found\n' >&2
  exit 1
fi

if ! total="$(collect_count 'Exim total queue' "$EXIM" -bpc)"; then
  exit 1
fi
printf 'total=%s\n' "$total"
if [[ -z "$EXIQGREP" ]]; then
  printf '%s\n' 'frozen=unavailable' 'older_than_1_hour=unavailable' 'older_than_24_hours=unavailable'
  exit 0
fi

if ! frozen="$(collect_count 'Exim frozen queue' "$EXIQGREP" -z -c)" \
  || ! older_one_hour="$(collect_count 'Exim queue older than one hour' "$EXIQGREP" -o 3600 -c)" \
  || ! older_one_day="$(collect_count 'Exim queue older than one day' "$EXIQGREP" -o 86400 -c)"; then
  exit 1
fi
printf 'frozen=%s\n' "$frozen"
printf 'older_than_1_hour=%s\n' "$older_one_hour"
printf 'older_than_24_hours=%s\n' "$older_one_day"
