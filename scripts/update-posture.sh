#!/usr/bin/env bash
# Report cached package-update and reboot posture without refreshing package metadata.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"
REBOOT_REQUIRED_FILE="${REBOOT_REQUIRED_FILE:-/var/run/reboot-required}"

usage() {
  printf '%s\n' \
    'Usage: update-posture.sh' \
    '' \
    'Count updates visible in the existing package-manager cache.' \
    'This script never refreshes metadata, installs packages, or reboots.' \
    'Package names are omitted.' \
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
if (($# > 1)); then
  printf 'ERROR: this script accepts no positional arguments\n' >&2
  exit 2
fi

manager='none'
updates_total=0
updates_security=0
updates_deferred=0
APT_GET_BIN="${APT_GET_BIN:-$(command -v apt-get 2>/dev/null || true)}"
DNF_BIN="${DNF_BIN:-$(command -v dnf 2>/dev/null || true)}"
if [[ -n "$APT_GET_BIN" && -x "$APT_GET_BIN" ]]; then
  manager='apt'
  if ! raw="$("$APT_GET_BIN" -s upgrade 2>/dev/null)"; then
    printf 'ERROR: apt update simulation failed\n' >&2
    exit 1
  fi
  installable_count="$(awk '/^Inst /{count++} END{print count+0}' <<<"$raw")"
  updates_deferred="$(awk '
    {
      for (i = 2; i < NF; i++) {
        if ($i == "not" && $(i + 1) ~ /^upgraded[.]?$/ && $(i - 1) ~ /^[0-9]+$/) {
          print $(i - 1)
          found = 1
          exit
        }
      }
    }
    END { if (!found) print 0 }
  ' <<<"$raw")"
  updates_total=$((installable_count + updates_deferred))
  updates_security="$(awk 'BEGIN{IGNORECASE=1} /^Inst / && /security/{count++} END{print count+0}' <<<"$raw")"
elif [[ -n "$DNF_BIN" && -x "$DNF_BIN" ]]; then
  manager='dnf'
  if raw="$("$DNF_BIN" --cacheonly check-update -q 2>/dev/null)"; then
    dnf_status=0
  else
    dnf_status=$?
  fi
  if ((dnf_status != 0 && dnf_status != 100)); then
    printf 'ERROR: DNF update inspection failed\n' >&2
    exit 1
  fi
  updates_total="$(awk 'NF >= 3 && $1 !~ /^(Last|Obsoleting|Security:)/ {count++} END{print count+0}' <<<"$raw")"
  if security_raw="$("$DNF_BIN" --cacheonly updateinfo list security -q 2>/dev/null)"; then
    updates_security="$(awk 'NF >= 3 {count++} END{print count+0}' <<<"$security_raw")"
  else
    printf 'ERROR: DNF security-update inspection failed\n' >&2
    exit 1
  fi
else
  printf 'ERROR: no supported package manager was found\n' >&2
  exit 1
fi

reboot_required='no'
[[ -f "$REBOOT_REQUIRED_FILE" ]] && reboot_required='yes'
status='ok'
if ((updates_total > 0 || updates_security > 0)) || [[ "$reboot_required" == 'yes' ]]; then
  status='warning'
fi

printf 'status=%s\nmanager=%s\nupdates_total=%d\nupdates_security=%d\nupdates_deferred=%d\nreboot_required=%s\n' \
  "$status" "$manager" "$updates_total" "$updates_security" "$updates_deferred" "$reboot_required"
