#!/usr/bin/env bash
# Report memory, swap, load, and Linux pressure-stall information without process details.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
WARN_PERCENT=85
CRITICAL_PERCENT=95
PROC_ROOT="${PROC_ROOT:-/proc}"

usage() {
  printf '%s\n' \
    'Usage: memory-pressure.sh [--warn-percent N] [--critical-percent N]' \
    '' \
    'Report memory, swap, normalized load, and memory PSI when available.' \
    'No process names, arguments, or machine identifiers are displayed.' \
    '' \
    'Options:' \
    '  --warn-percent N      Warning memory/swap threshold (default: 85)' \
    '  --critical-percent N  Critical memory/swap threshold (default: 95)' \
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
if [[ ! -r "$PROC_ROOT/meminfo" || ! -r "$PROC_ROOT/loadavg" ]]; then
  printf 'ERROR: Linux memory/load information is unavailable\n' >&2
  exit 1
fi

mem_total="$(awk '/^MemTotal:/{print $2; exit}' "$PROC_ROOT/meminfo")"
mem_available="$(awk '/^MemAvailable:/{print $2; exit}' "$PROC_ROOT/meminfo")"
swap_total="$(awk '/^SwapTotal:/{print $2; exit}' "$PROC_ROOT/meminfo")"
swap_free="$(awk '/^SwapFree:/{print $2; exit}' "$PROC_ROOT/meminfo")"
if [[ ! "$mem_total" =~ ^[0-9]+$ || ! "$mem_available" =~ ^[0-9]+$ ]] || ((mem_total == 0)); then
  printf 'ERROR: memory information has an unexpected format\n' >&2
  exit 1
fi
[[ "$swap_total" =~ ^[0-9]+$ ]] || swap_total=0
[[ "$swap_free" =~ ^[0-9]+$ ]] || swap_free=0

memory_used_percent=$(((mem_total - mem_available) * 100 / mem_total))
swap_used_percent=0
if ((swap_total > 0)); then
  swap_used_percent=$(((swap_total - swap_free) * 100 / swap_total))
fi
load1="$(awk '{print $1; exit}' "$PROC_ROOT/loadavg")"
cores="${CPU_COUNT:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || printf '1')}"
if [[ ! "$cores" =~ ^[0-9]+$ ]] || ((cores < 1)); then
  cores=1
fi
if [[ ! "$load1" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  printf 'ERROR: load information has an unexpected format\n' >&2
  exit 1
fi
load_per_core="$(awk -v value="$load1" -v count="$cores" 'BEGIN { printf "%.2f", value / count }')"

memory_psi='unavailable'
if [[ -r "$PROC_ROOT/pressure/memory" ]]; then
  memory_psi="$(awk '/^some / { for (i=1;i<=NF;i++) if ($i ~ /^avg10=/) { sub(/^avg10=/,"",$i); print $i; exit } }' "$PROC_ROOT/pressure/memory")"
  [[ -n "$memory_psi" ]] || memory_psi='unavailable'
fi

overall_status='ok'
if ((memory_used_percent >= CRITICAL_PERCENT || swap_used_percent >= CRITICAL_PERCENT)) \
  || awk -v value="$load_per_core" 'BEGIN { exit !(value >= 2.0) }'; then
  overall_status='critical'
elif ((memory_used_percent >= WARN_PERCENT || swap_used_percent >= WARN_PERCENT)) \
  || awk -v value="$load_per_core" 'BEGIN { exit !(value >= 1.0) }'; then
  overall_status='warning'
fi

printf 'status=%s\n' "$overall_status"
printf 'memory_used_percent=%d\nswap_used_percent=%d\n' "$memory_used_percent" "$swap_used_percent"
printf 'load1=%s cores=%d load_per_core=%s\n' "$load1" "$cores" "$load_per_core"
printf 'memory_psi_some_avg10=%s\n' "$memory_psi"
