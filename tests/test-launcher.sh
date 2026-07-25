#!/usr/bin/env bash
set -uo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0
TMP="$(mktemp -d)"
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

if list_output="$("$ROOT/onescript" list 2>&1)"; then
  assert_contains "launcher list includes vps-profile" "$list_output" $'vps-profile\tsystem\tyes\tVPS profile\tPrivacy-reduced VPS and cPanel profile'
  assert_contains "launcher list includes cpanel follow-up" "$list_output" $'cpanel-followup-triage\tcpanel\tyes\tcPanel follow-up triage\tFocused cPanel service, mail queue, and listener triage'
  assert_contains "launcher list includes directory sizes" "$list_output" $'directory-sizes\tstorage\tyes\tDirectory sizes\tImmediate subdirectory disk usage, largest first'
  assert_contains "launcher list includes Exim queue health" "$list_output" $'exim-queue-health\tmail\tyes\tExim queue health\tPrivacy-safe Exim queue counts'
  assert_contains "launcher list includes filesystem health" "$list_output" $'filesystem-health\tsystem\tyes\tFilesystem health\tCapacity and inode pressure without device names'
  assert_contains "launcher list includes memory pressure" "$list_output" $'memory-pressure\tsystem\tyes\tMemory pressure\tMemory, swap, load, and PSI summary'
  assert_contains "launcher list includes service health" "$list_output" $'service-health\tservices\tyes\tService health\tAggregate systemd state and failed-unit count'
  assert_contains "launcher list includes listener exposure" "$list_output" $'listener-exposure\tnetwork\tyes\tListener exposure\tAddress-free listener port and scope inventory'
  assert_contains "launcher list includes update posture" "$list_output" $'update-posture\tpackages\tyes\tUpdate posture\tCached APT or DNF update and reboot posture'
  assert_contains "launcher list includes backup freshness" "$list_output" $'backup-freshness\tbackup\tno\tBackup freshness\tNewest explicit backup artifact age'
  assert_contains "launcher list includes endpoint health" "$list_output" $'endpoint-health\tnetwork\tno\tEndpoint health\tHTTP status and latency without URL disclosure'
  assert_contains "launcher list includes TLS expiry" "$list_output" $'tls-expiry\tnetwork\tno\tTLS expiry\tTLS verification and expiry without target disclosure'
  assert_contains "launcher list includes container health" "$list_output" $'container-health\tcontainers\tyes\tContainer health\tAggregate Docker or Podman container state'
  assert_contains "launcher list includes log storage" "$list_output" $'log-storage\tstorage\tyes\tLog storage\tAllocated log-directory size without content reads'
else
  fail "launcher list command succeeds ($list_output)"
fi

if info_output="$("$ROOT/onescript" info exim-queue-health 2>&1)"; then
  assert_contains "launcher info reports module ID" "$info_output" 'module_id=exim-queue-health'
  assert_contains "launcher info reports category" "$info_output" 'category=mail'
  assert_contains "launcher info reports display name" "$info_output" 'display_name=Exim queue health'
  assert_contains "launcher info reports safe default" "$info_output" 'menu_safe=yes'
  assert_contains "launcher info reports relative path" "$info_output" 'path=scripts/exim-queue-health.sh'
  assert_contains "launcher info reports requirements" "$info_output" 'requirements=Bash 4+, Exim; exiqgrep recommended'
  assert_contains "launcher info reports description" "$info_output" 'description=Privacy-safe Exim queue counts'
else
  fail "launcher info command succeeds ($info_output)"
fi

eof_fixture="$TMP/eof-fixture"
mkdir -p "$eof_fixture/scripts"
cp "$ROOT/onescript" "$eof_fixture/onescript"
cat >"$eof_fixture/scripts/eof-probe.sh" <<'EOF'
#!/usr/bin/env bash
printf 'eof_probe_output\n'
EOF
chmod 700 "$eof_fixture/onescript" "$eof_fixture/scripts/eof-probe.sh"
printf '%s\n' '# id	category	display_name	description	requirements	path	menu_safe' >"$eof_fixture/catalog.tsv"
printf '%s' $'eof-probe\ttest\tEOF probe\tFinal row without newline\tBash\tscripts/eof-probe.sh\tyes' >>"$eof_fixture/catalog.tsv"
(cd "$eof_fixture" && sha256sum onescript catalog.tsv scripts/eof-probe.sh >SHA256SUMS)
if eof_output="$("$eof_fixture/onescript" list 2>&1)"; then eof_status=0; else eof_status=$?; fi
assert_eq "list accepts a final catalog row without a newline" "0" "$eof_status"
assert_contains "list includes a final catalog row without a newline" "$eof_output" $'eof-probe\ttest\tyes\tEOF probe'
if eof_output="$("$eof_fixture/onescript" info eof-probe 2>&1)"; then eof_status=0; else eof_status=$?; fi
assert_eq "info loads a final catalog row without a newline" "0" "$eof_status"
assert_contains "info reports a final catalog row without a newline" "$eof_output" 'module_id=eof-probe'
if eof_output="$("$eof_fixture/onescript" run eof-probe 2>&1)"; then eof_status=0; else eof_status=$?; fi
assert_eq "run loads a final catalog row without a newline" "0" "$eof_status"
assert_contains "run executes a final catalog row without a newline" "$eof_output" 'eof_probe_output'
if eof_output="$("$eof_fixture/onescript" doctor 2>&1)"; then eof_status=0; else eof_status=$?; fi
assert_eq "doctor verifies a final catalog row without a newline" "0" "$eof_status"
assert_contains "doctor counts a final catalog row without a newline" "$eof_output" 'modules=1'
assert_contains "doctor checksum-covers a final catalog row without a newline" "$eof_output" 'checksums=ok'

fixture="$TMP/run-fixture"
mkdir -p "$fixture/scripts"
cp "$ROOT/onescript" "$fixture/onescript"
cat >"$fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
argument-probe	test	Argument probe	Argument forwarding probe	Bash	scripts/argument-probe.sh	yes
EOF
cat >"$fixture/scripts/argument-probe.sh" <<'EOF'
#!/usr/bin/env bash
printf 'argc=%s\n' "$#"
for arg in "$@"; do printf 'arg=%s\n' "$arg"; done
exit 7
EOF
chmod 700 "$fixture/onescript" "$fixture/scripts/argument-probe.sh"
sentinel="$TMP/injected"
if run_output="$("$fixture/onescript" run argument-probe -- 'hello world' "\$(touch $sentinel)" 2>&1)"; then
  run_status=0
else
  run_status=$?
fi
assert_eq "launcher run preserves module exit status" "7" "$run_status"
assert_contains "launcher run forwards argument count" "$run_output" 'argc=2'
assert_contains "launcher run preserves spaces in arguments" "$run_output" 'arg=hello world'
assert_contains "launcher run passes shell syntax literally" "$run_output" "arg=\$(touch $sentinel)"
if [[ ! -e "$sentinel" ]]; then
  pass "launcher run does not evaluate module arguments"
else
  fail "launcher run does not evaluate module arguments"
fi

linked_parent_fixture="$TMP/linked-parent-fixture"
linked_parent_target="$TMP/linked-parent-target"
linked_parent_sentinel="$TMP/linked-parent-ran"
mkdir -p "$linked_parent_fixture" "$linked_parent_target"
cp "$ROOT/onescript" "$linked_parent_fixture/onescript"
cat >"$linked_parent_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe	test	Linked parent probe	Linked module-directory probe	Bash	scripts/probe.sh	yes
EOF
cat >"$linked_parent_target/probe.sh" <<EOF
#!/usr/bin/env bash
touch "$linked_parent_sentinel"
EOF
chmod 700 "$linked_parent_fixture/onescript" "$linked_parent_target/probe.sh"
ln -s "$linked_parent_target" "$linked_parent_fixture/scripts"
(
  cd "$linked_parent_fixture" || exit 1
  sha256sum onescript catalog.tsv scripts/probe.sh >SHA256SUMS
)
if "$linked_parent_fixture/onescript" run probe >/dev/null 2>&1; then linked_parent_status=0; else linked_parent_status=$?; fi
assert_eq "run rejects a linked module directory" "1" "$linked_parent_status"
if [[ ! -e "$linked_parent_sentinel" ]]; then
  pass "linked module directories cannot route execution outside the package"
else
  fail "linked module directories cannot route execution outside the package"
fi
if linked_parent_output="$("$linked_parent_fixture/onescript" doctor 2>&1)"; then linked_parent_status=0; else linked_parent_status=$?; fi
assert_eq "doctor rejects a linked module directory" "1" "$linked_parent_status"
assert_contains "doctor reports linked module directories as file failures" "$linked_parent_output" 'module_files=failed'

manifest_fixture="$TMP/manifest-fixture"
mkdir -p "$manifest_fixture/scripts"
cp "$ROOT/onescript" "$manifest_fixture/onescript"
cat >"$manifest_fixture/scripts/probe.sh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod 700 "$manifest_fixture/onescript" "$manifest_fixture/scripts/probe.sh"

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe	test	Probe one	First probe	Bash	scripts/probe.sh	yes
probe	test	Probe two	SECRET_DUPLICATE_CANARY	Bash	scripts/other.sh	yes
EOF
if manifest_output="$("$manifest_fixture/onescript" list 2>&1)"; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects duplicate module IDs" "1" "$manifest_status"
assert_contains "catalog reports a generic validation error" "$manifest_output" 'ERROR: invalid catalog'
if [[ "$manifest_output" != *'SECRET_DUPLICATE_CANARY'* ]]; then
  pass "catalog errors do not echo manifest content"
else
  fail "catalog errors do not echo manifest content"
fi

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe-a	test	Probe A	First probe	Bash	scripts/probe.sh	yes
probe-b	test	Probe B	Second probe	Bash	scripts/probe.sh	yes
EOF
if "$manifest_fixture/onescript" list >/dev/null 2>&1; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects duplicate module paths" "1" "$manifest_status"

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe	test	Probe	Traversal probe	Bash	scripts/../probe.sh	yes
EOF
if "$manifest_fixture/onescript" list >/dev/null 2>&1; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects paths outside scripts" "1" "$manifest_status"

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe	test	Probe	Unsafe default flag	Bash	scripts/probe.sh	maybe
EOF
if "$manifest_fixture/onescript" list >/dev/null 2>&1; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects invalid safe-default flags" "1" "$manifest_status"

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
Probe_ID	test	Probe	Invalid module identifier	Bash	scripts/probe.sh	yes
EOF
if "$manifest_fixture/onescript" list >/dev/null 2>&1; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects invalid module IDs" "1" "$manifest_status"

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe	test		Missing display name	Bash	scripts/probe.sh	yes
EOF
if "$manifest_fixture/onescript" list >/dev/null 2>&1; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects missing display names" "1" "$manifest_status"

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe	test	Probe	Missing requirements		scripts/probe.sh	yes
EOF
if "$manifest_fixture/onescript" list >/dev/null 2>&1; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects missing requirements" "1" "$manifest_status"

cat >"$manifest_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
probe	test	Probe	Extra field	Bash	scripts/probe.sh	yes	SECRET_EXTRA_CANARY
EOF
if "$manifest_fixture/onescript" list >/dev/null 2>&1; then manifest_status=0; else manifest_status=$?; fi
assert_eq "catalog rejects rows with extra fields" "1" "$manifest_status"

batch_fixture="$TMP/batch-fixture"
mkdir -p "$batch_fixture/scripts"
cp "$ROOT/onescript" "$batch_fixture/onescript"
cat >"$batch_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
safe-pass	test	Safe pass	Successful safe module	Bash	scripts/safe-pass.sh	yes
safe-fail	test	Safe fail	Failing safe module	Bash	scripts/safe-fail.sh	yes
safe-after	test	Safe after	Module after a failure	Bash	scripts/safe-after.sh	yes
safe-fail-later	test	Later failure	Second failing module	Bash	scripts/safe-fail-later.sh	yes
needs-args	test	Needs arguments	Module requiring arguments	Bash	scripts/needs-args.sh	no
EOF
cat >"$batch_fixture/scripts/safe-pass.sh" <<'EOF'
#!/usr/bin/env bash
[[ -z "${BATCH_SENTINEL:-}" ]] || touch "$BATCH_SENTINEL"
printf 'safe_pass_output\n'
EOF
cat >"$batch_fixture/scripts/safe-fail.sh" <<'EOF'
#!/usr/bin/env bash
printf 'safe_fail_output\n'
exit 7
EOF
cat >"$batch_fixture/scripts/safe-after.sh" <<'EOF'
#!/usr/bin/env bash
printf 'safe_after_output\n'
EOF
cat >"$batch_fixture/scripts/safe-fail-later.sh" <<'EOF'
#!/usr/bin/env bash
printf 'safe_fail_later_output\n'
exit 9
EOF
cat >"$batch_fixture/scripts/needs-args.sh" <<'EOF'
#!/usr/bin/env bash
if (($# > 0)); then
  touch "$1"
else
  touch "${BATCH_SENTINEL:?}"
fi
EOF
chmod 700 "$batch_fixture/onescript" "$batch_fixture/scripts/"*.sh
if batch_output="$("$batch_fixture/onescript" batch safe-pass safe-fail safe-after 2>&1)"; then batch_status=0; else batch_status=$?; fi
assert_eq "batch returns the first nonzero module status" "7" "$batch_status"
assert_contains "batch runs the first selected module" "$batch_output" 'safe_pass_output'
assert_contains "batch continues after a module failure" "$batch_output" 'safe_fail_output'
assert_contains "batch runs modules selected after a failure" "$batch_output" 'safe_after_output'
assert_contains "batch labels module boundaries" "$batch_output" '=== safe-pass ==='
if batch_output="$("$batch_fixture/onescript" batch safe-fail safe-fail-later 2>&1)"; then batch_status=0; else batch_status=$?; fi
assert_eq "batch preserves the first of multiple failures" "7" "$batch_status"
assert_contains "batch still runs later failing modules" "$batch_output" 'safe_fail_later_output'
unsafe_sentinel="$TMP/unsafe-batch-ran"
if BATCH_SENTINEL="$unsafe_sentinel" "$batch_fixture/onescript" batch needs-args >/dev/null 2>&1; then batch_status=0; else batch_status=$?; fi
assert_eq "batch rejects modules without safe defaults" "2" "$batch_status"
if [[ ! -e "$unsafe_sentinel" ]]; then
  pass "batch does not run unsafe-default modules"
else
  fail "batch does not run unsafe-default modules"
fi
explicit_sentinel="$TMP/explicit-module-ran"
if "$batch_fixture/onescript" run needs-args -- "$explicit_sentinel" >/dev/null 2>&1; then cli_status=0; else cli_status=$?; fi
assert_eq "run can call modules without safe defaults" "0" "$cli_status"
if [[ -e "$explicit_sentinel" ]]; then
  pass "run supplies explicit arguments to non-menu modules"
else
  fail "run supplies explicit arguments to non-menu modules"
fi
preflight_sentinel="$TMP/batch-preflight-ran"
if BATCH_SENTINEL="$preflight_sentinel" "$batch_fixture/onescript" batch safe-pass missing-module >/dev/null 2>&1; then batch_status=0; else batch_status=$?; fi
assert_eq "batch rejects an invalid selection before execution" "1" "$batch_status"
if [[ ! -e "$preflight_sentinel" ]]; then
  pass "batch preflights every selection before running modules"
else
  fail "batch preflights every selection before running modules"
fi

doctor_fixture="$TMP/doctor-fixture"
mkdir -p "$doctor_fixture/scripts"
cp "$ROOT/onescript" "$doctor_fixture/onescript"
cat >"$doctor_fixture/catalog.tsv" <<'EOF'
# id	category	display_name	description	requirements	path	menu_safe
doctor-probe	test	Doctor probe	Doctor verification probe	Bash	scripts/doctor-probe.sh	yes
EOF
cat >"$doctor_fixture/scripts/doctor-probe.sh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod 700 "$doctor_fixture/onescript" "$doctor_fixture/scripts/doctor-probe.sh"
(cd "$doctor_fixture" && sha256sum onescript catalog.tsv scripts/doctor-probe.sh >SHA256SUMS)
if doctor_output="$("$doctor_fixture/onescript" doctor 2>&1)"; then doctor_status=0; else doctor_status=$?; fi
assert_eq "doctor accepts a complete valid installation" "0" "$doctor_status"
assert_contains "doctor validates catalog" "$doctor_output" 'catalog=ok'
assert_contains "doctor counts modules" "$doctor_output" 'modules=1'
assert_contains "doctor validates module files" "$doctor_output" 'module_files=ok'
assert_contains "doctor validates checksums" "$doctor_output" 'checksums=ok'

cp "$doctor_fixture/onescript" "$doctor_fixture/onescript.clean"
printf '\n# checksum probe\n' >>"$doctor_fixture/onescript"
if doctor_output="$("$doctor_fixture/onescript" doctor 2>&1)"; then doctor_status=0; else doctor_status=$?; fi
assert_eq "doctor detects launcher changes" "1" "$doctor_status"
assert_contains "doctor checksum-covers the launcher" "$doctor_output" 'checksums=failed'
mv "$doctor_fixture/onescript.clean" "$doctor_fixture/onescript"

cp "$doctor_fixture/catalog.tsv" "$doctor_fixture/catalog.tsv.clean"
printf '# checksum probe\n' >>"$doctor_fixture/catalog.tsv"
if doctor_output="$("$doctor_fixture/onescript" doctor 2>&1)"; then doctor_status=0; else doctor_status=$?; fi
assert_eq "doctor detects catalog changes" "1" "$doctor_status"
assert_contains "doctor checksum-covers the catalog" "$doctor_output" 'checksums=failed'
mv "$doctor_fixture/catalog.tsv.clean" "$doctor_fixture/catalog.tsv"

chmod 600 "$doctor_fixture/scripts/doctor-probe.sh"
if doctor_output="$("$doctor_fixture/onescript" doctor 2>&1)"; then doctor_status=0; else doctor_status=$?; fi
assert_eq "doctor rejects non-executable modules" "1" "$doctor_status"
assert_contains "doctor reports non-executable modules" "$doctor_output" 'module_files=failed'
chmod 700 "$doctor_fixture/scripts/doctor-probe.sh"

mv "$doctor_fixture/scripts/doctor-probe.sh" "$doctor_fixture/doctor-probe.real"
if doctor_output="$("$doctor_fixture/onescript" doctor 2>&1)"; then doctor_status=0; else doctor_status=$?; fi
assert_eq "doctor rejects missing modules" "1" "$doctor_status"
assert_contains "doctor reports missing modules" "$doctor_output" 'module_files=failed'
mv "$doctor_fixture/doctor-probe.real" "$doctor_fixture/scripts/doctor-probe.sh"

mv "$doctor_fixture/scripts/doctor-probe.sh" "$doctor_fixture/doctor-probe.real"
ln -s "$doctor_fixture/doctor-probe.real" "$doctor_fixture/scripts/doctor-probe.sh"
(cd "$doctor_fixture" && sha256sum onescript catalog.tsv scripts/doctor-probe.sh >SHA256SUMS)
if "$doctor_fixture/onescript" run doctor-probe >/dev/null 2>&1; then doctor_status=0; else doctor_status=$?; fi
assert_eq "run rejects final-component module symlinks" "1" "$doctor_status"
if doctor_output="$("$doctor_fixture/onescript" doctor 2>&1)"; then doctor_status=0; else doctor_status=$?; fi
assert_eq "doctor rejects final-component module symlinks" "1" "$doctor_status"
assert_contains "doctor reports linked module files" "$doctor_output" 'module_files=failed'
rm "$doctor_fixture/scripts/doctor-probe.sh"
mv "$doctor_fixture/doctor-probe.real" "$doctor_fixture/scripts/doctor-probe.sh"
(cd "$doctor_fixture" && sha256sum onescript catalog.tsv scripts/doctor-probe.sh >SHA256SUMS)

printf '\n# corruption\n' >>"$doctor_fixture/scripts/doctor-probe.sh"
if doctor_output="$("$doctor_fixture/onescript" doctor 2>&1)"; then doctor_status=0; else doctor_status=$?; fi
assert_eq "doctor rejects checksum mismatches" "1" "$doctor_status"
assert_contains "doctor reports checksum failure generically" "$doctor_output" 'checksums=failed'
if [[ "$doctor_output" != *'FAILED'* && "$doctor_output" != *"$doctor_fixture"* ]]; then
  pass "doctor suppresses raw checksum errors and local paths"
else
  fail "doctor suppresses raw checksum errors and local paths"
fi

if menu_output="$("$ROOT/onescript" menu 2>&1)"; then menu_status=0; else menu_status=$?; fi
assert_eq "menu rejects non-interactive use" "2" "$menu_status"
assert_contains "menu explains terminal requirement" "$menu_output" 'ERROR: menu requires an interactive terminal'

if command -v script >/dev/null 2>&1; then
  if menu_output="$(printf '1\nq\n' | script -qefc "$batch_fixture/onescript menu" /dev/null 2>&1)"; then menu_status=0; else menu_status=$?; fi
  assert_eq "menu runs in an interactive terminal" "0" "$menu_status"
  assert_contains "menu displays safe modules" "$menu_output" '1) Safe pass [safe-pass]'
  assert_contains "menu executes a selected module" "$menu_output" 'safe_pass_output'
  if [[ "$menu_output" != *'needs-args'* ]]; then
    pass "menu omits modules without safe defaults"
  else
    fail "menu omits modules without safe defaults"
  fi
  if menu_output="$(printf 'q\n' | script -qefc "$batch_fixture/onescript" /dev/null 2>&1)"; then menu_status=0; else menu_status=$?; fi
  assert_eq "no-command interactive use opens the menu" "0" "$menu_status"
  assert_contains "no-command interactive menu displays modules" "$menu_output" 'ONEScripts modules'
  if menu_output="$(printf '08\nq\n' | script -qefc "$batch_fixture/onescript menu" /dev/null 2>&1)"; then menu_status=0; else menu_status=$?; fi
  assert_eq "menu handles leading-zero selections without crashing" "0" "$menu_status"
  assert_contains "menu rejects out-of-range leading-zero selections" "$menu_output" 'Invalid selection.'
else
  fail "interactive menu test prerequisite is available"
fi

if help_output="$("$ROOT/onescript" --help 2>&1)"; then cli_status=0; else cli_status=$?; fi
assert_eq "help succeeds" "0" "$cli_status"
assert_contains "help documents menu" "$help_output" 'menu'
assert_contains "help documents batch" "$help_output" 'batch MODULE_ID...'
assert_contains "help documents doctor" "$help_output" 'doctor'
if "$ROOT/onescript" --help extra >/dev/null 2>&1; then cli_status=0; else cli_status=$?; fi
assert_eq "help rejects extra arguments" "2" "$cli_status"
if version_output="$("$ROOT/onescript" --version 2>&1)"; then cli_status=0; else cli_status=$?; fi
assert_eq "version succeeds" "0" "$cli_status"
assert_eq "version reports the launcher release" "2.1.0" "$version_output"
if "$ROOT/onescript" --version extra >/dev/null 2>&1; then cli_status=0; else cli_status=$?; fi
assert_eq "version rejects extra arguments" "2" "$cli_status"
if "$ROOT/onescript" >/dev/null 2>&1; then cli_status=0; else cli_status=$?; fi
assert_eq "no-command non-interactive use is an invalid invocation" "2" "$cli_status"
if "$ROOT/onescript" info missing-module >/dev/null 2>&1; then cli_status=0; else cli_status=$?; fi
assert_eq "info reports unknown modules as collection failures" "1" "$cli_status"
if "$ROOT/onescript" run exim-queue-health unexpected-argument >/dev/null 2>&1; then cli_status=0; else cli_status=$?; fi
assert_eq "run requires the argument separator" "2" "$cli_status"

printf '\nRESULT: %d passed, %d failed\n' "$PASS" "$FAIL"
(( FAIL == 0 ))
