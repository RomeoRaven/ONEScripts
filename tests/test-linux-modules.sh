#!/usr/bin/env bash
set -uo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
PASS=0
FAIL=0
trap 'rm -rf -- "$TMP"' EXIT

pass() {
  printf 'PASS: %s\n' "$1"
  PASS=$((PASS + 1))
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  FAIL=$((FAIL + 1))
}

assert_contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    pass "$name"
  else
    fail "$name (missing '$needle')"
  fi
}

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    pass "$name"
  else
    fail "$name (expected '$expected', got '$actual')"
  fi
}

assert_not_contains() {
  local name="$1" haystack="$2" needle="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    pass "$name"
  else
    fail "$name (unexpected '$needle')"
  fi
}

mkdir -p "$TMP/filesystem bin"
cat >"$TMP/filesystem bin/df" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *'-P'* && "$*" == *'--output='* ]]; then
  printf 'df: options -P and --output are mutually exclusive\n' >&2
  exit 1
fi
cat <<'OUT'
Mounted on Use% IUse%
/ 91% 40%
/data 50% 96%
OUT
if [[ " $* " != *' -l '* ]]; then
  printf '/remote-share 99%% 99%%\n'
fi
EOF
chmod 700 "$TMP/filesystem bin/df"
if filesystem_output="$(DF_BIN="$TMP/filesystem bin/df" "$ROOT/scripts/filesystem-health.sh" --warn-percent 85 --critical-percent 95 2>&1)"; then
  filesystem_status=0
else
  filesystem_status=$?
fi
assert_eq "filesystem health completes" "0" "$filesystem_status"
assert_contains "filesystem health reports critical aggregate status" "$filesystem_output" 'status=critical'
assert_contains "filesystem health counts filesystems" "$filesystem_output" 'filesystem_count=2'
assert_contains "filesystem health reports capacity warning without device names" "$filesystem_output" 'target=1 used_percent=91 inode_percent=40 status=warning'
assert_contains "filesystem health reports inode critical pressure" "$filesystem_output" 'target=2 used_percent=50 inode_percent=96 status=critical'
assert_contains "filesystem health declares mount names omitted" "$filesystem_output" 'mounts_omitted=yes'
assert_not_contains "filesystem health omits mount names by default" "$filesystem_output" 'mount=/data'
if filesystem_named_output="$(DF_BIN="$TMP/filesystem bin/df" "$ROOT/scripts/filesystem-health.sh" --show-mounts 2>&1)"; then
  filesystem_named_status=0
else
  filesystem_named_status=$?
fi
assert_eq "filesystem health supports explicit mount-name output" "0" "$filesystem_named_status"
assert_contains "filesystem health shows requested mount names" "$filesystem_named_output" 'mount=/data used_percent=50 inode_percent=96 status=critical'
assert_contains "filesystem health declares mount names visible" "$filesystem_named_output" 'mounts_omitted=no'
assert_not_contains "filesystem health excludes remote filesystems" "$filesystem_named_output" 'remote-share'

cat >"$TMP/filesystem bin/df-decimal" <<'EOF'
#!/usr/bin/env bash
printf 'Mounted on Use%% IUse%%\n/data 9%% 1%%\n'
EOF
chmod 700 "$TMP/filesystem bin/df-decimal"
if filesystem_decimal_output="$(DF_BIN="$TMP/filesystem bin/df-decimal" "$ROOT/scripts/filesystem-health.sh" --warn-percent 08 --critical-percent 010 2>&1)"; then
  filesystem_decimal_status=0
else
  filesystem_decimal_status=$?
fi
assert_eq "filesystem health accepts leading-zero decimal thresholds" "0" "$filesystem_decimal_status"
assert_contains "filesystem health treats 010 as decimal ten" "$filesystem_decimal_output" 'target=1 used_percent=9 inode_percent=1 status=warning'
if filesystem_huge_output="$(DF_BIN="$TMP/filesystem bin/df" "$ROOT/scripts/filesystem-health.sh" --warn-percent 85 --critical-percent 18446744073709551711 2>&1)"; then
  filesystem_huge_status=0
else
  filesystem_huge_status=$?
fi
assert_eq "filesystem health rejects oversized thresholds as usage errors" "2" "$filesystem_huge_status"
assert_not_contains "filesystem health suppresses arithmetic diagnostics" "$filesystem_huge_output" 'value too great for base'

mkdir -p "$TMP/proc/pressure"
cat >"$TMP/proc/meminfo" <<'EOF'
MemTotal:       100000 kB
MemAvailable:     5000 kB
SwapTotal:      100000 kB
SwapFree:        90000 kB
EOF
printf '%s\n' '1.50 0.80 0.25 1/100 123' >"$TMP/proc/loadavg"
printf '%s\n' 'some avg10=2.50 avg60=1.00 avg300=0.50 total=100' >"$TMP/proc/pressure/memory"
if memory_output="$(PROC_ROOT="$TMP/proc" CPU_COUNT=2 "$ROOT/scripts/memory-pressure.sh" 2>&1)"; then
  memory_status=0
else
  memory_status=$?
fi
assert_eq "memory pressure completes" "0" "$memory_status"
assert_contains "memory pressure reports critical aggregate status" "$memory_output" 'status=critical'
assert_contains "memory pressure calculates available-memory usage" "$memory_output" 'memory_used_percent=95'
assert_contains "memory pressure calculates swap usage" "$memory_output" 'swap_used_percent=10'
assert_contains "memory pressure normalizes load by core" "$memory_output" 'load1=1.50 cores=2 load_per_core=0.75'
assert_contains "memory pressure reports PSI when available" "$memory_output" 'memory_psi_some_avg10=2.50'
if memory_decimal_output="$(PROC_ROOT="$TMP/proc" CPU_COUNT=2 "$ROOT/scripts/memory-pressure.sh" --warn-percent 085 --critical-percent 095 2>&1)"; then
  memory_decimal_status=0
else
  memory_decimal_status=$?
fi
assert_eq "memory pressure accepts leading-zero decimal thresholds" "0" "$memory_decimal_status"
assert_contains "memory pressure preserves decimal threshold behavior" "$memory_decimal_output" 'status=critical'
if memory_huge_output="$(PROC_ROOT="$TMP/proc" "$ROOT/scripts/memory-pressure.sh" --warn-percent 85 --critical-percent 18446744073709551711 2>&1)"; then
  memory_huge_status=0
else
  memory_huge_status=$?
fi
assert_eq "memory pressure rejects oversized thresholds as usage errors" "2" "$memory_huge_status"
assert_not_contains "memory pressure suppresses arithmetic diagnostics" "$memory_huge_output" 'value too great for base'

mkdir -p "$TMP/service bin"
cat >"$TMP/service bin/systemctl" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == 'is-system-running' ]]; then
  printf 'degraded\n'
  exit 1
fi
if [[ "${1:-}" == '--failed' ]]; then
  printf '%s\n' \
    'private-app.service loaded failed failed Private application' \
    'backup-job.timer loaded failed failed Backup job'
  exit 0
fi
exit 2
EOF
chmod 700 "$TMP/service bin/systemctl"
if service_output="$(SYSTEMCTL_BIN="$TMP/service bin/systemctl" "$ROOT/scripts/service-health.sh" 2>&1)"; then
  service_status=0
else
  service_status=$?
fi
assert_eq "service health completes for a degraded system" "0" "$service_status"
assert_contains "service health reports aggregate warning" "$service_output" 'status=warning'
assert_contains "service health reports systemd state" "$service_output" 'system_state=degraded'
assert_contains "service health counts failed units" "$service_output" 'failed_count=2'
assert_contains "service health declares private names omitted" "$service_output" 'unit_names_omitted=yes'
assert_not_contains "service health omits unit names by default" "$service_output" 'private-app.service'

cat >"$TMP/service bin/systemctl-starting" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == 'is-system-running' ]]; then
  printf 'starting\n'
  exit 1
fi
if [[ "${1:-}" == '--failed' ]]; then
  exit 0
fi
exit 2
EOF
chmod 700 "$TMP/service bin/systemctl-starting"
if service_starting_output="$(SYSTEMCTL_BIN="$TMP/service bin/systemctl-starting" "$ROOT/scripts/service-health.sh" 2>&1)"; then
  service_starting_status=0
else
  service_starting_status=$?
fi
assert_eq "service health collects transitional systemd state" "0" "$service_starting_status"
assert_contains "service health warns while systemd is not fully running" "$service_starting_output" 'status=warning'
assert_contains "service health reports transitional state" "$service_starting_output" 'system_state=starting'

mkdir -p "$TMP/listener bin"
cat >"$TMP/listener bin/ss" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' \
  'tcp LISTEN 0 4096 127.0.0.1:5432 0.0.0.0:*' \
  'tcp LISTEN 0 4096 0.0.0.0:443 0.0.0.0:*' \
  'tcp LISTEN 0 4096 [::]:22 [::]:*' \
  'udp UNCONN 0 0 192.168.1.5:53 0.0.0.0:*'
EOF
chmod 700 "$TMP/listener bin/ss"
if listener_output="$(SS_BIN="$TMP/listener bin/ss" "$ROOT/scripts/listener-exposure.sh" 2>&1)"; then
  listener_status=0
else
  listener_status=$?
fi
assert_eq "listener exposure completes" "0" "$listener_status"
assert_contains "listener exposure counts listeners" "$listener_output" 'listener_count=4'
assert_contains "listener exposure counts loopback scope" "$listener_output" 'loopback_count=1'
assert_contains "listener exposure counts all-interface scope" "$listener_output" 'all_interfaces_count=2'
assert_contains "listener exposure reports port and scope" "$listener_output" 'protocol=tcp port=443 scope=all-interfaces'
assert_contains "listener exposure reports specific-address scope" "$listener_output" 'protocol=udp port=53 scope=specific-address'
assert_not_contains "listener exposure omits literal addresses" "$listener_output" '192.168.1.5'

mkdir -p "$TMP/update bin"
cat >"$TMP/update bin/apt-get" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == '-s upgrade' ]] || exit 2
printf '%s\n' \
  'Inst openssl [1.0] (1.1 Ubuntu:security [amd64])' \
  'Inst bash [5.0] (5.1 Ubuntu:updates [amd64])' \
  'Inst curl [7.0] (7.1 Ubuntu:updates [amd64])'
EOF
chmod 700 "$TMP/update bin/apt-get"
printf 'reboot required\n' >"$TMP/reboot-required"
if update_output="$(APT_GET_BIN="$TMP/update bin/apt-get" REBOOT_REQUIRED_FILE="$TMP/reboot-required" "$ROOT/scripts/update-posture.sh" 2>&1)"; then
  update_status=0
else
  update_status=$?
fi
assert_eq "update posture completes" "0" "$update_status"
assert_contains "update posture detects apt" "$update_output" 'manager=apt'
assert_contains "update posture counts cached updates" "$update_output" 'updates_total=3'
assert_contains "update posture counts cached security updates" "$update_output" 'updates_security=1'
assert_contains "update posture reports reboot marker" "$update_output" 'reboot_required=yes'
assert_contains "update posture reports warning state" "$update_output" 'status=warning'
assert_not_contains "update posture omits package names" "$update_output" 'openssl'

cat >"$TMP/update bin/apt-get-deferred" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == '-s upgrade' ]] || exit 2
printf '%s\n' \
  'The following packages have been kept back:' \
  '  linux-generic openssl' \
  '0 upgraded, 0 newly installed, 0 to remove and 2 not upgraded.'
EOF
chmod 700 "$TMP/update bin/apt-get-deferred"
if deferred_update_output="$(APT_GET_BIN="$TMP/update bin/apt-get-deferred" REBOOT_REQUIRED_FILE="$TMP/no-reboot" "$ROOT/scripts/update-posture.sh" 2>&1)"; then
  deferred_update_status=0
else
  deferred_update_status=$?
fi
assert_eq "update posture collects deferred APT updates" "0" "$deferred_update_status"
assert_contains "update posture counts deferred APT updates in total" "$deferred_update_output" 'updates_total=2'
assert_contains "update posture reports deferred APT count" "$deferred_update_output" 'updates_deferred=2'
assert_contains "update posture warns for deferred APT updates" "$deferred_update_output" 'status=warning'
assert_not_contains "update posture omits deferred APT package names" "$deferred_update_output" 'linux-generic'

cat >"$TMP/update bin/dnf" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  '--cacheonly check-update -q')
    printf '%s\n' \
      'kernel.x86_64 6.1 updates' \
      'openssl.x86_64 3.0 updates'
    exit 100
    ;;
  '--cacheonly updateinfo list security -q')
    printf '%s\n' 'FEDORA-2026-0001 Important/Sec. openssl.x86_64'
    exit 0
    ;;
  *) exit 2 ;;
esac
EOF
chmod 700 "$TMP/update bin/dnf"
if dnf_update_output="$(APT_GET_BIN=/not-present DNF_BIN="$TMP/update bin/dnf" REBOOT_REQUIRED_FILE="$TMP/no-reboot" "$ROOT/scripts/update-posture.sh" 2>&1)"; then
  dnf_update_status=0
else
  dnf_update_status=$?
fi
assert_eq "update posture supports DNF cache inspection" "0" "$dnf_update_status"
assert_contains "update posture detects DNF" "$dnf_update_output" 'manager=dnf'
assert_contains "update posture counts DNF updates" "$dnf_update_output" 'updates_total=2'
assert_contains "update posture counts DNF security updates" "$dnf_update_output" 'updates_security=1'
assert_not_contains "update posture omits DNF package names" "$dnf_update_output" 'openssl'

mkdir -p "$TMP/backups"
printf 'old\n' >"$TMP/backups/old.tar.gz"
printf 'new\n' >"$TMP/backups/new.tar.gz"
touch -d '30 hours ago' "$TMP/backups/old.tar.gz"
touch -d '2 hours ago' "$TMP/backups/new.tar.gz"
if backup_output="$("$ROOT/scripts/backup-freshness.sh" --max-hours 24 "$TMP/backups" 2>&1)"; then
  backup_status=0
else
  backup_status=$?
fi
assert_eq "backup freshness completes" "0" "$backup_status"
assert_contains "backup freshness reports fresh status" "$backup_output" 'status=ok'
assert_contains "backup freshness counts candidate files" "$backup_output" 'candidate_count=2'
assert_contains "backup freshness omits latest name by default" "$backup_output" 'latest_name=omitted'
assert_contains "backup freshness reports latest age" "$backup_output" 'age_hours=2'
assert_contains "backup freshness declares paths omitted" "$backup_output" 'paths_omitted=yes'
assert_contains "backup freshness declares names omitted" "$backup_output" 'names_omitted=yes'
assert_not_contains "backup freshness omits target directory" "$backup_output" "$TMP/backups"
assert_not_contains "backup freshness omits artifact names by default" "$backup_output" 'new.tar.gz'
if backup_named_output="$("$ROOT/scripts/backup-freshness.sh" --max-hours 24 --show-names "$TMP/backups" 2>&1)"; then
  backup_named_status=0
else
  backup_named_status=$?
fi
assert_eq "backup freshness supports explicit artifact-name output" "0" "$backup_named_status"
assert_contains "backup freshness shows requested artifact name" "$backup_named_output" 'latest_name=new.tar.gz'
assert_contains "backup freshness declares names visible" "$backup_named_output" 'names_omitted=no'

mkdir -p "$TMP/backups-stale"
printf 'stale\n' >"$TMP/backups-stale/item"
stale_mtime=$(( $(date +%s) - 88200 ))
touch -d "@$stale_mtime" "$TMP/backups-stale/item"
if backup_stale_output="$("$ROOT/scripts/backup-freshness.sh" --max-hours 24 "$TMP/backups-stale" 2>&1)"; then
  backup_stale_status=0
else
  backup_stale_status=$?
fi
assert_eq "backup freshness collects sub-hour threshold case" "0" "$backup_stale_status"
assert_contains "backup freshness compares exact age rather than floored display hours" "$backup_stale_output" 'status=stale'

mkdir -p "$TMP/backups-find-failure" "$TMP/backup bin"
cat >"$TMP/backup bin/find" <<'EOF'
#!/usr/bin/env bash
printf 'synthetic find failure\n' >&2
exit 1
EOF
chmod 700 "$TMP/backup bin/find"
if backup_find_output="$(FIND_BIN="$TMP/backup bin/find" "$ROOT/scripts/backup-freshness.sh" "$TMP/backups-find-failure" 2>&1)"; then
  backup_find_status=0
else
  backup_find_status=$?
fi
assert_eq "backup freshness propagates directory enumeration failure" "1" "$backup_find_status"
assert_contains "backup freshness reports generic enumeration failure" "$backup_find_output" 'ERROR: backup directory could not be enumerated'
assert_not_contains "backup freshness suppresses raw enumeration errors" "$backup_find_output" 'synthetic find failure'

mkdir -p "$TMP/backups-leading/-delete" "$TMP/backup leading bin"
printf 'backup\n' >"$TMP/backups-leading/-delete/item"
cat >"$TMP/backup leading bin/find" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == '-P' && "${2:-}" == './-delete' ]] || exit 2
printf './-delete/item\0'
EOF
chmod 700 "$TMP/backup leading bin/find"
if backup_leading_output="$(cd "$TMP/backups-leading" && FIND_BIN="$TMP/backup leading bin/find" "$ROOT/scripts/backup-freshness.sh" -- -delete 2>&1)"; then
  backup_leading_status=0
else
  backup_leading_status=$?
fi
assert_eq "backup freshness safely handles leading-dash directory names" "0" "$backup_leading_status"
assert_contains "backup freshness treats leading-dash target as data" "$backup_leading_output" 'candidate_count=1'
if [[ -f "$TMP/backups-leading/-delete/item" ]]; then
  pass "backup freshness does not delete leading-dash target contents"
else
  fail "backup freshness does not delete leading-dash target contents"
fi
if backup_decimal_output="$("$ROOT/scripts/backup-freshness.sh" --max-hours 024 "$TMP/backups/new.tar.gz" 2>&1)"; then
  backup_decimal_status=0
else
  backup_decimal_status=$?
fi
assert_eq "backup freshness accepts leading-zero decimal hours" "0" "$backup_decimal_status"
assert_contains "backup freshness preserves decimal hour behavior" "$backup_decimal_output" 'status=ok'
printf 'decimal boundary\n' >"$TMP/backups/decimal-boundary.tar.gz"
touch -d '22 hours ago' "$TMP/backups/decimal-boundary.tar.gz"
if backup_decimal_boundary_output="$("$ROOT/scripts/backup-freshness.sh" --max-hours 024 "$TMP/backups/decimal-boundary.tar.gz" 2>&1)"; then
  backup_decimal_boundary_status=0
else
  backup_decimal_boundary_status=$?
fi
assert_eq "backup freshness collects decimal boundary case" "0" "$backup_decimal_boundary_status"
assert_contains "backup freshness treats 024 as decimal twenty-four" "$backup_decimal_boundary_output" 'status=ok'
if backup_huge_output="$("$ROOT/scripts/backup-freshness.sh" --max-hours 18446744073709551640 "$TMP/backups/new.tar.gz" 2>&1)"; then
  backup_huge_status=0
else
  backup_huge_status=$?
fi
assert_eq "backup freshness rejects oversized hours as usage errors" "2" "$backup_huge_status"
assert_not_contains "backup freshness suppresses arithmetic diagnostics" "$backup_huge_output" 'value too great for base'

mkdir -p "$TMP/endpoint bin"
cat >"$TMP/endpoint bin/curl" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" != '-q' ]]; then
  printf 'unsafe inherited curl configuration\n' >&2
  exit 3
fi
[[ " $* " == *' --max-time 8 '* ]] || exit 4
url="${!#}"
case "$url" in
  *healthy*) printf '200 0.125' ;;
  *failing*) printf '503 0.500' ;;
  *) exit 2 ;;
esac
EOF
chmod 700 "$TMP/endpoint bin/curl"
if endpoint_output="$(CURL_BIN="$TMP/endpoint bin/curl" "$ROOT/scripts/endpoint-health.sh" \
  'https://healthy.example.test/status?token=SECRET_QUERY' \
  'https://failing.example.test/status' 2>&1)"; then
  endpoint_status=0
else
  endpoint_status=$?
fi
assert_eq "endpoint health completes" "0" "$endpoint_status"
assert_contains "endpoint health reports aggregate critical status" "$endpoint_output" 'status=critical'
assert_contains "endpoint health counts endpoints" "$endpoint_output" 'endpoint_count=2'
assert_contains "endpoint health counts failures" "$endpoint_output" 'failed_count=1'
assert_contains "endpoint health reports successful timing" "$endpoint_output" 'endpoint=1 http_code=200 latency_ms=125'
assert_contains "endpoint health reports HTTP failures" "$endpoint_output" 'endpoint=2 http_code=503 latency_ms=500'
assert_not_contains "endpoint health omits URLs" "$endpoint_output" 'healthy.example.test'
assert_not_contains "endpoint health omits query secrets" "$endpoint_output" 'SECRET_QUERY'
if endpoint_decimal_output="$(CURL_BIN="$TMP/endpoint bin/curl" "$ROOT/scripts/endpoint-health.sh" --timeout-seconds 08 --slow-ms 02000 'https://healthy.example.test/' 2>&1)"; then
  endpoint_decimal_status=0
else
  endpoint_decimal_status=$?
fi
assert_eq "endpoint health accepts leading-zero decimal options" "0" "$endpoint_decimal_status"
assert_contains "endpoint health preserves decimal option behavior" "$endpoint_decimal_output" 'status=ok'
if endpoint_huge_output="$(CURL_BIN="$TMP/endpoint bin/curl" "$ROOT/scripts/endpoint-health.sh" --timeout-seconds 18446744073709551624 'https://healthy.example.test/' 2>&1)"; then
  endpoint_huge_status=0
else
  endpoint_huge_status=$?
fi
assert_eq "endpoint health rejects oversized options as usage errors" "2" "$endpoint_huge_status"
assert_not_contains "endpoint health suppresses arithmetic diagnostics" "$endpoint_huge_output" 'value too great for base'

mkdir -p "$TMP/tls bin"
cat >"$TMP/tls bin/openssl" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  s_client)
    printf '%s\n' '-----BEGIN CERTIFICATE-----' 'FAKE' '-----END CERTIFICATE-----'
    [[ " $* " == *' -connect private.example.test:443 '* \
      && " $* " == *' -verify_hostname private.example.test '* \
      && " $* " == *' -verify_return_error '* ]] || exit 1
    exit 0
    ;;
  x509)
    printf 'notAfter=Aug 23 00:00:00 2026 GMT\n'
    exit 0
    ;;
  *) exit 2 ;;
esac
EOF
cat >"$TMP/tls bin/timeout" <<'EOF'
#!/usr/bin/env bash
shift
exec "$@"
EOF
chmod 700 "$TMP/tls bin/openssl" "$TMP/tls bin/timeout"
tls_now="$(date -u -d '2026-07-24 00:00:00' +%s)"
if tls_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl" NOW_EPOCH="$tls_now" "$ROOT/scripts/tls-expiry.sh" 'private.example.test:0443' 2>&1)"; then
  tls_status=0
else
  tls_status=$?
fi
assert_eq "TLS expiry completes" "0" "$tls_status"
assert_contains "TLS expiry reports healthy aggregate status" "$tls_output" 'status=ok'
assert_contains "TLS expiry counts targets" "$tls_output" 'target_count=1'
assert_contains "TLS expiry counts verified connections" "$tls_output" 'verified_count=1'
assert_contains "TLS expiry reports indexed remaining days" "$tls_output" 'target=1 days_remaining=30 verified=yes status=ok'
assert_contains "TLS expiry declares names omitted" "$tls_output" 'target_names_omitted=yes'
assert_not_contains "TLS expiry omits hostnames" "$tls_output" 'private.example.test'

cat >"$TMP/tls bin/openssl-mismatch" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  s_client)
    printf '%s\n' '-----BEGIN CERTIFICATE-----' 'FAKE' '-----END CERTIFICATE-----'
    if [[ " $* " == *' -verify_hostname mismatch.example.test '* ]]; then
      exit 1
    fi
    exit 0
    ;;
  x509) printf 'notAfter=Aug 23 00:00:00 2026 GMT\n' ;;
  *) exit 2 ;;
esac
EOF
cat >"$TMP/tls bin/openssl-ip" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  s_client)
    printf '%s\n' '-----BEGIN CERTIFICATE-----' 'FAKE' '-----END CERTIFICATE-----'
    [[ " $* " == *' -verify_ip 192.0.2.1 '* ]] || exit 1
    ;;
  x509) printf 'notAfter=Aug 23 00:00:00 2026 GMT\n' ;;
  *) exit 2 ;;
esac
EOF
chmod 700 "$TMP/tls bin/openssl-mismatch" "$TMP/tls bin/openssl-ip"
if tls_mismatch_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-mismatch" NOW_EPOCH="$tls_now" "$ROOT/scripts/tls-expiry.sh" 'mismatch.example.test:443' 2>&1)"; then
  tls_mismatch_status=0
else
  tls_mismatch_status=$?
fi
assert_eq "TLS expiry collects a hostname mismatch" "0" "$tls_mismatch_status"
assert_contains "TLS expiry rejects a trusted certificate for the wrong hostname" "$tls_mismatch_output" 'status=critical'
assert_contains "TLS expiry marks hostname mismatch unverified" "$tls_mismatch_output" 'target=1 days_remaining=30 verified=no status=critical'
if tls_ip_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-ip" NOW_EPOCH="$tls_now" "$ROOT/scripts/tls-expiry.sh" '192.0.2.1:443' 2>&1)"; then
  tls_ip_status=0
else
  tls_ip_status=$?
fi
assert_eq "TLS expiry completes IP identity verification" "0" "$tls_ip_status"
assert_contains "TLS expiry uses IP identity verification" "$tls_ip_output" 'target=1 days_remaining=30 verified=yes status=ok'

cat >"$TMP/tls bin/openssl-threshold" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  s_client)
    printf '%s\n' '-----BEGIN CERTIFICATE-----' 'FAKE' '-----END CERTIFICATE-----'
    [[ " $* " == *' -verify_hostname threshold.example.test '* ]] || exit 1
    ;;
  x509) printf 'notAfter=%s\n' "${CERT_END_DATE:?}" ;;
  *) exit 2 ;;
esac
EOF
chmod 700 "$TMP/tls bin/openssl-threshold"
if tls_critical_boundary_output="$(CERT_END_DATE='Jul 31 00:00:00 2026 GMT' TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-threshold" NOW_EPOCH="$tls_now" "$ROOT/scripts/tls-expiry.sh" 'threshold.example.test:443' 2>&1)"; then
  tls_critical_boundary_status=0
else
  tls_critical_boundary_status=$?
fi
assert_eq "TLS expiry collects exact critical boundary" "0" "$tls_critical_boundary_status"
assert_contains "TLS expiry treats exact critical-day threshold as critical" "$tls_critical_boundary_output" 'target=1 days_remaining=7 verified=yes status=critical'
if tls_warning_boundary_output="$(CERT_END_DATE='Aug 14 00:00:00 2026 GMT' TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-threshold" NOW_EPOCH="$tls_now" "$ROOT/scripts/tls-expiry.sh" 'threshold.example.test:443' 2>&1)"; then
  tls_warning_boundary_status=0
else
  tls_warning_boundary_status=$?
fi
assert_eq "TLS expiry collects exact warning boundary" "0" "$tls_warning_boundary_status"
assert_contains "TLS expiry treats exact warning-day threshold as warning" "$tls_warning_boundary_output" 'target=1 days_remaining=21 verified=yes status=warning'
if tls_decimal_output="$(CERT_END_DATE='Aug  2 00:00:00 2026 GMT' TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-threshold" NOW_EPOCH="$tls_now" "$ROOT/scripts/tls-expiry.sh" --warn-days 010 --critical-days 07 --timeout-seconds 08 'threshold.example.test:443' 2>&1)"; then
  tls_decimal_status=0
else
  tls_decimal_status=$?
fi
assert_eq "TLS expiry accepts leading-zero decimal options" "0" "$tls_decimal_status"
assert_contains "TLS expiry treats 010 as decimal ten" "$tls_decimal_output" 'target=1 days_remaining=9 verified=yes status=warning'
if tls_huge_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-threshold" "$ROOT/scripts/tls-expiry.sh" --warn-days 18446744073709551637 'threshold.example.test:443' 2>&1)"; then
  tls_huge_status=0
else
  tls_huge_status=$?
fi
assert_eq "TLS expiry rejects oversized options as usage errors" "2" "$tls_huge_status"
assert_not_contains "TLS expiry suppresses arithmetic diagnostics" "$tls_huge_output" 'value too great for base'
if tls_unbracketed_ipv6_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-ip" "$ROOT/scripts/tls-expiry.sh" '2001:db8::1' 2>&1)"; then
  tls_unbracketed_ipv6_status=0
else
  tls_unbracketed_ipv6_status=$?
fi
assert_eq "TLS expiry rejects unbracketed IPv6" "2" "$tls_unbracketed_ipv6_status"
assert_contains "TLS expiry reports generic invalid target syntax" "$tls_unbracketed_ipv6_output" 'ERROR: invalid TLS target syntax'
if tls_multicolon_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-ip" "$ROOT/scripts/tls-expiry.sh" 'host:443:extra' 2>&1)"; then
  tls_multicolon_status=0
else
  tls_multicolon_status=$?
fi
assert_eq "TLS expiry rejects malformed multi-colon targets" "2" "$tls_multicolon_status"
assert_contains "TLS expiry reports malformed multi-colon syntax generically" "$tls_multicolon_output" 'ERROR: invalid TLS target syntax'
if tls_huge_port_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-ip" "$ROOT/scripts/tls-expiry.sh" 'host:18446744073709552059' 2>&1)"; then
  tls_huge_port_status=0
else
  tls_huge_port_status=$?
fi
assert_eq "TLS expiry rejects oversized ports as usage errors" "2" "$tls_huge_port_status"
assert_not_contains "TLS expiry suppresses port arithmetic diagnostics" "$tls_huge_port_output" 'value too great for base'

cat >"$TMP/tls bin/openssl-ipv6" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  s_client)
    [[ " $* " == *' -verify_ip 2001:db8::1 '* && " $* " == *' -verify_return_error '* ]] || exit 1
    printf 'CERTIFICATE DATA\n'
    ;;
  x509) printf 'notAfter=Aug 23 00:00:00 2026 GMT\n' ;;
  *) exit 2 ;;
esac
EOF
chmod 700 "$TMP/tls bin/openssl-ipv6"
if tls_bracketed_ipv6_output="$(TIMEOUT_BIN="$TMP/tls bin/timeout" OPENSSL_BIN="$TMP/tls bin/openssl-ipv6" NOW_EPOCH="$tls_now" "$ROOT/scripts/tls-expiry.sh" '[2001:db8::1]:443' 2>&1)"; then
  tls_bracketed_ipv6_status=0
else
  tls_bracketed_ipv6_status=$?
fi
assert_eq "TLS expiry preserves bracketed IPv6 support" "0" "$tls_bracketed_ipv6_status"
assert_contains "TLS expiry verifies bracketed IPv6 identity" "$tls_bracketed_ipv6_output" 'target=1 days_remaining=30 verified=yes status=ok'

mkdir -p "$TMP/container bin"
cat >"$TMP/container bin/docker" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'info --format {{.ServerVersion}}') printf '27.0.0\n' ;;
  'ps -a --format {{.Status}}')
    printf '%s\n' \
      'Up 2 hours (healthy)' \
      'Up 3 hours (unhealthy)' \
      'Exited (0) 1 hour ago' \
      'Created'
    ;;
  *) exit 2 ;;
esac
EOF
chmod 700 "$TMP/container bin/docker"
if container_output="$(DOCKER_BIN="$TMP/container bin/docker" PODMAN_BIN=/not-present "$ROOT/scripts/container-health.sh" 2>&1)"; then
  container_status=0
else
  container_status=$?
fi
assert_eq "container health completes" "0" "$container_status"
assert_contains "container health detects Docker" "$container_output" 'engine=docker'
assert_contains "container health counts all containers" "$container_output" 'container_count=4'
assert_contains "container health counts running containers" "$container_output" 'running_count=2'
assert_contains "container health counts stopped containers" "$container_output" 'stopped_count=2'
assert_contains "container health counts unhealthy containers" "$container_output" 'unhealthy_count=1'
assert_contains "container health reports warning state" "$container_output" 'status=warning'
assert_contains "container health declares names omitted" "$container_output" 'container_names_omitted=yes'
assert_not_contains "container health omits image and container names" "$container_output" 'private-app'

cat >"$TMP/container bin/docker-offline" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"$TMP/container bin/podman" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'info --format {{.Version.Version}}') printf '5.0.0\n' ;;
  'ps -a --format {{.Status}}') printf '%s\n' 'running' 'exited' ;;
  *) exit 2 ;;
esac
EOF
chmod 700 "$TMP/container bin/docker-offline" "$TMP/container bin/podman"
if podman_output="$(DOCKER_BIN="$TMP/container bin/docker-offline" PODMAN_BIN="$TMP/container bin/podman" "$ROOT/scripts/container-health.sh" 2>&1)"; then
  podman_status=0
else
  podman_status=$?
fi
assert_eq "container health falls back from offline Docker to Podman" "0" "$podman_status"
assert_contains "container health detects Podman fallback" "$podman_output" 'engine=podman'
assert_contains "container health counts Podman running state" "$podman_output" 'running_count=1'
assert_contains "container health counts Podman stopped state" "$podman_output" 'stopped_count=1'

mkdir -p "$TMP/log bin" "$TMP/private-logs"
cat >"$TMP/log bin/du" <<'EOF'
#!/usr/bin/env bash
path="${!#}"
printf '2147483648\t%s\n' "$path"
EOF
chmod 700 "$TMP/log bin/du"
if log_output="$(DU_BIN="$TMP/log bin/du" "$ROOT/scripts/log-storage.sh" --warn-gib 1 --critical-gib 5 "$TMP/private-logs" 2>&1)"; then
  log_status=0
else
  log_status=$?
fi
assert_eq "log storage completes" "0" "$log_status"
assert_contains "log storage reports aggregate warning" "$log_output" 'status=warning'
assert_contains "log storage counts targets" "$log_output" 'target_count=1'
assert_contains "log storage reports indexed allocated bytes" "$log_output" 'target=1 bytes=2147483648 status=warning'
assert_contains "log storage declares paths omitted" "$log_output" 'paths_omitted=yes'
assert_not_contains "log storage omits target paths" "$log_output" "$TMP/private-logs"

cat >"$TMP/log bin/du-partial" <<'EOF'
#!/usr/bin/env bash
path="${!#}"
printf '536870912\t%s\n' "$path"
exit 1
EOF
chmod 700 "$TMP/log bin/du-partial"
if partial_log_output="$(DU_BIN="$TMP/log bin/du-partial" "$ROOT/scripts/log-storage.sh" --warn-gib 1 --critical-gib 5 "$TMP/private-logs" 2>&1)"; then
  partial_log_status=0
else
  partial_log_status=$?
fi
assert_eq "log storage accepts useful partial du output" "0" "$partial_log_status"
assert_contains "log storage reports partial aggregate warning" "$partial_log_output" 'status=warning'
assert_contains "log storage counts partial targets" "$partial_log_output" 'partial_count=1'
assert_contains "log storage marks collection incomplete" "$partial_log_output" 'collection_complete=no'
assert_contains "log storage preserves partial byte measurement" "$partial_log_output" 'target=1 bytes=536870912 status=partial'
assert_not_contains "partial log storage omits target paths" "$partial_log_output" "$TMP/private-logs"
cat >"$TMP/log bin/du-decimal" <<'EOF'
#!/usr/bin/env bash
path="${!#}"
printf '9663676416\t%s\n' "$path"
EOF
chmod 700 "$TMP/log bin/du-decimal"
if log_decimal_output="$(DU_BIN="$TMP/log bin/du-decimal" "$ROOT/scripts/log-storage.sh" --warn-gib 08 --critical-gib 010 "$TMP/private-logs" 2>&1)"; then
  log_decimal_status=0
else
  log_decimal_status=$?
fi
assert_eq "log storage accepts leading-zero decimal thresholds" "0" "$log_decimal_status"
assert_contains "log storage treats 010 as decimal ten" "$log_decimal_output" 'target=1 bytes=9663676416 status=warning'
if log_huge_output="$(DU_BIN="$TMP/log bin/du" "$ROOT/scripts/log-storage.sh" --warn-gib 1 --critical-gib 18446744073709551621 "$TMP/private-logs" 2>&1)"; then
  log_huge_status=0
else
  log_huge_status=$?
fi
assert_eq "log storage rejects oversized thresholds as usage errors" "2" "$log_huge_status"
assert_not_contains "log storage suppresses arithmetic diagnostics" "$log_huge_output" 'value too great for base'

printf '\nRESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
((FAIL == 0))
