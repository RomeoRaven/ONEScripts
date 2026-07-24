#!/usr/bin/env bash
# Read-only cPanel VPS follow-up: failed systemd units, Exim queue health,
# and bind scope for selected listeners. Does not expose message contents or IPs.
set -u
set -o pipefail
export LC_ALL=C

VERSION="2.0.0"

usage() {
  printf '%s\n' \
    'Usage: cpanel-followup-triage.sh' \
    '' \
    'Report failed systemd units, privacy-safe Exim queue counts, and' \
    'bind scope for selected sensitive listeners on a cPanel VPS.' \
    '' \
    'Options:' \
    '  -h, --help Show this help' \
    '  --version  Print the script version'
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --version) printf '%s\n' "$VERSION"; exit 0 ;;
  '') ;;
  *) printf 'ERROR: this script accepts no arguments\n' >&2; usage >&2; exit 2 ;;
esac

section() { printf '\n===== %s =====\n' "$1"; }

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

safe_count() {
  local output count
  if output="$("$@" 2>/dev/null)" && count="$(numeric_count "$output")"; then
    printf '%s\n' "$count"
  else
    printf 'unavailable\n'
  fi
}

redact() {
  sed -E \
    -e 's#\.(service|socket|target|timer|mount|path|slice|scope)([[:space:]:,;=/]|$)#<UNIT_\1>\2#g' \
    -e 's/[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}/<UUID>/g' \
    -e 's#(^|[^[:xdigit:]])[[:xdigit:]]{32}([^[:xdigit:]]|$)#\1<MACHINE_ID>\2#g' \
    -e 's#([Ss][Ee][Rr][Ii][Aa][Ll][[:space:]]+[Ii][Ss][[:space:]]+)[[:alnum:]._-]+#\1<SERIAL>#g' \
    -e 's#([Ss][Ee][Rr][Ii][Aa][Ll]([[:space:]_-]+[Nn][Uu][Mm][Bb][Ee][Rr])?[[:space:]]*[:=@/_-][[:space:]]*)[[:alnum:]._-]+#\1<SERIAL>#g' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})\.([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})\.([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's/([0-9]{1,3}\.){3}[0-9]{1,3}/<IPv4>/g' \
    -e 's/\[[0-9A-Fa-f:]+\]/[<IPv6>]/g' \
    -e 's#(^|[^[:xdigit:]:])(([[:xdigit:]]{0,4}:){1,7}:[[:xdigit:]]{0,4})([^[:xdigit:]:]|$)#\1<IPv6>\4#g' \
    -e 's#(^|[^[:xdigit:]:])(([[:xdigit:]]{1,4}:){4,7}[[:xdigit:]]{1,4})([^[:xdigit:]:]|$)#\1<IPv6>\4#g' \
    -e 's/<UNIT_([[:alpha:]]+)>/.\1/g'
}

section "FAILED SYSTEMD UNITS"
if command -v systemctl >/dev/null 2>&1; then
  if failed_units="$(systemctl --failed --no-legend --no-pager 2>/dev/null)"; then
    printf '%s\n' "$failed_units" | awk '{print $1, $2, $3, $4}' | redact
  else
    printf 'systemd_failed_units=unavailable\n'
  fi
else
  printf 'systemctl=missing\n'
fi

section "EXIM QUEUE HEALTH"
EXIM="$(command -v exim 2>/dev/null || true)"
[[ -z "$EXIM" && -x /usr/sbin/exim ]] && EXIM=/usr/sbin/exim
EXIQGREP="$(command -v exiqgrep 2>/dev/null || true)"
[[ -z "$EXIQGREP" && -x /usr/sbin/exiqgrep ]] && EXIQGREP=/usr/sbin/exiqgrep
if [[ -n "$EXIM" ]]; then
  printf 'total=%s\n' "$(safe_count "$EXIM" -bpc)"
else
  printf 'exim=missing\n'
fi
if [[ -n "$EXIQGREP" ]]; then
  printf 'frozen=%s\n' "$(safe_count "$EXIQGREP" -z -c)"
  printf 'older_than_1_hour=%s\n' "$(safe_count "$EXIQGREP" -o 3600 -c)"
  printf 'older_than_24_hours=%s\n' "$(safe_count "$EXIQGREP" -o 86400 -c)"
else
  printf 'exiqgrep=missing\n'
fi

section "SENSITIVE LISTENER SCOPE"
if command -v ss >/dev/null 2>&1; then
  if listener_output="$(ss -H -lntup 2>/dev/null | awk '
    $5 ~ /:(111|3306|11234|27217|579)$/ {
      address=$5
      port=address
      sub(/^.*:/, "", port)
      scope="specific-address"
      if (address ~ /^\*:/ || address ~ /^0\.0\.0\.0:/ || address ~ /^\[::\]:/) {
        scope="all-interfaces"
      } else if (address ~ /^127\.0\.0\.1:/ || address ~ /^\[::1\]:/) {
        scope="loopback"
      }
      print $1, "port=" port, "scope=" scope
    }
  ' | sort -u)"; then
    if [[ -n "$listener_output" ]]; then
      printf '%s\n' "$listener_output"
    else
      printf 'listeners=none_selected\n'
    fi
  else
    printf 'listeners=unavailable\n'
  fi
else
  printf 'ss=missing\n'
fi

section "END"
printf 'followup_status=complete\n'
