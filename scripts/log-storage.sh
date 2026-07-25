#!/usr/bin/env bash
# Measure selected log directories without reading contents or displaying paths by default.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
WARN_GIB=1
CRITICAL_GIB=5
SHOW_PATHS=0
TARGETS=()

usage() {
  printf '%s\n' \
    'Usage: log-storage.sh [--warn-gib N] [--critical-gib N] [--show-paths] [DIRECTORY...]' \
    '' \
    'Report allocated size for selected log directories.' \
    'Defaults to /var/log. Log contents are never read; paths are omitted by default.' \
    '' \
    'Options:' \
    '  --warn-gib N      Warning threshold per target (default: 1)' \
    '  --critical-gib N  Critical threshold per target (default: 5)' \
    '  --show-paths      Include selected paths in output' \
    '  -h, --help        Show this help' \
    '  --version         Print the script version'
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
    --warn-gib)
      (($# >= 2)) || { printf 'ERROR: --warn-gib requires a value\n' >&2; exit 2; }
      WARN_GIB="$2"; shift ;;
    --critical-gib)
      (($# >= 2)) || { printf 'ERROR: --critical-gib requires a value\n' >&2; exit 2; }
      CRITICAL_GIB="$2"; shift ;;
    --show-paths) SHOW_PATHS=1 ;;
    -h|--help) usage; exit 0 ;;
    --version) printf '%s\n' "$VERSION"; exit 0 ;;
    --)
      shift
      while (($#)); do TARGETS+=("$1"); shift; done
      break ;;
    -*) printf 'ERROR: unsupported option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    *) TARGETS+=("$1") ;;
  esac
  shift
done

if ! WARN_GIB="$(normalize_uint "$WARN_GIB" 2147483647)" \
  || ! CRITICAL_GIB="$(normalize_uint "$CRITICAL_GIB" 2147483647)" \
  || ((WARN_GIB < 1 || WARN_GIB >= CRITICAL_GIB)); then
  printf 'ERROR: require positive integer thresholds with warning < critical\n' >&2
  exit 2
fi
((${#TARGETS[@]} > 0)) || TARGETS=(/var/log)
for target in "${TARGETS[@]}"; do
  if [[ -L "$target" || ! -d "$target" ]]; then
    printf 'ERROR: every log target must be a non-linked directory\n' >&2
    exit 1
  fi
done

DU_BIN="${DU_BIN:-$(command -v du 2>/dev/null || true)}"
if [[ -z "$DU_BIN" || ! -x "$DU_BIN" ]]; then
  printf 'ERROR: du was not found\n' >&2
  exit 1
fi
warn_bytes=$((WARN_GIB * 1024 * 1024 * 1024))
critical_bytes=$((CRITICAL_GIB * 1024 * 1024 * 1024))
records=()
warning_count=0
critical_count=0
partial_count=0
index=0
for target in "${TARGETS[@]}"; do
  index=$((index + 1))
  if du_output="$("$DU_BIN" -s -B1 -x -- "$target" 2>/dev/null)"; then
    du_status=0
  else
    du_status=$?
  fi
  bytes="${du_output%%[[:space:]]*}"
  if [[ ! "$bytes" =~ ^[0-9]+$ ]]; then
    printf 'ERROR: du returned no usable size measurement\n' >&2
    exit 1
  fi
  row_status='ok'
  if ((bytes >= critical_bytes)); then
    row_status='critical'
    critical_count=$((critical_count + 1))
  elif ((bytes >= warn_bytes)); then
    row_status='warning'
    warning_count=$((warning_count + 1))
  fi
  if ((du_status != 0)); then
    partial_count=$((partial_count + 1))
    case "$row_status" in
      critical) row_status='critical-partial' ;;
      warning) row_status='warning-partial' ;;
      ok) row_status='partial' ;;
    esac
  fi
  row="target=$index bytes=$bytes status=$row_status"
  if ((SHOW_PATHS)); then
    row+=" path=$target"
  fi
  records+=("$row")
done

status='ok'
if ((critical_count > 0)); then
  status='critical'
elif ((warning_count > 0 || partial_count > 0)); then
  status='warning'
fi
collection_complete='yes'
((partial_count == 0)) || collection_complete='no'
printf 'status=%s\ntarget_count=%d\nwarning_count=%d\ncritical_count=%d\npartial_count=%d\ncollection_complete=%s\npaths_omitted=%s\n' \
  "$status" "${#TARGETS[@]}" "$warning_count" "$critical_count" "$partial_count" "$collection_complete" \
  "$([[ $SHOW_PATHS -eq 1 ]] && printf 'no' || printf 'yes')"
printf '%s\n' "${records[@]}"
