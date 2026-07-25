#!/usr/bin/env bash
# Classify listening sockets by bind scope without displaying network addresses.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"

usage() {
  printf '%s\n' \
    'Usage: listener-exposure.sh' \
    '' \
    'List listening protocol/port pairs and classify their bind scope.' \
    'Literal addresses, process names, and command lines are omitted.' \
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

SS_BIN="${SS_BIN:-$(command -v ss 2>/dev/null || true)}"
if [[ -z "$SS_BIN" || ! -x "$SS_BIN" ]]; then
  printf 'ERROR: ss was not found\n' >&2
  exit 1
fi
if ! raw="$("$SS_BIN" -H -lntu 2>/dev/null)"; then
  printf 'ERROR: listener collection failed\n' >&2
  exit 1
fi

records=()
listener_count=0
loopback_count=0
all_interfaces_count=0
specific_address_count=0
while read -r protocol _state _recv_q _send_q local_address _peer_address _remainder; do
  [[ -n "${local_address:-}" ]] || continue
  port="${local_address##*:}"
  [[ "$port" =~ ^[0-9]+$ ]] || continue
  scope='specific-address'
  if [[ "$local_address" == 127.*:* || "$local_address" == '[::1]:'* ]]; then
    scope='loopback'
    loopback_count=$((loopback_count + 1))
  elif [[ "$local_address" == 0.0.0.0:* || "$local_address" == '*:'* || "$local_address" == '[::]:'* ]]; then
    scope='all-interfaces'
    all_interfaces_count=$((all_interfaces_count + 1))
  else
    specific_address_count=$((specific_address_count + 1))
  fi
  listener_count=$((listener_count + 1))
  records+=("protocol=$protocol port=$port scope=$scope")
done <<<"$raw"

status='ok'
((all_interfaces_count == 0)) || status='review'
printf 'status=%s\nlistener_count=%d\nloopback_count=%d\nall_interfaces_count=%d\nspecific_address_count=%d\n' \
  "$status" "$listener_count" "$loopback_count" "$all_interfaces_count" "$specific_address_count"
if ((${#records[@]} > 0)); then
  printf '%s\n' "${records[@]}"
fi
