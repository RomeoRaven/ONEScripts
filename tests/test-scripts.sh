#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="2.1.0"
SCRIPTS=(
  "scripts/vps-profile.sh"
  "scripts/cpanel-followup-triage.sh"
  "scripts/directory-sizes.sh"
  "scripts/exim-queue-health.sh"
  "scripts/filesystem-health.sh"
  "scripts/memory-pressure.sh"
  "scripts/service-health.sh"
  "scripts/listener-exposure.sh"
  "scripts/update-posture.sh"
  "scripts/backup-freshness.sh"
  "scripts/endpoint-health.sh"
  "scripts/tls-expiry.sh"
  "scripts/container-health.sh"
  "scripts/log-storage.sh"
)
RELEASED_SCRIPTS=("${SCRIPTS[@]}")

expected_version() {
  case "$1" in
    scripts/vps-profile.sh|scripts/cpanel-followup-triage.sh|scripts/directory-sizes.sh|scripts/exim-queue-health.sh)
      printf '2.0.0\n'
      ;;
    *) printf '2.1.0\n' ;;
  esac
}
PASS=0
FAIL=0
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass() {
  printf 'PASS: %s\n' "$1"
  PASS=$((PASS + 1))
}

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  FAIL=$((FAIL + 1))
}

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    pass "$name"
  else
    fail "$name (expected '$expected', got '$actual')"
  fi
}

for relative in "${SCRIPTS[@]}"; do
  path="$ROOT/$relative"
  if [[ -x "$path" ]]; then
    pass "$relative is executable"
  else
    fail "$relative is executable"
    continue
  fi

  if bash -n "$path"; then
    pass "$relative parses"
  else
    fail "$relative parses"
  fi

  if "$path" --help >/dev/null 2>&1; then
    pass "$relative --help"
  else
    fail "$relative --help"
  fi

  version_output="$("$path" --version 2>/dev/null || true)"
  script_version="$(expected_version "$relative")"
  assert_eq "$relative --version" "$script_version" "$version_output"

  isolated_dir="$TMP/isolated-$(basename "$relative" .sh)"
  mkdir -p "$isolated_dir"
  cp "$path" "$isolated_dir/module.sh"
  chmod 700 "$isolated_dir/module.sh"
  if "$isolated_dir/module.sh" --help >/dev/null 2>&1; then
    pass "$relative remains runnable outside the catalog"
  else
    fail "$relative remains runnable outside the catalog"
  fi
  isolated_version="$("$isolated_dir/module.sh" --version 2>/dev/null || true)"
  assert_eq "$relative isolated --version" "$script_version" "$isolated_version"
done

PROFILE_SCRIPT="$ROOT/scripts/vps-profile.sh"
if [[ -x "$PROFILE_SCRIPT" ]]; then
  if "$PROFILE_SCRIPT" "$TMP/missing-parent/profile.txt" >/dev/null 2>&1; then
    fail "VPS profile rejects an unwritable output path"
  else
    pass "VPS profile rejects an unwritable output path"
  fi

  printf 'preserve-symlink-target\n' >"$TMP/profile-target.txt"
  chmod 640 "$TMP/profile-target.txt"
  ln -s "$TMP/profile-target.txt" "$TMP/profile-link.txt"
  if "$PROFILE_SCRIPT" "$TMP/profile-link.txt" >/dev/null 2>&1; then
    fail "VPS profile rejects a symlink output path"
  else
    pass "VPS profile rejects a symlink output path"
  fi
  assert_eq "VPS profile preserves a symlink target" "preserve-symlink-target" "$(<"$TMP/profile-target.txt")"
  assert_eq "VPS profile preserves symlink target mode" "640" "$(stat -c '%a' "$TMP/profile-target.txt")"

  mkfifo "$TMP/profile-fifo"
  timeout 3 "$PROFILE_SCRIPT" "$TMP/profile-fifo" >/dev/null 2>&1
  fifo_status=$?
  if [[ "$fifo_status" -ne 0 && "$fifo_status" -ne 124 ]]; then
    pass "VPS profile rejects an existing FIFO without blocking"
  else
    fail "VPS profile rejects an existing FIFO without blocking"
  fi
  if [[ -p "$TMP/profile-fifo" ]]; then
    pass "VPS profile preserves an existing FIFO"
  else
    fail "VPS profile preserves an existing FIFO"
  fi

  printf 'preserve-existing-file\n' >"$TMP/existing-profile.txt"
  if "$PROFILE_SCRIPT" "$TMP/existing-profile.txt" >/dev/null 2>&1; then
    fail "VPS profile rejects an existing output file"
  else
    pass "VPS profile rejects an existing output file"
  fi
  assert_eq "VPS profile preserves an existing output file" "preserve-existing-file" "$(<"$TMP/existing-profile.txt")"

  mkdir -p "$TMP/profile-race-bin"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    "case \"\${1:-}\" in" \
    "  -bV) mkdir -- \"\$RACE_OUT\"; printf \"Exim version 4.99 test\\\\n\" ;;" \
    '  -bpc) printf "0\\n" ;;' \
    '  -bp) : ;;' \
    '  *) exit 2 ;;' \
    'esac' >"$TMP/profile-race-bin/exim"
  chmod 700 "$TMP/profile-race-bin/exim"
  race_output="$TMP/profile-race-output"
  if RACE_OUT="$race_output" PATH="$TMP/profile-race-bin:$PATH" "$PROFILE_SCRIPT" "$race_output" >/dev/null 2>&1; then
    fail "VPS profile rejects a destination that becomes a directory"
  else
    pass "VPS profile rejects a destination that becomes a directory"
  fi
  if [[ -d "$race_output" && -z "$(find "$race_output" -mindepth 1 -print -quit)" ]]; then
    pass "VPS profile leaves no file inside a raced destination directory"
  else
    fail "VPS profile leaves no file inside a raced destination directory"
  fi

  mkdir -p "$TMP/profile-bin" "$TMP/tmp.OnlyLetters/example.com/0123456789abcdef0123456789abcdef/123e4567-e89b-12d3-a456-426614174000/serial-SNSECRET123"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    "case \"\${1:-}\" in" \
    '  -bV) printf "%s\\n" "build preamble" "Exim version 4.99 test" "Primary host name secretbox" "Primary host name: colonhost" "Primary host name = equalhost" "Primary host name is ishost" "Quoted domain: tenant.example.com" "assignment=assigned.example.com" "right.example.com=value" "adjacent=first.example.com,second.example.net" "Absolute FQDN: alpha-synth.example." "Global IPv6: 2001:db8::1111" "Machine ID: 0123456789abcdef0123456789abcdef" "UUID: 123e4567-e89b-12d3-a456-426614174000" "Serial Number: SNSECRET123" "device serial is SYNTHSERIAL999" "serial@SYNTHSERIAL888" "Units: demo.target: /etc/systemd/system/demo.mount/wants demo.timer,other.path;last.scope worker@123e4567-e89b-12d3-a456-426614174000.service" ;;' \
    '  -bpc) printf "11\\n" ;;' \
    "  -bp) [[ \"\${FAIL_BP:-0}\" == 1 ]] && exit 13; printf \"%s\\\\n\" \"1m 1K frozen@example.com\" \"prefix*** frozen ***\" \"*** frozen ***suffix\" \"*** frozen ****\" \"**** frozen ***\" \"2m 2K id *** frozen *** marker\" ;;" \
    '  *) exit 2 ;;' \
    'esac' >"$TMP/profile-bin/exim"
  chmod 700 "$TMP/profile-bin/exim"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\\n" "sda disk 1G ext4 /mnt/0123456789abcdef0123456789abcdef/123e4567-e89b-12d3-a456-426614174000/serial-SNSECRET123" "device serial is SYNTHSERIAL999" "serial@SYNTHSERIAL888" "Units: demo.target: /etc/systemd/system/demo.mount/wants demo.timer,other.path;last.scope worker@123e4567-e89b-12d3-a456-426614174000.service"' >"$TMP/profile-bin/lsblk"
  chmod 700 "$TMP/profile-bin/lsblk"
  profile_output="$TMP/tmp.OnlyLetters/example.com/0123456789abcdef0123456789abcdef/123e4567-e89b-12d3-a456-426614174000/serial-SNSECRET123/profile.txt"
  if PATH="$TMP/profile-bin:$PATH" "$PROFILE_SCRIPT" "$profile_output" >/dev/null; then
    pass "VPS profile completes a behavioral collection"
  else
    fail "VPS profile completes a behavioral collection"
  fi
  profile_text="$(<"$profile_output")"
  if [[ "$profile_text" == *'collector_status=complete'* ]]; then
    pass "VPS profile flushes complete output before exit"
  else
    fail "VPS profile flushes complete output before exit"
  fi
  for key in 'fs.file-max=' 'net.core.somaxconn=' 'vm.swappiness='; do
    if [[ "$profile_text" == *"$key"* ]]; then
      pass "VPS profile preserves key $key"
    else
      fail "VPS profile preserves key $key"
    fi
  done
  if [[ "$profile_text" == *'-- Filesystem inodes (device names omitted) --'* && "$profile_text" != *'[unavailable or exited nonzero: Filesystem inodes (device names omitted)]'* ]]; then
    pass "VPS profile collects filesystem inode data"
  else
    fail "VPS profile collects filesystem inode data"
  fi
  if [[ "$profile_text" == *'Exim version 4.99 test'* && "$profile_text" != *'[unavailable or exited nonzero: Exim version/build summary]'* ]]; then
    pass "VPS profile collects the Exim version range"
  else
    fail "VPS profile collects the Exim version range"
  fi
  if [[ "$profile_text" == *'<DOMAIN>'* && "$profile_text" != *'example.com'* ]]; then
    pass "VPS profile redacts domain values"
  else
    fail "VPS profile redacts domain values"
  fi
  if [[ "$profile_text" == *$'-- Exim frozen queue count only --\n1\n'* ]]; then
    pass "VPS profile counts only exact Exim frozen markers"
  else
    fail "VPS profile counts only exact Exim frozen markers"
  fi
  profile_sensitive=0
  for raw in 'tenant.example.com' 'assigned.example.com' 'right.example.com' 'first.example.com' 'second.example.net' 'alpha-synth.example' 'secretbox' 'colonhost' 'equalhost' 'ishost' '2001:db8::1111'; do
    [[ "$profile_text" == *"$raw"* ]] && profile_sensitive=1
  done
  if (( ! profile_sensitive )) && [[ "$profile_text" == *'<HOSTNAME>'* && "$profile_text" == *'<IPv6>'* ]]; then
    pass "VPS profile redacts hostname, quoted domain, and unbracketed IPv6 values"
  else
    fail "VPS profile redacts hostname, quoted domain, and unbracketed IPv6 values"
  fi
  identifier_sensitive=0
  for raw in '0123456789abcdef0123456789abcdef' '123e4567-e89b-12d3-a456-426614174000' 'SNSECRET123' 'SYNTHSERIAL999' 'SYNTHSERIAL888'; do
    [[ "$profile_text" == *"$raw"* ]] && identifier_sensitive=1
  done
  if (( ! identifier_sensitive )) && [[ "$profile_text" == *'<MACHINE_ID>'* && "$profile_text" == *'<UUID>'* && "$profile_text" == *'<SERIAL>'* ]]; then
    pass "VPS profile redacts machine IDs, UUIDs, and labeled serials"
  else
    fail "VPS profile redacts machine IDs, UUIDs, and labeled serials"
  fi
  for unit_text in 'demo.target:' '/etc/systemd/system/demo.mount/wants' 'demo.timer,other.path;last.scope' 'worker@<UUID>.service'; do
    if [[ "$profile_text" == *"$unit_text"* ]]; then
      pass "VPS profile preserves useful unit text $unit_text"
    else
      fail "VPS profile preserves useful unit text $unit_text"
    fi
  done

  failed_bp_output="$TMP/profile-bp-failure.txt"
  FAIL_BP=1 PATH="$TMP/profile-bin:$PATH" "$PROFILE_SCRIPT" "$failed_bp_output" >/dev/null
  failed_bp_text="$(<"$failed_bp_output")"
  if [[ "$failed_bp_text" == *'[unavailable or exited nonzero: Exim frozen queue count only]'* && "$failed_bp_text" != *$'Exim frozen queue count only --\n0'* ]]; then
    pass "VPS profile reports Exim frozen-count failure"
  else
    fail "VPS profile reports Exim frozen-count failure"
  fi

  mkdir -p "$TMP/profile-systemctl-fail-bin"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 23' >"$TMP/profile-systemctl-fail-bin/systemctl"
  chmod 700 "$TMP/profile-systemctl-fail-bin/systemctl"
  systemctl_failure_output="$TMP/profile-systemctl-failure.txt"
  PATH="$TMP/profile-systemctl-fail-bin:$TMP/profile-bin:$PATH" "$PROFILE_SCRIPT" "$systemctl_failure_output" >/dev/null
  systemctl_failure_text="$(<"$systemctl_failure_output")"
  if [[ "$systemctl_failure_text" == *'[unavailable or exited nonzero: systemd]'* ]]; then
    pass "VPS profile reports complete systemctl failure"
  else
    fail "VPS profile reports complete systemctl failure"
  fi

  mkdir -p "$TMP/fail-rm-bin"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    "if [[ ! -e \"\$RM_FAIL_STATE\" ]]; then" \
    "  /usr/bin/touch \"\$RM_FAIL_STATE\"" \
    '  exit 41' \
    'fi' \
    'exec /bin/rm "$@"' >"$TMP/fail-rm-bin/rm"
  chmod 700 "$TMP/fail-rm-bin/rm"
  rm_failure_output="$TMP/profile-rm-failure.txt"
  rm_failure_state="$TMP/rm-failed-once"
  if RM_FAIL_STATE="$rm_failure_state" PATH="$TMP/fail-rm-bin:$TMP/profile-bin:$PATH" "$PROFILE_SCRIPT" "$rm_failure_output" >/dev/null 2>&1; then
    fail "VPS profile reports temporary-link cleanup failure"
  else
    pass "VPS profile reports temporary-link cleanup failure"
  fi
  if ! compgen -G "$TMP/.profile-rm-failure.txt.tmp.*" >/dev/null; then
    pass "VPS profile retries temporary-link cleanup on exit"
  else
    fail "VPS profile retries temporary-link cleanup on exit"
  fi
fi

DIRECTORY_SCRIPT="$ROOT/scripts/directory-sizes.sh"
if [[ -x "$DIRECTORY_SCRIPT" ]]; then
  mkdir -p "$TMP/sizes/large" "$TMP/sizes/small" "$TMP/sizes/.hidden"
  dd if=/dev/zero of="$TMP/sizes/large/data" bs=1024 count=128 status=none
  dd if=/dev/zero of="$TMP/sizes/small/data" bs=1024 count=1 status=none
  dd if=/dev/zero of="$TMP/sizes/.hidden/data" bs=1024 count=64 status=none

  mapfile -t visible_paths < <("$DIRECTORY_SCRIPT" "$TMP/sizes" | cut -f2-)
  assert_eq "directory sizes excludes hidden directories" "2" "${#visible_paths[@]}"
  assert_eq "directory sizes sorts largest first" "$TMP/sizes/large" "${visible_paths[0]:-missing}"

  mapfile -t all_paths < <("$DIRECTORY_SCRIPT" --all "$TMP/sizes" | cut -f2-)
  assert_eq "directory sizes includes hidden directories with --all" "3" "${#all_paths[@]}"

  mkdir -p "$TMP/empty"
  empty_output="$("$DIRECTORY_SCRIPT" "$TMP/empty")"
  assert_eq "directory sizes handles an empty directory" "" "$empty_output"

  mkdir -p "$TMP/dash-sizes/-target"
  if dash_output="$(cd "$TMP/dash-sizes" && "$DIRECTORY_SCRIPT" -- -target 2>/dev/null)"; then
    pass "directory sizes accepts a leading-dash directory after --"
  else
    fail "directory sizes accepts a leading-dash directory after --"
  fi
  assert_eq "directory sizes handles an empty leading-dash directory" "" "$dash_output"

  mkdir -p "$TMP/fail-du-bin" "$TMP/fail-find-bin"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "du failed\\n" >&2' 'exit 13' >"$TMP/fail-du-bin/du"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "find failed\\n" >&2' 'exit 14' >"$TMP/fail-find-bin/find"
  chmod 700 "$TMP/fail-du-bin/du" "$TMP/fail-find-bin/find"
  if PATH="$TMP/fail-du-bin:$PATH" "$DIRECTORY_SCRIPT" "$TMP/sizes" >/dev/null 2>&1; then
    fail "directory sizes propagates du failures"
  else
    pass "directory sizes propagates du failures"
  fi
  if PATH="$TMP/fail-find-bin:$PATH" "$DIRECTORY_SCRIPT" "$TMP/sizes" >/dev/null 2>&1; then
    fail "directory sizes propagates find failures"
  else
    pass "directory sizes propagates find failures"
  fi
else
  fail "directory sizes behavioral tests (script missing)"
fi

EXIM_SCRIPT="$ROOT/scripts/exim-queue-health.sh"
if [[ -x "$EXIM_SCRIPT" ]]; then
  mkdir -p "$TMP/bin"
  printf '%s\n' '#!/usr/bin/env bash' "[[ \"\${1:-}\" == \"-bpc\" ]] || exit 2" 'printf "11\\n"' >"$TMP/bin/exim"
  printf '%s\n' '#!/usr/bin/env bash' 'case "$*" in' '  "-z -c") printf "2 matches out of 11 messages\\n" ;;' '  "-o 3600 -c") printf "5 matches out of 11 messages\\n" ;;' '  "-o 86400 -c") printf "1 matches out of 11 messages\\n" ;;' '  *) exit 2 ;;' 'esac' >"$TMP/bin/exiqgrep"
  chmod 700 "$TMP/bin/exim" "$TMP/bin/exiqgrep"
  queue_output="$(EXIM_BIN="$TMP/bin/exim" EXIQGREP_BIN="$TMP/bin/exiqgrep" "$EXIM_SCRIPT")"
  expected_queue=$'total=11\nfrozen=2\nolder_than_1_hour=5\nolder_than_24_hours=1'
  assert_eq "Exim queue health reports privacy-safe counts" "$expected_queue" "$queue_output"

  printf '%s\n' '#!/usr/bin/env bash' 'printf "Exim failed with errno 13\\n" >&2' 'exit 13' >"$TMP/bin/failing-exim"
  chmod 700 "$TMP/bin/failing-exim"
  if failed_output="$(EXIM_BIN="$TMP/bin/failing-exim" EXIQGREP_BIN="$TMP/bin/exiqgrep" "$EXIM_SCRIPT" 2>&1)"; then
    fail "Exim queue health propagates Exim failures"
  else
    pass "Exim queue health propagates Exim failures"
  fi
  if [[ "$failed_output" == *'total=13'* ]]; then
    fail "Exim queue health rejects digits from Exim errors"
  else
    pass "Exim queue health rejects digits from Exim errors"
  fi

  printf '%s\n' '#!/usr/bin/env bash' 'printf "exiqgrep failed with errno 17\\n" >&2' 'exit 17' >"$TMP/bin/failing-exiqgrep"
  chmod 700 "$TMP/bin/failing-exiqgrep"
  if failed_output="$(EXIM_BIN="$TMP/bin/exim" EXIQGREP_BIN="$TMP/bin/failing-exiqgrep" "$EXIM_SCRIPT" 2>&1)"; then
    fail "Exim queue health propagates exiqgrep failures"
  else
    pass "Exim queue health propagates exiqgrep failures"
  fi
  if [[ "$failed_output" == *'frozen=17'* ]]; then
    fail "Exim queue health rejects digits from exiqgrep errors"
  else
    pass "Exim queue health rejects digits from exiqgrep errors"
  fi
else
  fail "Exim queue health behavioral tests (script missing)"
fi

TRIAGE_SCRIPT="$ROOT/scripts/cpanel-followup-triage.sh"
if [[ -x "$TRIAGE_SCRIPT" ]]; then
  mkdir -p "$TMP/triage-bin"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\\n" "demo.service loaded failed failed tenant.example.com 192.0.2.1 2001:db8::1111" "assignment=assigned.example.com.service loaded failed failed synthetic" "worker@0123456789abcdef0123456789abcdef-123e4567-e89b-12d3-a456-426614174000-serial-SNSECRET123.service loaded failed failed synthetic" "alpha-synth.example=beta-synth.test.service loaded failed failed synthetic" "worker@alpha-synth.example..service loaded failed failed synthetic" "serial@SYNTHSERIAL999.service loaded failed failed synthetic" "demo.target: loaded failed failed synthetic"' >"$TMP/triage-bin/systemctl"
  cp "$TMP/bin/exim" "$TMP/triage-bin/exim"
  cp "$TMP/bin/exiqgrep" "$TMP/triage-bin/exiqgrep"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\\n" "tcp LISTEN 0 128 0.0.0.0:3306 0.0.0.0:*"' >"$TMP/triage-bin/ss"
  chmod 700 "$TMP/triage-bin"/*
  triage_output="$(PATH="$TMP/triage-bin:$PATH" "$TRIAGE_SCRIPT")"
  for expected in 'demo.service loaded failed' 'total=11' 'frozen=2' 'older_than_1_hour=5' 'older_than_24_hours=1' 'port=3306 scope=all-interfaces' 'followup_status=complete'; do
    if [[ "$triage_output" == *"$expected"* ]]; then
      pass "cPanel follow-up reports $expected"
    else
      fail "cPanel follow-up reports $expected"
    fi
  done
  if [[ "$triage_output" != *'tenant.example.com'* && "$triage_output" != *'assigned.example.com'* && "$triage_output" != *'192.0.2.1'* && "$triage_output" != *'2001:db8::1111'* ]]; then
    pass "cPanel follow-up omits sensitive systemd description values"
  else
    fail "cPanel follow-up omits sensitive systemd description values"
  fi
  if [[ "$triage_output" != *'0123456789abcdef0123456789abcdef'* && "$triage_output" != *'123e4567-e89b-12d3-a456-426614174000'* && "$triage_output" != *'SNSECRET123'* && "$triage_output" == *'<MACHINE_ID>'* && "$triage_output" == *'<UUID>'* && "$triage_output" == *'<SERIAL>.service'* ]]; then
    pass "cPanel follow-up redacts identifiers embedded in unit names"
  else
    fail "cPanel follow-up redacts identifiers embedded in unit names"
  fi
  if [[ "$triage_output" != *'alpha-synth.example'* && "$triage_output" != *'beta-synth.test'* && "$triage_output" != *'SYNTHSERIAL999'* && "$triage_output" == *'<DOMAIN>=<DOMAIN>.service'* && "$triage_output" == *'serial@<SERIAL>.service'* && "$triage_output" == *'demo.target: loaded failed failed'* ]]; then
    pass "cPanel follow-up handles adjacent domains, serial instances, and unit punctuation"
  else
    fail "cPanel follow-up handles adjacent domains, serial instances, and unit punctuation"
  fi

  cp "$TMP/bin/failing-exim" "$TMP/triage-bin/exim"
  cp "$TMP/bin/failing-exiqgrep" "$TMP/triage-bin/exiqgrep"
  triage_failure_output="$(PATH="$TMP/triage-bin:$PATH" "$TRIAGE_SCRIPT")"
  if [[ "$triage_failure_output" == *'total=unavailable'* && "$triage_failure_output" == *'frozen=unavailable'* && "$triage_failure_output" == *'followup_status=complete'* ]]; then
    pass "cPanel follow-up degrades failed queue checks safely"
  else
    fail "cPanel follow-up degrades failed queue checks safely"
  fi
  if [[ "$triage_failure_output" == *'errno 13'* || "$triage_failure_output" == *'errno 17'* ]]; then
    fail "cPanel follow-up suppresses queue command errors"
  else
    pass "cPanel follow-up suppresses queue command errors"
  fi

  cp "$TMP/bin/exim" "$TMP/triage-bin/exim"
  cp "$TMP/bin/exiqgrep" "$TMP/triage-bin/exiqgrep"
  printf '%s\n' '#!/usr/bin/env bash' 'exit 23' >"$TMP/triage-bin/ss"
  chmod 700 "$TMP/triage-bin/ss"
  triage_ss_failure="$(PATH="$TMP/triage-bin:$PATH" "$TRIAGE_SCRIPT")"
  if [[ "$triage_ss_failure" == *'listeners=unavailable'* && "$triage_ss_failure" == *'followup_status=complete'* ]]; then
    pass "cPanel follow-up reports listener collection failure"
  else
    fail "cPanel follow-up reports listener collection failure"
  fi
else
  fail "cPanel follow-up behavioral tests (script missing)"
fi

CI_FILE="$ROOT/.github/workflows/ci.yml"
if [[ -f "$CI_FILE" ]] \
  && grep -Fq 'koalaman/shellcheck@sha256:2097951f02e735b613f4a34de20c40f937a6c8f18ecb170612c88c34517221fb' "$CI_FILE" \
  && grep -Fq 'persist-credentials: false' "$CI_FILE" \
  && grep -Fq 'scripts/*.sh tests/*.sh onescript' "$CI_FILE" \
  && ! grep -Fq 'apt-get install' "$CI_FILE"; then
  pass "CI pins the exact ShellCheck image"
else
  fail "CI pins the exact ShellCheck image"
fi

unsafe_hits="$(grep -HnE 'curl[[:space:]]+(-[^[:space:]]*k|--insecure)|source[[:space:]]*<\(curl|bash[[:space:]]*<\(curl' "$ROOT/onescript" "$ROOT"/scripts/*.sh 2>/dev/null || true)"
assert_eq "active scripts contain no insecure remote execution" "" "$unsafe_hits"

if [[ -f "$ROOT/SHA256SUMS" ]] && (cd "$ROOT" && sha256sum -c SHA256SUMS >/dev/null 2>&1); then
  pass "SHA256SUMS verifies"
else
  fail "SHA256SUMS verifies"
fi
for checksummed in onescript catalog.tsv "${SCRIPTS[@]}"; do
  if grep -Eq "^[0-9a-f]{64}  ${checksummed//./\\.}$" "$ROOT/SHA256SUMS"; then
    pass "SHA256SUMS covers $checksummed"
  else
    fail "SHA256SUMS covers $checksummed"
  fi
done

if [[ -f "$ROOT/README.md" ]]; then
  mapfile -t readme_lines <"$ROOT/README.md"
  for relative in "${SCRIPTS[@]}"; do
    name="${relative##*/}"
    if grep -Fq "$name" "$ROOT/README.md"; then
      pass "README catalogs $name"
    else
      fail "README catalogs $name"
    fi
  done
  for relative in "${RELEASED_SCRIPTS[@]}"; do
    name="${relative##*/}"
    expected_url="https://raw.githubusercontent.com/RomeoRaven/ONEScripts/v${VERSION}/${relative}"
    checksum="$(sha256sum "$ROOT/$relative" 2>/dev/null | awk '{print $1}')"
    case "$relative" in
      scripts/vps-profile.sh) invocation_args=' ./vps-profile.txt' ;;
      scripts/directory-sizes.sh) invocation_args=' .' ;;
      scripts/backup-freshness.sh) invocation_args=' /srv/backups' ;;
      scripts/endpoint-health.sh) invocation_args=' https://example.com/health' ;;
      scripts/tls-expiry.sh) invocation_args=' example.com:443' ;;
      scripts/log-storage.sh) invocation_args=' /var/log' ;;
      *) invocation_args='' ;;
    esac
    expected_invocation="(tmp_dir=\"\$(mktemp -d)\" && chmod 700 \"\$tmp_dir\" && trap 'rm -rf \"\$tmp_dir\"' EXIT && curl -fsSLo \"\$tmp_dir/$name\" '$expected_url' && printf '%s  %s\\n' '$checksum' \"\$tmp_dir/$name\" | sha256sum -c - && chmod 700 \"\$tmp_dir/$name\" && \"\$tmp_dir/$name\"$invocation_args)"
    invocation_indexes=()
    for readme_index in "${!readme_lines[@]}"; do
      if [[ "${readme_lines[$readme_index]}" == *"$expected_url"* ]]; then
        invocation_indexes+=("$readme_index")
      fi
    done
    if ((${#invocation_indexes[@]} == 1)); then
      invocation_index="${invocation_indexes[0]}"
    else
      invocation_index=-1
    fi
    if ((invocation_index > 0 && invocation_index + 1 < ${#readme_lines[@]})) \
      && [[ "${readme_lines[$invocation_index]}" == "$expected_invocation" ]] \
      && [[ "${readme_lines[$((invocation_index - 1))]}" == '```bash' ]] \
      && [[ "${readme_lines[$((invocation_index + 1))]}" == '```' ]]; then
      pass "README has exactly one single-line canonical fence for $name"
    else
      fail "README has exactly one single-line canonical fence for $name"
    fi
    if bash -n -c "$expected_invocation" 2>/dev/null; then
      pass "README canonical invocation parses for $name"
    else
      fail "README canonical invocation parses for $name"
    fi
  done
  mapfile -t readme_download_lines < <(grep -F -- 'curl -fsSLo ' "$ROOT/README.md" 2>/dev/null || true)
  assert_eq "README has exactly 14 standalone download invocations" "14" "${#readme_download_lines[@]}"
  checkout_heading='Version-pinned verified checkout:'
  checkout_clone='git clone --depth 1 --branch v2.1.0 https://github.com/RomeoRaven/ONEScripts.git &&'
  expected_checkout_block=$'git clone --depth 1 --branch v2.1.0 https://github.com/RomeoRaven/ONEScripts.git &&\ncd ONEScripts &&\nsha256sum -c --strict SHA256SUMS &&\n./onescript doctor'
  checkout_heading_count="$(grep -Fxc -- "$checkout_heading" "$ROOT/README.md" 2>/dev/null || true)"
  mapfile -t checkout_clone_lines < <(grep -F -- 'git clone' "$ROOT/README.md" 2>/dev/null || true)
  actual_checkout_block="$(
    awk -v heading="$checkout_heading" '
      $0 == heading { state = 1; next }
      state == 1 && $0 == "" { state = 2; next }
      state == 2 && $0 == "```bash" { state = 3; next }
      state == 3 && $0 == "```" { exit }
      state == 3 { print; next }
      state > 0 { exit }
    ' "$ROOT/README.md"
  )"
  assert_eq "README has exactly one verified-checkout heading" "1" "$checkout_heading_count"
  assert_eq "README has exactly one clone command" "1" "${#checkout_clone_lines[@]}"
  assert_eq "README clone command is the fail-closed pinned v2.1.0 form" "$checkout_clone" "${checkout_clone_lines[0]:-missing}"
  assert_eq "README verified-checkout fence is the exact canonical block" "$expected_checkout_block" "$actual_checkout_block"

  checkout_probe="$TMP/checkout-probe"
  checkout_marker="$checkout_probe/doctor-ran"
  checkout_doctor_template="$checkout_probe/onescript"
  mkdir -p "$checkout_probe/bin" "$checkout_probe/ONEScripts"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    "[[ \"\${CHECKOUT_GIT_FAIL:-0}\" == 1 ]] && exit 31" \
    'mkdir -p ONEScripts' \
    "cp \"\$CHECKOUT_DOCTOR_TEMPLATE\" ONEScripts/onescript" \
    'chmod 700 ONEScripts/onescript' >"$checkout_probe/bin/git"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    "[[ \"\${CHECKOUT_SHA_FAIL:-0}\" == 1 ]] && exit 32" \
    'exit 0' >"$checkout_probe/bin/sha256sum"
  printf '%s\n' '#!/usr/bin/env bash' "printf 'doctor-ran\\n' >\"\$CHECKOUT_MARKER\"" >"$checkout_doctor_template"
  cp "$checkout_doctor_template" "$checkout_probe/ONEScripts/onescript"
  chmod 700 "$checkout_probe/bin/git" "$checkout_probe/bin/sha256sum" "$checkout_doctor_template" "$checkout_probe/ONEScripts/onescript"
  if (cd "$checkout_probe" && CHECKOUT_GIT_FAIL=1 CHECKOUT_MARKER="$checkout_marker" CHECKOUT_DOCTOR_TEMPLATE="$checkout_doctor_template" PATH="$checkout_probe/bin:$PATH" bash -c "$actual_checkout_block") >/dev/null 2>&1; then
    fail "README verified checkout stops after clone failure"
  elif [[ ! -e "$checkout_marker" ]]; then
    pass "README verified checkout stops after clone failure"
  else
    fail "README verified checkout stops after clone failure"
  fi
  rm -rf "$checkout_probe/ONEScripts" "$checkout_marker"
  if (cd "$checkout_probe" && CHECKOUT_SHA_FAIL=1 CHECKOUT_MARKER="$checkout_marker" CHECKOUT_DOCTOR_TEMPLATE="$checkout_doctor_template" PATH="$checkout_probe/bin:$PATH" bash -c "$actual_checkout_block") >/dev/null 2>&1; then
    fail "README verified checkout stops after checksum failure"
  elif [[ ! -e "$checkout_marker" ]]; then
    pass "README verified checkout stops after checksum failure"
  else
    fail "README verified checkout stops after checksum failure"
  fi
  rm -rf "$checkout_probe/ONEScripts" "$checkout_marker"
  if (cd "$checkout_probe" && CHECKOUT_MARKER="$checkout_marker" CHECKOUT_DOCTOR_TEMPLATE="$checkout_doctor_template" PATH="$checkout_probe/bin:$PATH" bash -c "$actual_checkout_block") >/dev/null 2>&1 \
    && [[ -f "$checkout_marker" ]]; then
    pass "README verified checkout reaches doctor after successful verification"
  else
    fail "README verified checkout reaches doctor after successful verification"
  fi
  release_hold_hits="$(grep -nE 'release candidate|not part of the existing|only when that release is approved|until the v2[.]1[.]0 tag' "$ROOT/README.md" 2>/dev/null || true)"
  assert_eq "README removes v2.1.0 candidate and release-hold language" "" "$release_hold_hits"
else
  fail "README exists"
fi

legacy_files=(
  apache-check.sh basic-info.sh colors.sh colors_test.sh df-disk-check
  gcloud-init.sh os-check.sh silent-checks.sh
)
legacy_present=()
for name in "${legacy_files[@]}"; do
  [[ -e "$ROOT/$name" ]] && legacy_present+=("$name")
done
if ((${#legacy_present[@]} == 0)); then
  pass "legacy executables are absent from the active tree"
else
  fail "legacy executables are absent from the active tree (${legacy_present[*]})"
fi

if "$ROOT/tests/test-linux-modules.sh"; then
  pass "Linux module behavioral suite passes"
else
  fail "Linux module behavioral suite passes"
fi

if "$ROOT/tests/test-launcher.sh"; then
  pass "master launcher behavioral suite passes"
else
  fail "master launcher behavioral suite passes"
fi

printf '\nRESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
