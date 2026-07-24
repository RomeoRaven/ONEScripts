#!/usr/bin/env bash
# Read-only VPS/cPanel profile collector for sharing with an administrator or agent.
# It does not intentionally collect hostnames, domains, email content, config
# contents, credentials, public IP addresses, machine IDs, UUIDs, or serials.

set -u
set -o pipefail
export LC_ALL=C
umask 077

VERSION="2.0.0"

usage() {
  printf '%s\n' \
    'Usage: vps-profile.sh [OUTPUT_FILE]' \
    '' \
    'Collect a read-only, privacy-reduced VPS/cPanel system profile.' \
    'If OUTPUT_FILE is omitted, a timestamped file is created locally.' \
    '' \
    'Options:' \
    '  -h, --help Show this help' \
    '  --version  Print the script version'
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  --version) printf '%s\n' "$VERSION"; exit 0 ;;
  -*) printf 'ERROR: unsupported option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac
if (($# > 1)); then
  printf 'ERROR: only one output file may be supplied\n' >&2
  exit 2
fi

OUT="${1:-vps-profile-$(date -u +%Y%m%dT%H%M%SZ).txt}"
OUT_DIR="$(dirname -- "$OUT")"
OUT_BASE="$(basename -- "$OUT")"
if [[ ! -d "$OUT_DIR" ]]; then
  printf 'ERROR: output directory does not exist: %s\n' "$OUT_DIR" >&2
  exit 1
fi
if [[ -e "$OUT" || -L "$OUT" ]]; then
  printf 'ERROR: output file must be a new regular file: %s\n' "$OUT" >&2
  exit 1
fi
if ! TMP_OUT="$(mktemp "$OUT_DIR/.${OUT_BASE}.tmp.XXXXXXXXXX")"; then
  printf 'ERROR: cannot create a secure temporary output file in: %s\n' "$OUT_DIR" >&2
  exit 1
fi
trap '[[ -n "${TMP_OUT:-}" ]] && rm -f -- "$TMP_OUT"' EXIT
exec 3>"$TMP_OUT"
exec 4>&2

redact() {
  sed -E \
    -e 's#\.(service|socket|target|timer|mount|path|slice|scope)([[:space:]:,;=/]|$)#<UNIT_\1>\2#g' \
    -e 's/(Primary host name).*/\1 <HOSTNAME>/g' \
    -e 's/[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}/<UUID>/g' \
    -e 's#(^|[^[:xdigit:]])[[:xdigit:]]{32}([^[:xdigit:]]|$)#\1<MACHINE_ID>\2#g' \
    -e 's#([Ss][Ee][Rr][Ii][Aa][Ll][[:space:]]+[Ii][Ss][[:space:]]+)[[:alnum:]._-]+#\1<SERIAL>#g' \
    -e 's#([Ss][Ee][Rr][Ii][Aa][Ll]([[:space:]_-]+[Nn][Uu][Mm][Bb][Ee][Rr])?[[:space:]]*[:=@/_-][[:space:]]*)[[:alnum:]._-]+#\1<SERIAL>#g' \
    -e 's/[[:alnum:]_.%+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}/<EMAIL>/g' \
    -e 's/^fs\.file-max=/<KEY_FS_FILE_MAX>=/' \
    -e 's/^net\.core\.somaxconn=/<KEY_NET_CORE_SOMAXCONN>=/' \
    -e 's/^vm\.swappiness=/<KEY_VM_SWAPPINESS>=/' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})\.([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})\.([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's#(^|[^[:alnum:]_.-])(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})([^[:alnum:]_.-]|$)#\1<DOMAIN>\4#g' \
    -e 's#^(([[:alnum:]_-]+\.)+[[:alpha:]]{2,})$#<DOMAIN>#g' \
    -e 's/([0-9]{1,3}\.){3}[0-9]{1,3}/<IPv4>/g' \
    -e 's/\[[0-9A-Fa-f:]+\]/[<IPv6>]/g' \
    -e 's#(^|[^[:xdigit:]:])(([[:xdigit:]]{0,4}:){1,7}:[[:xdigit:]]{0,4})([^[:xdigit:]:]|$)#\1<IPv6>\4#g' \
    -e 's#(^|[^[:xdigit:]:])(([[:xdigit:]]{1,4}:){4,7}[[:xdigit:]]{1,4})([^[:xdigit:]:]|$)#\1<IPv6>\4#g' \
    -e 's#/home/[^/[:space:]]+#/home/<USER>#g' \
    -e 's/(pid=)[0-9]+/\1<PID>/g' \
    -e 's/^<KEY_FS_FILE_MAX>=/fs.file-max=/' \
    -e 's/^<KEY_NET_CORE_SOMAXCONN>=/net.core.somaxconn=/' \
    -e 's/^<KEY_VM_SWAPPINESS>=/vm.swappiness=/' \
    -e 's/<UNIT_([[:alpha:]]+)>/.\1/g'
}

exec > >(redact | tee /dev/fd/3) 2>&1
OUTPUT_PIPE_PID=$!

section() {
  printf '\n===== %s =====\n' "$1"
}

run() {
  local label="$1"
  shift
  printf '\n-- %s --\n' "$label"
  "$@" || printf '[unavailable or exited nonzero: %s]\n' "$label"
}

run_shell() {
  local label="$1" code="$2"
  printf '\n-- %s --\n' "$label"
  bash -o pipefail -c "$code" || printf '[unavailable or exited nonzero: %s]\n' "$label"
}

command_path() {
  command -v "$1" 2>/dev/null || true
}

section "COLLECTOR"
printf 'collector_version=1\n'
printf 'generated_utc=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
printf 'running_as_root=%s\n' "$([[ ${EUID:-$(id -u)} -eq 0 ]] && echo yes || echo no)"
printf 'output_file=%s\n' "$OUT"
printf 'privacy=hostname/IP/domain/email/queue-content/config-content/credentials omitted\n'

section "OPERATING SYSTEM"
if [[ -r /etc/os-release ]]; then
  run_shell "OS release" "grep -E '^(NAME|VERSION|VERSION_ID|ID|ID_LIKE|PLATFORM_ID)=' /etc/os-release"
elif [[ -r /etc/redhat-release ]]; then
  run "Red Hat release" sed -n '1,3p' /etc/redhat-release
fi
printf 'kernel=%s\n' "$(uname -r)"
printf 'architecture=%s\n' "$(uname -m)"
printf 'word_size=%s\n' "$(getconf LONG_BIT 2>/dev/null || echo unknown)"
printf 'shell=%s\n' "${BASH_VERSION:-unknown}"
printf 'timezone=%s\n' "$(date +%Z 2>/dev/null || echo unknown)"
if command -v systemd-detect-virt >/dev/null 2>&1; then
  printf 'virtualization=%s\n' "$(systemd-detect-virt 2>/dev/null || echo none)"
fi
for f in /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name; do
  [[ -r "$f" ]] && printf '%s=%s\n' "$(basename "$f")" "$(tr -d '\n' < "$f")"
done

section "CPU, MEMORY, LOAD"
if command -v lscpu >/dev/null 2>&1; then
  run_shell "CPU summary" "lscpu | grep -E '^(Architecture|CPU\(s\)|On-line CPU|Model name|Thread|Core|Socket|Virtualization):'"
else
  printf 'cpu_count=%s\n' "$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo unknown)"
fi
run "Memory" free -h
run "Uptime and load" uptime
printf 'open_file_limit=%s\n' "$(ulimit -n 2>/dev/null || echo unknown)"

section "FILESYSTEMS"
if df -h --output=target,fstype,size,used,avail,pcent >/dev/null 2>&1; then
  run_shell "Filesystem capacity (device names omitted)" "df -h -x tmpfs -x devtmpfs --output=target,fstype,size,used,avail,pcent"
  run_shell "Filesystem inodes (device names omitted)" "df -x tmpfs -x devtmpfs --output=target,itotal,iused,iavail,ipcent"
else
  run_shell "Filesystem capacity fallback" "df -hP | awk 'NR==1{print \"MOUNT SIZE USED AVAIL USE%\"; next} {print \$6,\$2,\$3,\$4,\$5}'"
  run_shell "Filesystem inode fallback" "df -iP | awk 'NR==1{print \"MOUNT INODES IUSED IFREE IUSE%\"; next} {print \$6,\$2,\$3,\$4,\$5}'"
fi
if command -v lsblk >/dev/null 2>&1; then
  run "Block layout (serials/UUIDs omitted)" lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
fi

section "PACKAGE AND INIT TOOLING"
for c in rpm dnf yum apt-get dpkg systemctl service; do
  p="$(command_path "$c")"
  [[ -n "$p" ]] && printf '%s=%s\n' "$c" "$p"
done
if command -v rpm >/dev/null 2>&1; then
  printf 'installed_rpm_count=%s\n' "$(rpm -qa 2>/dev/null | wc -l)"
  run_shell "Relevant RPM versions" "rpm -qa --qf '%{NAME} %{VERSION}-%{RELEASE}\n' 2>/dev/null | grep -E '^(cpanel|ea-apache24 |ea-nginx |ea-php[0-9]{2}-php-cli |MariaDB-server |mysql-community-server )' | sort || true"
elif command -v dpkg-query >/dev/null 2>&1; then
  printf 'installed_deb_count=%s\n' "$(dpkg-query -W -f='${binary:Package}\n' 2>/dev/null | wc -l)"
fi
if command -v systemctl >/dev/null 2>&1; then
  printf '\n-- systemd --\n'
  if systemd_version="$(systemctl --version 2>/dev/null)"; then
    printf '%s\n' "${systemd_version%%$'\n'*}"
    systemd_state="$(systemctl is-system-running 2>/dev/null)"
    if [[ -n "$systemd_state" ]]; then
      printf '%s\n' "$systemd_state"
    else
      printf '[unavailable or exited nonzero: systemd]\n'
    fi
  else
    printf '[unavailable or exited nonzero: systemd]\n'
  fi
  run_shell "Failed systemd units" "systemctl --failed --no-legend --no-pager 2>/dev/null | awk '{print \$1,\$2,\$3,\$4}'"
fi

section "CPANEL/WHM"
if [[ -x /usr/local/cpanel/cpanel ]]; then
  run "cPanel version" /usr/local/cpanel/cpanel -V
elif [[ -r /usr/local/cpanel/version ]]; then
  run "cPanel version file" sed -n '1p' /usr/local/cpanel/version
else
  printf 'cpanel=not_detected\n'
fi
if [[ -x /usr/local/cpanel/bin/rebuild_phpconf ]]; then
  run "cPanel PHP handler configuration" /usr/local/cpanel/bin/rebuild_phpconf --current
fi
for svc in cpsrvd exim httpd mysql dovecot named; do
  helper="/usr/local/cpanel/scripts/restartsrv_${svc}"
  if [[ -x "$helper" ]]; then
    printf '\n-- cPanel service status: %s --\n' "$svc"
    if command -v timeout >/dev/null 2>&1; then
      timeout 15 "$helper" --status || true
    else
      "$helper" --status || true
    fi
  fi
done

section "MAIL"
EXIM_BIN="$(command_path exim)"
[[ -z "$EXIM_BIN" && -x /usr/sbin/exim ]] && EXIM_BIN=/usr/sbin/exim
if [[ -n "$EXIM_BIN" ]]; then
  run_shell "Exim version/build summary" "'$EXIM_BIN' -bV 2>&1 | sed -n '/^Exim version/,\$p' | sed -n '1,12p'"
  run "Exim queue count only" "$EXIM_BIN" -bpc
  printf '\n-- Exim frozen queue count only --\n'
  if queue_output="$($EXIM_BIN -bp 2>/dev/null)"; then
    awk '/(^|[[:space:]])\*\*\* frozen \*\*\*([[:space:]]|$)/{count++} END{print count+0}' <<<"$queue_output"
  else
    printf '[unavailable or exited nonzero: Exim frozen queue count only]\n'
  fi
else
  printf 'exim=not_detected\n'
fi
DOVECOT_BIN="$(command_path dovecot)"
[[ -z "$DOVECOT_BIN" && -x /usr/sbin/dovecot ]] && DOVECOT_BIN=/usr/sbin/dovecot
if [[ -n "$DOVECOT_BIN" ]]; then
  run_shell "Dovecot version" "'$DOVECOT_BIN' --version 2>&1 | sed -n '1,2p'"
fi
SPAMASSASSIN_BIN="$(command_path spamassassin)"
if [[ -n "$SPAMASSASSIN_BIN" ]]; then
  run_shell "SpamAssassin version" "'$SPAMASSASSIN_BIN' --version 2>&1 | sed -n '1,3p'"
fi

section "WEB, PHP, DATABASE, DNS"
for c in apachectl httpd nginx; do
  p="$(command_path "$c")"
  [[ -n "$p" ]] && run_shell "$c version" "'$p' -v 2>&1 | sed -n '1,3p'"
done
if [[ -x /usr/local/lsws/bin/lshttpd ]]; then
  run_shell "LiteSpeed version" "/usr/local/lsws/bin/lshttpd -v 2>&1 | sed -n '1,3p'"
fi
if command -v php >/dev/null 2>&1; then
  run_shell "Default PHP" "php -v 2>&1 | sed -n '1,3p'"
fi
printf '\n-- Installed cPanel PHP CLIs --\n'
php_found=0
for p in /opt/cpanel/ea-php*/root/usr/bin/php; do
  [[ -x "$p" ]] || continue
  php_found=1
  printf '%s: ' "$p"
  "$p" -r 'printf("%s %s\n", PHP_VERSION, PHP_SAPI);' 2>/dev/null || true
done
[[ $php_found -eq 0 ]] && printf 'none detected\n'
for c in mariadb mysql; do
  p="$(command_path "$c")"
  [[ -n "$p" ]] && run_shell "$c client version" "'$p' --version 2>&1 | sed -n '1p'"
done
for c in named unbound; do
  p="$(command_path "$c")"
  [[ -n "$p" ]] && run_shell "$c version" "'$p' -v 2>&1 | sed -n '1,2p'"
done

section "SECURITY AND NETWORK CAPABILITIES"
if command -v getenforce >/dev/null 2>&1; then run "SELinux mode" getenforce; fi
if command -v sestatus >/dev/null 2>&1; then run_shell "SELinux summary" "sestatus 2>&1 | sed -n '1,8p'"; fi
for c in csf firewall-cmd nft iptables fail2ban-client; do
  p="$(command_path "$c")"
  [[ -n "$p" ]] && printf '%s=%s\n' "$c" "$p"
done
if command -v ss >/dev/null 2>&1; then
  run_shell "Listening protocol/port/process (addresses omitted)" "ss -H -lntup 2>/dev/null | awk '{port=\$5; sub(/^.*:/,\"\",port); proc=\"unknown\"; n=split(\$0,a,\"users:\"); if (n>1) {p=a[2]; q=index(p,\"\\\"\"); if (q) {p=substr(p,q+1); q=index(p,\"\\\"\"); if (q) proc=substr(p,1,q-1)}} print \$1,\"port=\" port,\"process=\" proc}' | sort -u"
fi
run_shell "Selected kernel limits" "sysctl -n fs.file-max net.core.somaxconn vm.swappiness 2>/dev/null | awk 'NR==1{print \"fs.file-max=\"\$0} NR==2{print \"net.core.somaxconn=\"\$0} NR==3{print \"vm.swappiness=\"\$0}'"

section "CONTAINERS"
for c in docker podman; do
  p="$(command_path "$c")"
  [[ -n "$p" ]] || continue
  run_shell "$c version" "'$p' --version 2>&1 | sed -n '1,2p'"
  run_shell "$c running container count" "'$p' ps -q 2>/dev/null | wc -l"
done

section "AVAILABLE ADMIN COMMANDS"
for c in bash curl wget jq python3 perl git rsync tar gzip unzip screen tmux journalctl ss lsof strace dig host; do
  p="$(command_path "$c")"
  printf '%-18s %s\n' "$c" "${p:-missing}"
done

section "END"
printf 'collector_status=complete\n'
printf 'Share the complete output file; it is designed to omit secrets and message contents.\n'

exec 1>&-
exec 2>&-
wait "$OUTPUT_PIPE_PID"
output_status=$?
exec 3>&-
if (( output_status != 0 )); then
  printf 'ERROR: output filtering failed\n' >&4
  exit "$output_status"
fi
if ! ln -T -- "$TMP_OUT" "$OUT"; then
  printf 'ERROR: output path appeared before finalization: %s\n' "$OUT" >&4
  exit 1
fi
if ! rm -f -- "$TMP_OUT"; then
  printf 'ERROR: could not remove temporary output link: %s\n' "$TMP_OUT" >&4
  exit 1
fi
TMP_OUT=""
trap - EXIT
exec 4>&-
exit 0
