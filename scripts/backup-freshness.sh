#!/usr/bin/env bash
# Report freshness of explicitly selected backup files or directories.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
MAX_HOURS=24
SHOW_PATHS=0
SHOW_NAMES=0
TARGETS=()

usage() {
  printf '%s\n' \
    'Usage: backup-freshness.sh [--max-hours N] [--show-names] [--show-paths] FILE_OR_DIRECTORY...' \
    '' \
    'Find the newest regular file among explicit files and immediate directory entries.' \
    'Directories are not searched recursively. Artifact names and paths are omitted by default.' \
    '' \
    'Options:' \
    '  --max-hours N  Maximum acceptable age (default: 24)' \
    '  --show-names   Include the latest basename in output' \
    '  --show-paths   Include the latest full path and basename in output' \
    '  -h, --help     Show this help' \
    '  --version      Print the script version'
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
    --max-hours)
      (($# >= 2)) || { printf 'ERROR: --max-hours requires a value\n' >&2; exit 2; }
      MAX_HOURS="$2"
      shift
      ;;
    --show-names) SHOW_NAMES=1 ;;
    --show-paths) SHOW_PATHS=1; SHOW_NAMES=1 ;;
    -h|--help) usage; exit 0 ;;
    --version) printf '%s\n' "$VERSION"; exit 0 ;;
    --)
      shift
      while (($#)); do TARGETS+=("$1"); shift; done
      break
      ;;
    -*) printf 'ERROR: unsupported option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    *) TARGETS+=("$1") ;;
  esac
  shift
done

if ! MAX_HOURS="$(normalize_uint "$MAX_HOURS" 2147483647)" || ((MAX_HOURS < 1)); then
  printf 'ERROR: --max-hours must be a positive integer\n' >&2
  exit 2
fi
if ((${#TARGETS[@]} == 0)); then
  printf 'ERROR: at least one backup file or directory is required\n' >&2
  exit 2
fi

FIND_BIN="${FIND_BIN:-$(command -v find 2>/dev/null || true)}"
if [[ -z "$FIND_BIN" || ! -x "$FIND_BIN" ]]; then
  printf 'ERROR: find was not found\n' >&2
  exit 1
fi
DISCOVERY_FILE=''
cleanup() {
  [[ -z "$DISCOVERY_FILE" ]] || rm -f -- "$DISCOVERY_FILE"
}
trap cleanup EXIT

candidates=()
for target in "${TARGETS[@]}"; do
  [[ "$target" == -* ]] && target="./$target"
  if [[ -L "$target" ]]; then
    printf 'ERROR: linked backup targets are not accepted\n' >&2
    exit 1
  elif [[ -f "$target" ]]; then
    candidates+=("$target")
  elif [[ -d "$target" ]]; then
    if [[ -z "$DISCOVERY_FILE" ]]; then
      old_umask="$(umask)"
      umask 077
      if ! DISCOVERY_FILE="$(mktemp)"; then
        umask "$old_umask"
        printf 'ERROR: backup discovery workspace could not be created\n' >&2
        exit 1
      fi
      umask "$old_umask"
    fi
    if ! "$FIND_BIN" -P "$target" -mindepth 1 -maxdepth 1 -type f -print0 >"$DISCOVERY_FILE" 2>/dev/null; then
      printf 'ERROR: backup directory could not be enumerated\n' >&2
      exit 1
    fi
    while IFS= read -r -d '' file; do
      candidates+=("$file")
    done <"$DISCOVERY_FILE"
  else
    printf 'ERROR: backup target is not a regular file or directory\n' >&2
    exit 1
  fi
done

candidate_count="${#candidates[@]}"
if ((candidate_count == 0)); then
  printf 'status=missing\ncandidate_count=0\nlatest_name=none\nage_hours=-1\nnames_omitted=yes\npaths_omitted=yes\n'
  exit 0
fi

latest=''
latest_mtime=-1
for file in "${candidates[@]}"; do
  if ! mtime="$(stat -c %Y -- "$file" 2>/dev/null)" || [[ ! "$mtime" =~ ^[0-9]+$ ]]; then
    printf 'ERROR: backup candidate metadata could not be read\n' >&2
    exit 1
  fi
  if ((mtime > latest_mtime)); then
    latest_mtime="$mtime"
    latest="$file"
  fi
done

now="$(date +%s)"
age_seconds=$((now - latest_mtime))
((age_seconds >= 0)) || age_seconds=0
age_hours=$((age_seconds / 3600))
status='ok'
((age_seconds <= MAX_HOURS * 3600)) || status='stale'

latest_name='omitted'
names_omitted='yes'
if ((SHOW_NAMES)); then
  latest_name="$(basename -- "$latest")"
  names_omitted='no'
fi
printf 'status=%s\ncandidate_count=%d\nlatest_name=%s\nage_hours=%d\nnames_omitted=%s\n' \
  "$status" "$candidate_count" "$latest_name" "$age_hours" "$names_omitted"
if ((SHOW_PATHS)); then
  printf 'paths_omitted=no\nlatest_path=%s\n' "$latest"
else
  printf 'paths_omitted=yes\n'
fi
