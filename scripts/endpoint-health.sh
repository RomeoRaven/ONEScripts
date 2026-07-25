#!/usr/bin/env bash
# Probe explicit HTTP(S) endpoints without displaying URLs or response bodies.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
TIMEOUT_SECONDS=8
SLOW_MS=2000
URLS=()

usage() {
  printf '%s\n' \
    'Usage: endpoint-health.sh [--timeout-seconds N] [--slow-ms N] URL...' \
    '' \
    'Report HTTP status and latency for explicit HTTP(S) endpoints.' \
    'URLs, query strings, headers, and response bodies are never displayed.' \
    '' \
    'Options:' \
    '  --timeout-seconds N  Per-endpoint timeout (default: 8)' \
    '  --slow-ms N          Warning latency threshold (default: 2000)' \
    '  -h, --help           Show this help' \
    '  --version            Print the script version'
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
    --timeout-seconds)
      (($# >= 2)) || { printf 'ERROR: --timeout-seconds requires a value\n' >&2; exit 2; }
      TIMEOUT_SECONDS="$2"
      shift
      ;;
    --slow-ms)
      (($# >= 2)) || { printf 'ERROR: --slow-ms requires a value\n' >&2; exit 2; }
      SLOW_MS="$2"
      shift
      ;;
    -h|--help) usage; exit 0 ;;
    --version) printf '%s\n' "$VERSION"; exit 0 ;;
    --)
      shift
      while (($#)); do URLS+=("$1"); shift; done
      break
      ;;
    -*) printf 'ERROR: unsupported option\n' >&2; usage >&2; exit 2 ;;
    *) URLS+=("$1") ;;
  esac
  shift
done

if ! TIMEOUT_SECONDS="$(normalize_uint "$TIMEOUT_SECONDS" 2147483647)" \
  || ! SLOW_MS="$(normalize_uint "$SLOW_MS" 2147483647)" \
  || ((TIMEOUT_SECONDS < 1 || SLOW_MS < 1)); then
  printf 'ERROR: timeout and slow threshold must be positive integers\n' >&2
  exit 2
fi
if ((${#URLS[@]} == 0)); then
  printf 'ERROR: at least one URL is required\n' >&2
  exit 2
fi
for url in "${URLS[@]}"; do
  if [[ "$url" != http://* && "$url" != https://* ]]; then
    printf 'ERROR: only http:// and https:// URLs are accepted\n' >&2
    exit 2
  fi
done

CURL_BIN="${CURL_BIN:-$(command -v curl 2>/dev/null || true)}"
if [[ -z "$CURL_BIN" || ! -x "$CURL_BIN" ]]; then
  printf 'ERROR: curl was not found\n' >&2
  exit 1
fi

records=()
failed_count=0
slow_count=0
index=0
for url in "${URLS[@]}"; do
  index=$((index + 1))
  if raw="$("$CURL_BIN" -q -sS -o /dev/null --max-time "$TIMEOUT_SECONDS" -w '%{http_code} %{time_total}' -- "$url" 2>/dev/null)" \
    && [[ "$raw" =~ ^([0-9]{3})[[:space:]]+([0-9]+([.][0-9]+)?)$ ]]; then
    http_code="${BASH_REMATCH[1]}"
    elapsed="${BASH_REMATCH[2]}"
    latency_ms="$(awk -v value="$elapsed" 'BEGIN { printf "%d", value * 1000 }')"
  else
    http_code=000
    latency_ms=0
  fi
  if ((10#$http_code < 200 || 10#$http_code >= 400)); then
    failed_count=$((failed_count + 1))
  fi
  if ((latency_ms >= SLOW_MS)); then
    slow_count=$((slow_count + 1))
  fi
  records+=("endpoint=$index http_code=$http_code latency_ms=$latency_ms")
done

status='ok'
if ((failed_count > 0)); then
  status='critical'
elif ((slow_count > 0)); then
  status='warning'
fi
printf 'status=%s\nendpoint_count=%d\nfailed_count=%d\nslow_count=%d\nurls_omitted=yes\n' \
  "$status" "${#URLS[@]}" "$failed_count" "$slow_count"
printf '%s\n' "${records[@]}"
