#!/usr/bin/env bash
# Report aggregate Docker or Podman container state without names or image metadata.
set -euo pipefail
export LC_ALL=C

VERSION="2.1.0"

usage() {
  printf '%s\n' \
    'Usage: container-health.sh' \
    '' \
    'Report aggregate Docker or Podman container state.' \
    'Container names, images, ports, labels, IDs, and commands are omitted.' \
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

DOCKER_BIN="${DOCKER_BIN:-$(command -v docker 2>/dev/null || true)}"
PODMAN_BIN="${PODMAN_BIN:-$(command -v podman 2>/dev/null || true)}"
engine='none'
engine_bin=''
runtime_cli_present=0
if [[ -n "$DOCKER_BIN" && -x "$DOCKER_BIN" ]]; then
  runtime_cli_present=1
  if "$DOCKER_BIN" info --format '{{.ServerVersion}}' >/dev/null 2>&1; then
    engine='docker'
    engine_bin="$DOCKER_BIN"
  fi
fi
if [[ -z "$engine_bin" && -n "$PODMAN_BIN" && -x "$PODMAN_BIN" ]]; then
  runtime_cli_present=1
  if "$PODMAN_BIN" info --format '{{.Version.Version}}' >/dev/null 2>&1; then
    engine='podman'
    engine_bin="$PODMAN_BIN"
  fi
fi
if [[ -z "$engine_bin" ]]; then
  if ((runtime_cli_present)); then
    printf 'ERROR: installed container runtimes are unavailable or inaccessible\n' >&2
    exit 1
  fi
  printf 'status=unavailable\nengine=none\ncontainer_count=0\nrunning_count=0\nstopped_count=0\nunhealthy_count=0\ncontainer_names_omitted=yes\n'
  exit 0
fi
if ! status_rows="$("$engine_bin" ps -a --format '{{.Status}}' 2>/dev/null)"; then
  printf 'ERROR: container state collection failed\n' >&2
  exit 1
fi

container_count=0
running_count=0
stopped_count=0
unhealthy_count=0
while IFS= read -r row; do
  [[ -n "$row" ]] || continue
  container_count=$((container_count + 1))
  case "$row" in
    Up*|up*|Running*|running*) running_count=$((running_count + 1)) ;;
    *) stopped_count=$((stopped_count + 1)) ;;
  esac
  if [[ "${row,,}" == *unhealthy* ]]; then
    unhealthy_count=$((unhealthy_count + 1))
  fi
done <<<"$status_rows"

status='ok'
((unhealthy_count == 0)) || status='warning'
printf 'status=%s\nengine=%s\ncontainer_count=%d\nrunning_count=%d\nstopped_count=%d\nunhealthy_count=%d\ncontainer_names_omitted=yes\n' \
  "$status" "$engine" "$container_count" "$running_count" "$stopped_count" "$unhealthy_count"
