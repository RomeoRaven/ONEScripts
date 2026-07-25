#!/usr/bin/env bash
# Report aggregate systemd health without exposing unit names by default.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
SHOW_UNITS=0

usage() {
  printf '%s\n' \
    'Usage: service-health.sh [--show-units]' \
    '' \
    'Report systemd state and failed-unit count.' \
    'Unit names and descriptions are omitted unless --show-units is supplied.' \
    '' \
    'Options:' \
    '  --show-units  Include failed unit names (descriptions remain omitted)' \
    '  -h, --help    Show this help' \
    '  --version     Print the script version'
}

case "${1:-}" in
  --show-units) SHOW_UNITS=1 ;;
  -h|--help) usage; exit 0 ;;
  --version) printf '%s\n' "$VERSION"; exit 0 ;;
  '') ;;
  *) printf 'ERROR: unsupported argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac
if (($# > 1)); then
  printf 'ERROR: this script accepts at most one option\n' >&2
  exit 2
fi

SYSTEMCTL_BIN="${SYSTEMCTL_BIN:-$(command -v systemctl 2>/dev/null || true)}"
if [[ -z "$SYSTEMCTL_BIN" || ! -x "$SYSTEMCTL_BIN" ]]; then
  printf 'ERROR: systemctl was not found; this module requires systemd\n' >&2
  exit 1
fi

system_state="$("$SYSTEMCTL_BIN" is-system-running 2>/dev/null || true)"
system_state="${system_state%%$'\n'*}"
[[ -n "$system_state" ]] || system_state='unknown'
if ! failed_output="$("$SYSTEMCTL_BIN" --failed --no-legend --no-pager --plain 2>/dev/null)"; then
  printf 'ERROR: failed systemd units could not be collected\n' >&2
  exit 1
fi

failed_units=()
while IFS= read -r line; do
  [[ -n "$line" ]] || continue
  unit="${line%%[[:space:]]*}"
  [[ -n "$unit" ]] && failed_units+=("$unit")
done <<<"$failed_output"
failed_count="${#failed_units[@]}"

status='ok'
if ((failed_count > 0)); then
  status='warning'
elif [[ "$system_state" == 'offline' || "$system_state" == 'unknown' ]]; then
  status='unavailable'
elif [[ "$system_state" != 'running' ]]; then
  status='warning'
fi

printf 'status=%s\nsystem_state=%s\nfailed_count=%d\n' "$status" "$system_state" "$failed_count"
if ((SHOW_UNITS)); then
  printf 'unit_names_omitted=no\n'
  for unit in "${failed_units[@]}"; do
    printf 'failed_unit=%s\n' "$unit"
  done
else
  printf 'unit_names_omitted=yes\n'
fi
