#!/usr/bin/env bash
# Report filesystem capacity and inode pressure without displaying device names.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
WARN_PERCENT=85
CRITICAL_PERCENT=95
SHOW_MOUNTS=0

usage() {
  printf '%s\n' \
    'Usage: filesystem-health.sh [--warn-percent N] [--critical-percent N] [--show-mounts]' \
    '' \
    'Report capacity and inode pressure for local persistent filesystems.' \
    'Device and mount names are omitted by default.' \
    '' \
    'Options:' \
    '  --warn-percent N      Warning threshold (default: 85)' \
    '  --critical-percent N  Critical threshold (default: 95)' \
    '  --show-mounts         Include mount points in output' \
    '  -h, --help            Show this help' \
    '  --version             Print the script version'
}

normalize_uint() {
  local raw="$1" max="$2" normalized
  [[ "$raw" =~ ^0*([0-9]+)$ ]] || return 1
  normalized="${BASH_REMATCH[1]}"
  if ((${#normalized} > ${#max})) \
    || { ((${#normalized} == ${#max})) && [[ "$normalized" > "$max" ]]; }; then
    return 1
  fi
  printf '%s\n' "$normalized"
}

while (($#)); do
  case "$1" in
    --warn-percent)
      (($# >= 2)) || { printf 'ERROR: --warn-percent requires a value\n' >&2; exit 2; }
      WARN_PERCENT="$2"
      shift
      ;;
    --critical-percent)
      (($# >= 2)) || { printf 'ERROR: --critical-percent requires a value\n' >&2; exit 2; }
      CRITICAL_PERCENT="$2"
      shift
      ;;
    --show-mounts) SHOW_MOUNTS=1 ;;
    -h|--help) usage; exit 0 ;;
    --version) printf '%s\n' "$VERSION"; exit 0 ;;
    *) printf 'ERROR: unsupported argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if ! WARN_PERCENT="$(normalize_uint "$WARN_PERCENT" 100)" \
  || ! CRITICAL_PERCENT="$(normalize_uint "$CRITICAL_PERCENT" 100)" \
  || ((WARN_PERCENT < 1 || WARN_PERCENT >= CRITICAL_PERCENT)); then
  printf 'ERROR: thresholds must be integers with 1 <= warning < critical <= 100\n' >&2
  exit 2
fi

DF_BIN="${DF_BIN:-$(command -v df 2>/dev/null || true)}"
if [[ -z "$DF_BIN" || ! -x "$DF_BIN" ]]; then
  printf 'ERROR: df was not found\n' >&2
  exit 1
fi
if ! raw="$("$DF_BIN" -l -x tmpfs -x devtmpfs --output=target,pcent,ipcent 2>/dev/null)"; then
  printf 'ERROR: filesystem collection failed\n' >&2
  exit 1
fi

records=()
filesystem_count=0
warning_count=0
critical_count=0
overall_status='ok'
while IFS= read -r line; do
  if [[ "$line" =~ ^(.*[^[:space:]])[[:space:]]+([0-9]+)%[[:space:]]+(-|[0-9]+)%[[:space:]]*$ ]]; then
    mount="${BASH_REMATCH[1]}"
    used_percent="${BASH_REMATCH[2]}"
    inode_raw="${BASH_REMATCH[3]}"
    inode_percent=0
    [[ "$inode_raw" == '-' ]] || inode_percent="$inode_raw"
    row_status='ok'
    if ((used_percent >= CRITICAL_PERCENT || inode_percent >= CRITICAL_PERCENT)); then
      row_status='critical'
      critical_count=$((critical_count + 1))
      overall_status='critical'
    elif ((used_percent >= WARN_PERCENT || inode_percent >= WARN_PERCENT)); then
      row_status='warning'
      warning_count=$((warning_count + 1))
      [[ "$overall_status" == 'critical' ]] || overall_status='warning'
    fi
    filesystem_count=$((filesystem_count + 1))
    if ((SHOW_MOUNTS)); then
      records+=("mount=$mount used_percent=$used_percent inode_percent=$inode_percent status=$row_status")
    else
      records+=("target=$filesystem_count used_percent=$used_percent inode_percent=$inode_percent status=$row_status")
    fi
  fi
done <<<"$raw"

if ((filesystem_count == 0)); then
  printf 'ERROR: df returned no parseable filesystem rows\n' >&2
  exit 1
fi

mounts_omitted='yes'
((SHOW_MOUNTS == 0)) || mounts_omitted='no'
printf 'status=%s\nfilesystem_count=%d\nwarning_count=%d\ncritical_count=%d\nmounts_omitted=%s\n' \
  "$overall_status" "$filesystem_count" "$warning_count" "$critical_count" "$mounts_omitted"
printf '%s\n' "${records[@]}"
