# ONEScripts

Independent, reviewed Bash scripts for occasional Linux, VPS, cPanel, and system checks.

Each script is standalone: download only the check you need, verify its checksum, and run it with one copyable command. No shared library or repository clone is required on the target system.

## Safety contract

- Active scripts are read-only checks. They do not install packages, restart services, delete mail, modify firewall rules, or rewrite configuration.
- Scripts do not intentionally display credentials, message contents, machine identifiers, or unredacted public network addresses.
- Remote commands download a version-tagged file, verify SHA-256, and execute only after verification succeeds.
- Never use `curl -k`, `--insecure`, or an unverified `curl | bash` pipeline.
- Run with root privileges only when a check needs complete service, process, or mail-queue visibility.

## Script catalog

### `vps-profile.sh`

Collects a privacy-reduced profile covering OS, resources, filesystems, cPanel, Exim, PHP, database, DNS, services, listeners, security tooling, and available administrative commands. Results are written to a local file for review before sharing.

One-line invocation:

```bash
(tmp_dir="$(mktemp -d)" && chmod 700 "$tmp_dir" && trap 'rm -rf "$tmp_dir"' EXIT && curl -fsSLo "$tmp_dir/vps-profile.sh" 'https://raw.githubusercontent.com/RomeoRaven/ONEScripts/v2.0.0/scripts/vps-profile.sh' && printf '%s  %s\n' 'd260a50a2fb3fa0af09edf310da8006246924cf4319a05ad2935c19fd91911ed' "$tmp_dir/vps-profile.sh" | sha256sum -c - && chmod 700 "$tmp_dir/vps-profile.sh" && "$tmp_dir/vps-profile.sh" ./vps-profile.txt)
```

### `cpanel-followup-triage.sh`

Reports failed systemd units, privacy-safe Exim queue counts, and bind scope for selected sensitive listeners on a cPanel VPS.

One-line invocation:

```bash
(tmp_dir="$(mktemp -d)" && chmod 700 "$tmp_dir" && trap 'rm -rf "$tmp_dir"' EXIT && curl -fsSLo "$tmp_dir/cpanel-followup-triage.sh" 'https://raw.githubusercontent.com/RomeoRaven/ONEScripts/v2.0.0/scripts/cpanel-followup-triage.sh' && printf '%s  %s\n' '5bb1e14491437c42cf6d5169186a2545176dcbbf5ba4367d84aabf0e851f0a23' "$tmp_dir/cpanel-followup-triage.sh" | sha256sum -c - && chmod 700 "$tmp_dir/cpanel-followup-triage.sh" && "$tmp_dir/cpanel-followup-triage.sh")
```

### `directory-sizes.sh`

Lists immediate subdirectories by allocated disk usage, largest first. Hidden directories are excluded unless `--all` is supplied.

One-line invocation for the current directory:

```bash
(tmp_dir="$(mktemp -d)" && chmod 700 "$tmp_dir" && trap 'rm -rf "$tmp_dir"' EXIT && curl -fsSLo "$tmp_dir/directory-sizes.sh" 'https://raw.githubusercontent.com/RomeoRaven/ONEScripts/v2.0.0/scripts/directory-sizes.sh' && printf '%s  %s\n' '156ea405829ec5c27ed7a462a23e2fe9752704467c93fbc652aef205d24ca65d' "$tmp_dir/directory-sizes.sh" | sha256sum -c - && chmod 700 "$tmp_dir/directory-sizes.sh" && "$tmp_dir/directory-sizes.sh" .)
```

### `exim-queue-health.sh`

Prints only total, frozen, older-than-one-hour, and older-than-one-day Exim queue counts. It does not display sender, recipient, headers, or message bodies.

One-line invocation:

```bash
(tmp_dir="$(mktemp -d)" && chmod 700 "$tmp_dir" && trap 'rm -rf "$tmp_dir"' EXIT && curl -fsSLo "$tmp_dir/exim-queue-health.sh" 'https://raw.githubusercontent.com/RomeoRaven/ONEScripts/v2.0.0/scripts/exim-queue-health.sh' && printf '%s  %s\n' 'cf4606e3cd496dd9d8ca9db1281488507e3abeb2f45f460f1af070297a3fec22' "$tmp_dir/exim-queue-health.sh" | sha256sum -c - && chmod 700 "$tmp_dir/exim-queue-health.sh" && "$tmp_dir/exim-queue-health.sh")
```

## Local use

Clone the repository and run a script directly:

```bash
git clone https://github.com/RomeoRaven/ONEScripts.git && cd ONEScripts && ./scripts/vps-profile.sh ./vps-profile.txt
```

Every script supports `--help` and `--version`.

## Validation

Run the behavioral suite and checksum verification:

```bash
./tests/test-scripts.sh
```

Run ShellCheck:

```bash
shellcheck scripts/*.sh tests/*.sh
```

GitHub Actions runs both checks for every push and pull request.

## Adding scripts

A new active script must:

1. Be standalone and read-only by default.
2. Support `--help` and `--version`.
3. Avoid credentials, private environment data, insecure TLS, and unverified remote execution.
4. Include behavioral coverage where practical.
5. Pass Bash parsing, ShellCheck, the repository test suite, and checksum verification.
6. Include one version-pinned, checksum-bound invocation in this README.

Mutating or remediation scripts require an explicit design review, safe preview behavior, failure handling, and rollback evidence before inclusion.

## Legacy history

The original CentOS 6/7/8-era scripts are retired and are not present in the active tree. Their historical state is preserved under tag `legacy-centos-archive-2026-07-24`. Do not use those scripts as current tooling.

## License

MIT — see [`LICENSE`](LICENSE).
