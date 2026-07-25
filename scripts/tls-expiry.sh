#!/usr/bin/env bash
# Check TLS verification and certificate expiry without displaying target names.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
WARN_DAYS=21
CRITICAL_DAYS=7
TIMEOUT_SECONDS=8
TARGETS=()

usage() {
  printf '%s\n' \
    'Usage: tls-expiry.sh [--warn-days N] [--critical-days N] [--timeout-seconds N] HOST[:PORT]...' \
    '' \
    'Verify TLS connections and report certificate lifetime by input index.' \
    'Hostnames, certificate subjects, issuers, and addresses are omitted.' \
    'Bracket IPv6 literals, for example [::1]:443.' \
    '' \
    'Options:' \
    '  --warn-days N         Warning at or below N days (default: 21)' \
    '  --critical-days N     Critical at or below N days (default: 7)' \
    '  --timeout-seconds N   Per-target timeout (default: 8)' \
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
    --warn-days)
      (($# >= 2)) || { printf 'ERROR: --warn-days requires a value\n' >&2; exit 2; }
      WARN_DAYS="$2"; shift ;;
    --critical-days)
      (($# >= 2)) || { printf 'ERROR: --critical-days requires a value\n' >&2; exit 2; }
      CRITICAL_DAYS="$2"; shift ;;
    --timeout-seconds)
      (($# >= 2)) || { printf 'ERROR: --timeout-seconds requires a value\n' >&2; exit 2; }
      TIMEOUT_SECONDS="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    --version) printf '%s\n' "$VERSION"; exit 0 ;;
    --)
      shift
      while (($#)); do TARGETS+=("$1"); shift; done
      break ;;
    -*) printf 'ERROR: unsupported option\n' >&2; usage >&2; exit 2 ;;
    *) TARGETS+=("$1") ;;
  esac
  shift
done

if ! WARN_DAYS="$(normalize_uint "$WARN_DAYS" 2147483647)" \
  || ! CRITICAL_DAYS="$(normalize_uint "$CRITICAL_DAYS" 2147483647)" \
  || ! TIMEOUT_SECONDS="$(normalize_uint "$TIMEOUT_SECONDS" 2147483647)"; then
  printf 'ERROR: thresholds and timeout must be integers\n' >&2
  exit 2
fi
if ((WARN_DAYS <= CRITICAL_DAYS || TIMEOUT_SECONDS < 1)); then
  printf 'ERROR: require 0 <= critical days < warning days and a positive timeout\n' >&2
  exit 2
fi
if ((${#TARGETS[@]} == 0)); then
  printf 'ERROR: at least one TLS target is required\n' >&2
  exit 2
fi

OPENSSL_BIN="${OPENSSL_BIN:-$(command -v openssl 2>/dev/null || true)}"
TIMEOUT_BIN="${TIMEOUT_BIN:-$(command -v timeout 2>/dev/null || true)}"
if [[ -z "$OPENSSL_BIN" || ! -x "$OPENSSL_BIN" || -z "$TIMEOUT_BIN" || ! -x "$TIMEOUT_BIN" ]]; then
  printf 'ERROR: openssl and timeout are required\n' >&2
  exit 1
fi

now="${NOW_EPOCH:-$(date +%s)}"
[[ "$now" =~ ^[0-9]+$ ]] || { printf 'ERROR: current time is unavailable\n' >&2; exit 1; }
records=()
verified_count=0
warning_count=0
critical_count=0
index=0
for target in "${TARGETS[@]}"; do
  index=$((index + 1))
  host=''
  port=443
  connect_target=''
  if [[ "$target" =~ ^\[([0-9A-Fa-f:]+)\](:([0-9]+))?$ ]]; then
    host="${BASH_REMATCH[1]}"
    [[ -z "${BASH_REMATCH[3]:-}" ]] || port="${BASH_REMATCH[3]}"
    connect_target="[$host]:$port"
  elif [[ "$target" == *:* ]]; then
    host="${target%:*}"
    port="${target##*:}"
    if [[ "$host" == *:* ]]; then
      printf 'ERROR: invalid TLS target syntax\n' >&2
      exit 2
    fi
    connect_target="$host:$port"
  else
    host="$target"
    connect_target="$host:$port"
  fi
  if [[ -z "$host" ]] || ! port="$(normalize_uint "$port" 65535)" || ((port < 1)); then
    printf 'ERROR: invalid TLS target syntax\n' >&2
    exit 2
  fi
  if [[ "$host" == *:* ]]; then
    connect_target="[$host]:$port"
  else
    connect_target="$host:$port"
  fi

  verified='no'
  openssl_args=(s_client -connect "$connect_target")
  if [[ "$host" == *:* || "$host" =~ ^([0-9]{1,3}[.]){3}[0-9]{1,3}$ ]]; then
    openssl_args+=(-verify_ip "$host")
  else
    openssl_args+=(-servername "$host" -verify_hostname "$host")
  fi
  openssl_args+=(-verify_return_error)
  if cert_output="$("$TIMEOUT_BIN" "$TIMEOUT_SECONDS" "$OPENSSL_BIN" "${openssl_args[@]}" </dev/null 2>/dev/null)"; then
    verified='yes'
    verified_count=$((verified_count + 1))
  fi
  end_line="$(printf '%s\n' "$cert_output" | "$OPENSSL_BIN" x509 -noout -enddate 2>/dev/null || true)"
  end_date="${end_line#notAfter=}"
  expires=0
  if [[ "$end_line" == notAfter=* ]]; then
    expires="$(date -d "$end_date" +%s 2>/dev/null || printf '0')"
  fi
  days_remaining=-1
  row_status='critical'
  if ((expires > 0)); then
    days_remaining=$(((expires - now) / 86400))
    if [[ "$verified" != 'yes' ]] || ((days_remaining <= CRITICAL_DAYS)); then
      row_status='critical'
    elif ((days_remaining <= WARN_DAYS)); then
      row_status='warning'
    else
      row_status='ok'
    fi
  fi
  case "$row_status" in
    critical) critical_count=$((critical_count + 1)) ;;
    warning) warning_count=$((warning_count + 1)) ;;
  esac
  records+=("target=$index days_remaining=$days_remaining verified=$verified status=$row_status")
done

status='ok'
if ((critical_count > 0)); then
  status='critical'
elif ((warning_count > 0)); then
  status='warning'
fi
printf 'status=%s\ntarget_count=%d\nverified_count=%d\nwarning_count=%d\ncritical_count=%d\ntarget_names_omitted=yes\n' \
  "$status" "${#TARGETS[@]}" "$verified_count" "$warning_count" "$critical_count"
printf '%s\n' "${records[@]}"
