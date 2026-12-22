#!/bin/bash

#===========================================================================#
#                                                                           #
# HestiaRE - Installer Helper Library                                        #
#                                                                           #
# General home for cross-cutting install-time helpers, sourced by           #
# sbin/h-install-hestia and the other lifecycle commands:                    #
#   - hestia_apt    : apt wrapper (spinner + stdout->log, stderr->term+log) #
#   - load_os_profile : per-OS data for all supported targets               #
#   - seed_hestia_etc  : create /etc/hestia env + seed hestia.conf          #
#                                                                           #
# Requires $LOG to point at the install log for hestia_apt.                 #
#===========================================================================#

# ── apt wrapper with spinner (stdout -> log, stderr -> terminal + log) ──────
_hestia_spin_pid=""

_hestia_spin_start() {
	(
		s='/-\|'
		i=0
		while true; do
			printf '\r  %s ' "${s:$((i % 4)):1}" >&2
			sleep 0.15
			i=$((i + 1))
		done
	) &
	_hestia_spin_pid=$!
}

_hestia_spin_stop() {
	[ -n "$_hestia_spin_pid" ] || return 0
	kill "$_hestia_spin_pid" 2> /dev/null || true
	wait "$_hestia_spin_pid" 2> /dev/null || true
	printf '\r\033[K' >&2
	_hestia_spin_pid=""
}

# apt_failed_before_dpkg [apt-get args...]: whether a failed apt-get call is worth one more try. It is when apt can
# resolve the call and dpkg was left with nothing half done: the download or a held lock stopped it, not a package.
# Not read from apt's messages, which are translated. An update has nothing else to fail at.
apt_failed_before_dpkg() {
	case " $* " in
		*" update "*) return 0 ;;
		*" install "* | *" upgrade "* | *" dist-upgrade "* | *" full-upgrade "*) ;;
		*) return 1 ;;
	esac
	apt-get -qq -s "$@" > /dev/null 2>&1 || return 1
	[ -z "$(dpkg --audit 2> /dev/null)" ]
}

# apt_fetch_wait: the pause before the one retry, then fresh package lists. A mirror whose signed index runs ahead of
# or behind its pool usually heals within minutes; a failed update here leaves the old lists, which may still do.
apt_fetch_wait() {
	sleep "${HESTIA_APT_RETRY_WAIT:-60}"
	DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout="${HESTIA_APT_LOCK_WAIT:-300}" -qq update \
		> /dev/null 2>&1 || true
}

# apt_install_tolerant PKG...: one transaction, and after a failure before dpkg one more on fresh lists; then each
# package alone, so one the mirror does not serve keeps out only itself and what depends on it. apt's output goes to
# APT_LOG (default none), the rc is that of the last failing call; the caller asks dpkg what came.
apt_install_tolerant() {
	local rc=0 p
	_apt_install_quiet "$@" && return 0
	rc=$?
	apt_failed_before_dpkg -y install "$@" || return "$rc"
	echo "apt failed before dpkg ran, once more in ${HESTIA_APT_RETRY_WAIT:-60}s on fresh package lists" >&2
	apt_fetch_wait
	_apt_install_quiet "$@" && return 0
	rc=$?
	apt_failed_before_dpkg -y install "$@" || return "$rc"
	for p in "$@"; do
		_apt_install_quiet "$p" || rc=$?
	done
	return "$rc"
}

_apt_install_quiet() {
	DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout="${HESTIA_APT_LOCK_WAIT:-300}" -y -qq \
		-o Dpkg::Options::="--force-confold" install "$@" >> "${APT_LOG:-/dev/null}" 2>&1
}

# Usage: hestia_apt [apt-get args...]
hestia_apt() {
	local _rc=0 _try
	for _try in 1 2; do
		_hestia_spin_start
		_rc=0
		# Lock::Timeout: wait for a held dpkg/apt lock instead of failing fast. On a freshly booted box
		# unattended-upgrades/apt-daily commonly hold it for the first minutes, and a fast failure on an
		# optional component used to leave the component flagged on with the package absent (#480).
		DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout="${HESTIA_APT_LOCK_WAIT:-300}" "$@" \
			1>> "${LOG}" \
			2> >(tee -a "${LOG}" >&2) || _rc=$?
		if [ "$_rc" = 0 ] || [ "$_try" = 2 ] || ! apt_failed_before_dpkg "$@"; then
			_hestia_spin_stop
			break
		fi
		_hestia_spin_stop
		echo "[ ! ] apt failed before dpkg ran, once more in ${HESTIA_APT_RETRY_WAIT:-60}s on fresh package lists" \
			| tee -a "${LOG}" >&2
		apt_fetch_wait
	done
	return $_rc
}

# wp-cli system-wide from the manifest pin (#942), one code path for the installer and a later re-pin:
# a re-run converges to the pin (no `wp cli update`, the phar is sha256-verified), then the status key
# records what the installed phar reports.
install_wp_cli_pinned() {
	echo "[ * ] Installing wp-cli (system-wide, pinned)..."
	if ! command -v wp > /dev/null 2>&1; then
		fetch_wp_cli_phar /usr/local/bin/wp \
			|| {
				echo "ERROR: could not fetch/verify the pinned wp-cli phar"
				exit 1
			}
		echo "  wp-cli installed"
	else
		echo "  wp-cli already present, re-pinning"
		fetch_wp_cli_phar /usr/local/bin/wp || echo "  WARN: could not refresh wp-cli, keeping the present one"
	fi
	wpcli_status_record
}

# Install packages that are OPTIONAL for the install to succeed - components, tools, addons.
# A failure must not abort the installer, but it must not vanish either: #480 had two fleet VMs come
# up with COMPONENT_ADDON_CROWDSEC=true and no crowdsec package, because the apt lock was held and the
# call site's `|| true` swallowed it. apt's exit code alone is not enough (a partial install can still
# report success), so the packages are verified against dpkg afterwards and anything missing is
# collected for the closing summary.
# Usage: apt_install_optional <label> <pkg>...   [APT_EXTRA_OPTS='-o ...' for per-call apt options]
apt_install_optional() {
	local label="$1"
	shift
	[ $# -gt 0 ] || return 0

	# shellcheck disable=SC2086 # APT_EXTRA_OPTS is a deliberate multi-token option string
	hestia_apt -y ${APT_EXTRA_OPTS:-} install "$@" || true

	local pkg missing=''
	for pkg in "$@"; do
		dpkg-query -W -f='${db:Status-Status}' "$pkg" 2> /dev/null | grep -q '^installed$' \
			|| missing="$missing $pkg"
	done
	[ -z "$missing" ] && return 0

	echo "[ ! ] $label: package(s) not installed:$missing" >&2
	echo "WARNING: $label: package(s) not installed:$missing" >> "${LOG}"
	HESTIA_INSTALL_WARNINGS="${HESTIA_INSTALL_WARNINGS:-}${label}:${missing}"$'\n'
	return 1
}

# Auto-apt units race the installer for the dpkg lock (#480). Masking them for the duration is the
# reliable fix; Lock::Timeout above is the belt-and-suspenders for anything else holding it. Restore
# is trap-driven so an aborted install does not leave a box with unattended-upgrades disabled - which
# would be a silent security regression, far worse than the race it prevents.
HESTIA_APT_AUTO_UNITS='unattended-upgrades.service apt-daily.service apt-daily.timer apt-daily-upgrade.service apt-daily-upgrade.timer'

apt_auto_units_mask() {
	local u
	HESTIA_APT_UNMASK=''
	for u in $HESTIA_APT_AUTO_UNITS; do
		systemctl list-unit-files "$u" > /dev/null 2>&1 || continue
		# Only record what WE masked, so the restore cannot enable a unit the admin had masked.
		systemctl is-enabled "$u" 2> /dev/null | grep -q '^masked$' && continue
		systemctl mask --now "$u" > /dev/null 2>&1 && HESTIA_APT_UNMASK="$HESTIA_APT_UNMASK $u"
	done
	[ -n "$HESTIA_APT_UNMASK" ] && echo "[ * ] Paused auto-apt units for the install:$HESTIA_APT_UNMASK"
	return 0
}

apt_auto_units_restore() {
	local u
	for u in ${HESTIA_APT_UNMASK:-}; do
		systemctl unmask "$u" > /dev/null 2>&1 || true
		case "$u" in *.timer) systemctl start "$u" > /dev/null 2>&1 || true ;; esac
	done
	HESTIA_APT_UNMASK=''
	return 0
}

# ── OS default PHP (shared by wizard + installer, #191) ─────────────────────
# The distro's own php meta package decides the panel/reference PHP version.
# Sury-filtered on purpose: on a Sury-enabled box the sury php meta shadows the
# OS one (apt-cache depends answered 8.4 on noble whose OS default is 8.3), so
# read madison and drop the sury lines. Empty output = caller must fail loudly,
# never fall back to a hardcoded version that may not exist in the OS repo.
os_default_php() {
	local all osl sury_host
	all=$(apt-cache madison php 2> /dev/null)
	osl=$(printf '%s' "$all" | grep -v 'packages\.sury\.org')
	# positive control of the filter, with the expectation read from the box's own
	# repo definition (the file add_sury_repo writes) instead of any grep pattern:
	# if madison carries the host named in php.list, the filter above must have
	# removed those lines - otherwise its spelling drifted and the first madison
	# line would be sury's newest, not the OS default. A php.list whose host is
	# not in the lists yet (update not run) raises no expectation and no alarm.
	sury_host=$(grep -oE 'https?://[^ ]+' /etc/apt/sources.list.d/php.list 2> /dev/null | head -n1)
	sury_host="${sury_host#*//}"
	sury_host="${sury_host%%/*}"
	if [ -n "$sury_host" ] && printf '%s' "$all" | grep -qF "$sury_host" && [ "$all" = "$osl" ]; then
		echo "ERROR: os_default_php: $sury_host is in the apt lists but the filter removed none of it - filter pattern drifted" >&2
		return 1
	fi
	printf '%s\n' "$osl" | awk -F'|' '{print $2}' | grep -oE '[0-9]+\.[0-9]+' | head -n1
}

# ── PHP package availability probe (#191) ───────────────────────────────────
# A pure-OS box does not carry everything the Sury list has. apt -s sees real
# and virtual packages alike. $1 names the extension suffixes that may drop
# with a warning, each carrying its own condition: "name" tolerates always,
# "name:X.Y" only from PHP X.Y on: php8.4-opcache DOES exist, so a flat
# tolerance would swallow a real repo failure on 8.4 and older. Any other
# failed probe is apt not answering, not a missing package: return 1 instead
# of installing through it and surfacing as a broken panel later.
filter_installable_php_pkgs() {
	local tolerated="$1" p keep="" extra="" brk add had round suffix pv entry ename emin hit
	shift
	for p in "$@"; do
		if apt-get -qq -s install "$p" > /dev/null 2>&1; then
			keep="$keep $p"
			continue
		fi
		# Not installable ALONE is not not installable: Sury's php-common breaks an older OS php package,
		# and only naming that one makes the transaction resolvable. apt names it, so nothing is listed here.
		# Collected in rounds because resolving one break can expose the next; bounded, and it stops as soon
		# as a round adds nothing, so an unresolvable case falls through to the loud exit below.
		brk=""
		for round in 1 2 3; do
			had=$(printf '%s' "$brk" | wc -w)
			# The dependency type is translated (German "Beschaedigt"), and only the C word can be matched.
			for add in $(LC_ALL=C apt-get -s install "$p" $brk 2>&1 | grep -oE 'Breaks: [a-z0-9.+-]+' | awk '{print $2}' | sort -u); do
				case " $brk " in *" $add "*) ;; *) brk="$brk $add" ;; esac
			done
			[ "$(printf '%s' "$brk" | wc -w)" -gt "$had" ] || break
			apt-get -qq -s install "$p" $brk > /dev/null 2>&1 && break
		done
		if [ -n "$brk" ] && apt-get -qq -s install "$p" $brk > /dev/null 2>&1; then
			keep="$keep $p"
			extra="$extra $brk"
			continue
		fi
		suffix="${p#php*.*-}"
		pv=$(printf '%s' "$p" | grep -oE '[0-9]+\.[0-9]+' | head -n1)
		hit=""
		for entry in $tolerated; do
			ename="${entry%%:*}"
			emin="${entry#*:}"
			[ "$ename" = "$suffix" ] || continue
			if [ "$emin" = "$entry" ]; then
				hit=yes # unconditional entry
			elif [ -n "$pv" ] && [ "$(printf '%s\n%s\n' "$emin" "$pv" | sort -V | head -n1)" = "$emin" ]; then
				hit=yes # pv >= emin
			fi
			break
		done
		if [ -n "$hit" ]; then
			echo "[ ! ] $p is not available from the configured repos - skipped" >&2
		else
			echo "ERROR: $p is not installable and its tolerated-drop entry does not cover this version - repos unreachable or broken?" >&2
			return 1
		fi
	done
	# Once each: these are upgrades of installed packages, so order does not matter.
	for p in $extra; do
		case " $keep " in *" $p "*) ;; *) keep="$keep $p" ;; esac
	done
	echo "${keep# }"
}

# The one extension set a customer version gets (#1069), sized so WordPress, Nextcloud and Magento need no
# follow-up install. sockets, ftp, sodium, exif and sysvsem ship in -common, xsl in -xml. Both DB drivers
# unconditionally: DB_SYSTEM is empty until the db stage, and adding pgsql later backfills nothing.
# Tolerated drop for the filter: "opcache:8.5" (built into core from 8.5 on).
php_module_pkgs() {
	local v="$1" e out=""
	for e in common cli fpm mbstring bcmath curl gd gmp intl mysql pgsql sqlite3 soap xml zip bz2 \
		imagick ldap apcu opcache mcrypt redis igbinary; do
		out="$out php$v-$e"
	done
	# Core from 8.0 on.
	[ "${v%%.*}" -lt 8 ] && out="$out php$v-json"
	printf '%s\n' "${out# }"
}

# apt_key_fetch NAME URL KEYRING: an external repo's signing key, kept only as the key whose fingerprint
# share/manifest.json pins. Exported from a scratch keyring, so nothing else the download carries becomes trusted.
apt_key_fetch() {
	local want d got rc=1
	want=$(jq -r --arg n "$1" '.software_versions.apt_key_fpr[$n] // empty' "${HESTIA:-/usr/local/hestia}/share/manifest.json" 2> /dev/null)
	[ -n "$want" ] || {
		echo "ERROR: no pinned key fingerprint for $1" >&2
		return 1
	}
	d=$(mktemp -d) || return 1
	mkdir -m 700 "$d/gnupg"
	if ! curl -fsSL --connect-timeout 10 --max-time 60 "$2" -o "$d/key"; then
		echo "ERROR: failed to download the $1 signing key" >&2
	elif ! gpg --batch --quiet --homedir "$d/gnupg" --import "$d/key" > /dev/null 2>&1 \
		|| ! gpg --batch --homedir "$d/gnupg" --export "$want" > "$d/keyring" 2> /dev/null || [ ! -s "$d/keyring" ]; then
		echo "ERROR: the $1 signing key does not carry the pinned fingerprint $want" >&2
	# The export also matches a subkey, and any certificate can carry the real key as one: the pin is the primary,
	# and the only one.
	elif ! got=$(gpg --batch --homedir "$d/gnupg" --with-colons --show-keys "$d/keyring" 2> /dev/null \
		| awk -F: '$1 == "pub" {p = 1; next} p && $1 == "fpr" {print $10; p = 0}') || [ "$got" != "$want" ]; then
		echo "ERROR: the $1 signing key's primary is not the pinned fingerprint $want" >&2
	elif install -m 0644 "$d/keyring" "$3"; then
		rc=0
	fi
	rm -rf "$d"
	return "$rc"
}

# ── Sury PHP repository (shared by wizard + installer) ──────────────────────
# Idempotent, single canonical definition (keyring + signed-by + source file) -
# two diverging ones trip apt's "Conflicting values set for option Signed-By".
# Usage: add_sury_repo <codename>
add_sury_repo() {
	local codename="$1"
	[ -n "$codename" ] || {
		echo "ERROR: add_sury_repo: codename missing" >&2
		return 1
	}
	local arch keyring list
	arch="$(dpkg --print-architecture 2> /dev/null || uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')"
	keyring="/usr/share/keyrings/sury-keyring.gpg"
	list="/etc/apt/sources.list.d/php.list"
	# drop any legacy/foreign Sury definition that would conflict on Signed-By
	rm -f /etc/apt/sources.list.d/sury-php.list /etc/apt/trusted.gpg.d/sury-php.gpg
	if [ ! -s "$keyring" ]; then
		apt_key_fetch sury https://packages.sury.org/php/apt.gpg "$keyring" || return 1
	fi
	[ -s "$keyring" ] || {
		echo "ERROR: Sury keyring empty" >&2
		return 1
	}
	printf 'deb [arch=%s signed-by=%s] https://packages.sury.org/php/ %s main\n' \
		"$arch" "$keyring" "$codename" > "$list" || return 1
	sury_unattended_apply
}

# nginx.org mainline for preset latest: the key by pinned fingerprint, and a pin so a distribution update never
# replaces that nginx.
# Usage: add_nginx_org_repo <os_id> <codename>
add_nginx_org_repo() {
	local os_id="$1" codename="$2" keyring="/usr/share/keyrings/nginx-org-keyring.gpg"
	[ -n "$os_id" ] && [ -n "$codename" ] || {
		echo "ERROR: add_nginx_org_repo: os id or codename missing" >&2
		return 1
	}
	if [ ! -s "$keyring" ]; then
		apt_key_fetch nginx https://nginx.org/keys/nginx_signing.key "$keyring" || return 1
	fi
	printf 'deb [signed-by=%s] https://nginx.org/packages/mainline/%s %s nginx\n' "$keyring" "$os_id" "$codename" \
		> /etc/apt/sources.list.d/nginx-org.list
	printf 'Package: *\nPin: origin nginx.org\nPin-Priority: 900\n' > /etc/apt/preferences.d/99nginx-org
}

# ── per-OS data ─────────────────────────────────────────────────────────────
# INSTALL_OS token -> OS_ID, CODENAME, RELEASE, EXIM_USR, BASE_PKGS_EXTRA
load_os_profile() {
	case "$1" in
		debian-bookworm)
			OS_ID="debian"
			CODENAME="bookworm"
			RELEASE="12"
			EXIM_USR="Debian-exim"
			BASE_PKGS_EXTRA="libmail-dkim-perl unrar-free"
			;;
		debian-trixie)
			OS_ID="debian"
			CODENAME="trixie"
			RELEASE="13"
			EXIM_USR="Debian-exim"
			BASE_PKGS_EXTRA="libmail-dkim-perl unrar-free"
			;;
		ubuntu-noble)
			OS_ID="ubuntu"
			CODENAME="noble"
			RELEASE="24"
			EXIM_USR="Debian-exim"
			# libzip4t64: t64 transition renamed libzip4 on 24.04
			BASE_PKGS_EXTRA="libmail-dkim-perl libonig5 libzip4t64 apparmor-utils"
			;;
		ubuntu-26lts)
			# TODO: pin the official 26.04 codename; until then read it at runtime
			OS_ID="ubuntu"
			RELEASE="26"
			CODENAME="$(
				. /etc/os-release 2> /dev/null
				echo "${VERSION_CODENAME:-}"
			)"
			EXIM_USR="Debian-exim"
			# 26.04 ships libzip5; libzip4/libzip4t64 do not exist here at all
			BASE_PKGS_EXTRA="libmail-dkim-perl libonig5 libzip5 apparmor-utils"
			;;
		*)
			echo "ERROR: unsupported OS token '$1'" >&2
			return 1
			;;
	esac
	[ -n "$CODENAME" ] || {
		echo "ERROR: could not determine codename for '$1'" >&2
		return 1
	}
}

# ── seed /etc/hestia ────────────────────────────────────────────────────────
# Create hestia.env, /etc/profile.d/hestia.sh and a seed hestia.conf before any
# h-* command runs, so main.sh can source them safely.
seed_hestia_etc() {
	local hestia_root="${HESTIA:-/usr/local/hestia}"
	local install_conf="/etc/hestia/install.conf"
	local admin="admin" port="8083" version
	if [ -f "$install_conf" ]; then
		# shellcheck disable=SC1090
		. "$install_conf"
		admin="${HESTIA_ADMIN:-admin}"
		port="${HESTIA_PANEL_PORT:-8083}"
	fi
	version=$(cat "$hestia_root/VERSION" 2> /dev/null || echo "dev")

	mkdir -p /etc/hestia
	# if-form for the local.conf include so the file's last statement returns 0
	# (a trailing `&& source` returns 1 when absent and aborts callers under set -e)
	printf '%s\n' \
		"# Do not edit - use /etc/hestia/local.conf instead" \
		"export HESTIA='$hestia_root'" \
		"export CONF_DIR='/etc/hestia'" \
		"if [ -f /etc/hestia/local.conf ]; then . /etc/hestia/local.conf; fi" \
		> /etc/hestia/hestia.env
	# root-only (0600): /etc/profile skips it for non-root, so login users aren't exposed.
	# sbin holds what the panel must never reach through sudo (#209) - root still types it.
	printf 'export HESTIA='"'"'%s'"'"'\nPATH=$PATH:%s/bin:%s/sbin\nexport PATH\n' \
		"$hestia_root" "$hestia_root" "$hestia_root" > /etc/profile.d/hestia.sh
	chmod 600 /etc/profile.d/hestia.sh

	# instance config lives in /etc/hestia/conf; bridge $HESTIA/conf as a DIRECTORY
	# symlink (file symlinks break under the 33 sed -i writers, directory ones don't)
	local conf_dir="/etc/hestia/conf"
	mkdir -p "$conf_dir"
	if [ ! -L "$hestia_root/conf" ]; then
		if [ -d "$hestia_root/conf" ]; then
			cp -an "$hestia_root/conf/." "$conf_dir/" 2> /dev/null || true
			rm -rf "$hestia_root/conf"
		fi
		ln -sfn "$conf_dir" "$hestia_root/conf"
	fi
	# SEED, not rewrite: install.sh runs this on every start, and truncating left a resumed install
	# with only the keys of the stages that had NOT completed - an empty WEB_SYSTEM on a web box.
	[ -f "$conf_dir/hestia.conf" ] || : > "$conf_dir/hestia.conf"
	# 600: nobody but root reads it (the panel goes through sudo, /etc/hestia is 700), and 600 holds even if
	# the directory ever drifts. The 660 before it was inherited, with group root - effectively 600 (#963).
	chmod 600 "$conf_dir/hestia.conf"
	_wcv() { grep -q "^$1=" "$conf_dir/hestia.conf" || echo "$1='$2'" >> "$conf_dir/hestia.conf"; }
	_wcv "BACKEND_PORT" "$port"
	_wcv "CRON_SYSTEM" "cron"
	# capability state, not a switch (#211): quota_arm overwrites it from measurement
	_wcv "PROJECT_QUOTA" "none:unprobed"
	_wcv "BACKUP_SYSTEM" "local"
	_wcv "BACKUP_GZIP" "3"
	_wcv "BACKUP_MODE" "zstd"
	_wcv "LANGUAGE" "en"
	_wcv "LOGIN_STYLE" "default"
	_wcv "THEME" "dark"
	_wcv "INACTIVE_SESSION_TIMEOUT" "60"
	_wcv "VERSION" "$version"
	# A tarball handed in by HESTIA_RELEASE_URL is not on the release source, so 'release' would resolve
	# to an older public tag and every update check would read as a downgrade. Pin what was installed,
	# and only when it names a tag - an unreadable VERSION must not pin the box to 'dev'.
	local relbranch=release
	case "${HESTIA_RELEASE_URL:+$version}" in v[0-9]*) relbranch="$version" ;; esac
	_wcv "RELEASE_BRANCH" "$relbranch"
	_wcv "UPGRADE_SEND_EMAIL" "true"
	_wcv "UPGRADE_SEND_EMAIL_LOG" "false"
	_wcv "ROOT_USER" "$admin"
	# seed DB_SYSTEM empty - it is composed from registered hosts by h-add-database-host
	_wcv "DB_SYSTEM" ""
	unset -f _wcv
	# Not a seed value, it follows the tree. Replace OR append - a bare sed would do nothing the day
	# the seed above stops writing the key.
	if grep -q "^VERSION=" "$conf_dir/hestia.conf"; then
		sed -i "s|^VERSION=.*|VERSION='$version'|" "$conf_dir/hestia.conf"
	else
		echo "VERSION='$version'" >> "$conf_dir/hestia.conf"
	fi
}

# ── re-apply what a copy-only update cannot: state outside the install tree ───
# Idempotent throughout, so a fresh install runs this as a no-op.
# Keep panel command lines (passwords are passed as arguments) out of persistent logs. Classic
# sudo takes "!log_allowed" - allowed calls unlogged, denials still logged; sudo-rs accepts no
# logging option, so there the rsyslog drop rule carries it. Only visudo-validated content is
# ever installed: a broken sudoers locks the panel out.
deploy_hestia_sudoers() {
	local root="${HESTIA:-/usr/local/hestia}" tmp
	[ -f "$root/share/hestia/sudoers" ] && [ -d /etc/sudoers.d ] || return 0
	local suppressed="no" dropped="no"
	tmp=$(mktemp)
	{
		printf 'Defaults:hestia !log_allowed\n'
		cat "$root/share/hestia/sudoers"
	} > "$tmp"
	if visudo -c -f "$tmp" > /dev/null 2>&1; then
		suppressed="yes"
	else
		# This flavor keeps logging argv and depends entirely on the rsyslog rule - say so.
		echo "NOTE: this sudo does not accept !log_allowed - relying on the rsyslog drop rule"
		cp -f "$root/share/hestia/sudoers" "$tmp"
	fi
	if visudo -c -f "$tmp" > /dev/null 2>&1; then
		install -m 440 -o root -g root "$tmp" /etc/sudoers.d/hestia
	else
		echo "WARN: sudoers does not validate on this box - /etc/sudoers.d/hestia left untouched"
	fi
	rm -f "$tmp"
	if [ -f "$root/share/hestia/rsyslog-sudo-nolog.conf" ] && [ -d /etc/rsyslog.d ]; then
		cp -f "$root/share/hestia/rsyslog-sudo-nolog.conf" /etc/rsyslog.d/10-hestia-sudo-nolog.conf
		systemctl try-restart rsyslog > /dev/null 2>&1 || true
		dropped="yes"
	fi
	# State of both layers in one line - the first thing worth knowing after a distro change.
	echo "  sudoers suppression: $([ "$suppressed" = yes ] && echo active || echo "not supported by this sudo")," \
		"rsyslog drop rule: $([ "$dropped" = yes ] && echo deployed || echo "rsyslog absent")"
	if [ "$suppressed" = "no" ] && [ "$dropped" = "no" ]; then
		echo "WARN: neither layer could be applied - panel command lines (incl. secrets passed" \
			"as arguments) stay in the system log"
	fi
}

# ── /proc hardening (hidepid) ───────────────────────────────────────────────
# Why a unit, why hidepid=invisible, why the gid= exemption and why the gid is resolved
# at boot: see the header of share/security/systemd/hestia-proc-hardening.service.
PROC_VISIBLE_GROUP='procvis'
PROC_HARDENING_UNIT='hestia-proc-hardening.service'

proc_visible_gid() { getent group "$PROC_VISIBLE_GROUP" 2> /dev/null | cut -d: -f3; }

# Remove the docker0 bridge the rootful daemon leaves behind (#579).
#
# `apt-get install docker-ce` starts the rootful daemon - systemd enables and starts the unit as
# part of the package install - and it creates docker0 before h-add-sys-docker gets to disable it
# again. The bridge then stays: empty, `down`, and holding 172.17.0.0/16.
#
# It is not merely untidy. `ip route get 172.17.0.2` answers `dev docker0 src 172.17.0.1`, so a
# route to a rootless container's address looks like it exists while the packets go nowhere - the
# containers live in their own netns with no path from the host. That costs real time in exactly
# the area where per-user Docker is debugged.
#
# Only when empty. A host where someone deliberately runs rootful Docker has interfaces enslaved to
# the bridge, and removing it there would cut live containers off.
docker_drop_orphan_bridge() {
	ip -o link show docker0 > /dev/null 2>&1 || return 0
	if [ "$(ip -o link show master docker0 2> /dev/null | wc -l)" -gt 0 ]; then
		echo "Note: docker0 has attached interfaces - left alone (rootful Docker in use?)." >&2
		return 0
	fi
	ip link delete docker0 > /dev/null 2>&1 \
		&& echo "Removed the orphaned docker0 bridge (left by the packaged rootful daemon)."
	return 0
}

# The same daemon writes ip/ip6 nat and filter tables through iptables-nft. A table goes only when everything in it
# is Docker's; one that still holds a foreign chain or rule stays and is named. Runs after the bridge helper, so a
# docker0 still there means rootful Docker is in use.
docker_drop_orphan_tables() {
	local t verdict fam
	command -v nft > /dev/null 2>&1 || return 0
	ip -o link show docker0 > /dev/null 2>&1 && return 0
	for t in 'ip filter' 'ip nat' 'ip raw' 'ip6 filter' 'ip6 nat' 'ip6 raw'; do
		# shellcheck disable=SC2086 # family and name, two words
		verdict=$(nft list table $t 2> /dev/null | awk '
			/^[[:space:]]*(#|$)/ || /^table / { next }
			/^[[:space:]]*chain [^ ]+ \{$/ {
				name = $2; inchain = 1
				if (name !~ /^(DOCKER.*|INPUT|FORWARD|OUTPUT|PREROUTING|POSTROUTING)$/) foreign = 1
				next
			}
			/^[[:space:]]*\}$/ { inchain = 0; next }
			!inchain { foreign = 1; next }
			/ hook / { if (/policy drop/) { if (/ hook forward /) drop = 1; else foreign = 1 }; next }
			name !~ /^DOCKER/ && !/DOCKER|docker0/ { foreign = 1 }
			END { if (NR) print (foreign ? "foreign" : drop ? "drop" : "docker") }')
		case "$verdict" in
			'') continue ;;
			foreign)
				echo "Note: table $t holds rules that are not Docker's, left alone." >&2
				continue
				;;
		esac
		# shellcheck disable=SC2086
		nft delete table $t > /dev/null 2>&1 || continue
		echo "Removed Docker's nft table $t."
		# Docker sets the policy to drop only when it switched forwarding on itself.
		if [ "$verdict" = 'drop' ]; then
			fam=${t%% *}
			if [ "$fam" = 'ip' ]; then
				sysctl -qw net.ipv4.ip_forward=0
			else
				sysctl -qw net.ipv6.conf.all.forwarding=0
			fi
		fi
	done
	return 0
}

# Re-runnable: proc_visible_add plus a re-run is how "enable Docker" wires a companion
# in. Returns 0 when hidepid is not applicable (container), so 0 does not imply the
# unit is installed.
proc_hardening_apply() {
	local gid opts src="${HESTIA:-/usr/local/hestia}/share/security/systemd/$PROC_HARDENING_UNIT"
	local dst="/etc/systemd/system/$PROC_HARDENING_UNIT"

	getent group "$PROC_VISIBLE_GROUP" > /dev/null 2>&1 \
		|| groupadd --system "$PROC_VISIBLE_GROUP" > /dev/null 2>&1 \
		|| {
			echo "Warning: cannot create group $PROC_VISIBLE_GROUP - skipping /proc hardening" >&2
			return 1
		}

	# Mirrors what the unit does at every boot. gid=0 when the group is gone: a remount
	# that merely omits gid keeps the previous value, so this is what actually withdraws
	# a stale exemption on a running box.
	gid="$(proc_visible_gid)"
	opts="nosuid,nodev,noexec,relatime,hidepid=invisible,gid=${gid:-0}"

	# The legacy @reboot job goes regardless of which branch we take below.
	rm -f /etc/cron.d/hestia-proc

	# Prove it on the running kernel first: a container refuses the remount, and the unit
	# would then only fail at every boot.
	if ! mount -o "remount,$opts" /proc > /dev/null 2>&1; then
		echo "Info: cannot remount /proc (container) - skipping hidepid"
		systemctl disable --now "$PROC_HARDENING_UNIT" > /dev/null 2>&1 || true
		rm -f "$dst"
		systemctl daemon-reload
		return 0
	fi

	# Installed verbatim: the unit resolves the gid itself on every start, so there is
	# nothing host-specific to substitute and nothing to go stale.
	[ -f "$src" ] || {
		echo "Warning: $src missing - hidepid applied live, not persisted" >&2
		return 1
	}
	install -m 644 "$src" "$dst" || return 1
	systemctl daemon-reload
	systemctl enable "$PROC_HARDENING_UNIT" > /dev/null 2>&1
}

# The user manager caches supplementary groups: an already-running session under that
# uid must be restarted before this takes effect.
proc_visible_add() {
	local user="$1"
	[ -n "$user" ] || return 1
	getent group "$PROC_VISIBLE_GROUP" > /dev/null 2>&1 || return 1
	usermod -aG "$PROC_VISIBLE_GROUP" "$user"
}

# ── login.defs guard rail for the panel UID band (#388) ─────────────────────
# Keeps a bare useradd/adduser out of the band identity_allocate (include/main.sh) allocates from; a
# foreign account inside it would collide with an allocation. SUB_UID_MAX has to be
# raised too - the shipped 600100000 is below our highest range end (1048675999). No range of its own either: useradd
# sorts /etc/subuid and /etc/subgid when it hands one out, and a docker companion's mapping lives in their order.
login_defs_guard() {
	local f='/etc/login.defs' kv k v
	[ -f "$f" ] || return 0
	for kv in 'UID_MAX 9999' 'GID_MAX 9999' \
		'SUB_UID_MIN 100000' 'SUB_UID_MAX 2147483647' \
		'SUB_GID_MIN 100000' 'SUB_GID_MAX 2147483647' 'SUB_UID_COUNT 0' 'SUB_GID_COUNT 0'; do
		k="${kv%% *}"
		v="${kv##* }"
		if grep -qE "^[[:space:]]*#?[[:space:]]*${k}[[:space:]]" "$f"; then
			sed -i -E "s|^[[:space:]]*#?[[:space:]]*${k}[[:space:]].*|${k}\t\t\t${v}|" "$f"
		else
			printf '%s\t\t\t%s\n' "$k" "$v" >> "$f"
		fi
	done
	return 0
}

# ── Callables an update manifest may name (UPDATE_CALLABLE in include/update.sh) ──
# The overlay copies the tree and nothing else: what sits outside it, or came from apt, stays old.

# Debian's installer stores false for the enable question when nobody picked an update policy, so the package would
# install switched off. Only before the first install: a box that has the package keeps its own answer.
unattended_upgrades_preseed() {
	command -v unattended-upgrade > /dev/null 2>&1 && return 0
	echo 'unattended-upgrades unattended-upgrades/enable_auto_updates boolean true' | debconf-set-selections
}

# unattended-upgrades skips a package whose update changes a conffile we edited, so exactly that one would stay
# unpatched. Keep the local file as answering N does; the package's own version lands next to it as .dpkg-dist.
# For every apt run on the box, as our own apt calls already do.
keep_conffiles_apply() {
	local f='/etc/apt/apt.conf.d/60hestia-keep-conffiles'
	printf 'DPkg::Options {\n\t"--force-confdef";\n\t"--force-confold";\n};\n' > "$f" || return 1
	chmod 644 "$f"
}

# unattended-upgrades allows the distribution's origins only, so Sury PHP is never patched without this. Written
# with the repo, by add_sury_repo.
sury_unattended_apply() {
	local f='/etc/apt/apt.conf.d/60unattended-upgrades-hestia-php'
	printf 'Unattended-Upgrade::Origins-Pattern {\n\t"origin=deb.sury.org";\n};\n' > "$f" || return 1
	chmod 644 "$f"
}

# Sury's php meta names the newest PHP, whose first alternative is its apache module: that runs a customer's .phtml as
# www-data past his pool and forces prefork. The panel's PHP package takes the meta's place for roundcube, so no
# installed package pulls a handler for a new version any more. Every mod_php goes with its versioned package, and
# apache gets mpm_event back. A plan that would remove anything else is refused. An apache that was not running stays
# down, though mod_php's prerm starts it. A failed apt run keeps the meta, so the next update tries again; a failed
# MPM swap leaves apache on prefork without a PHP module, and the smoke names it.
php_meta_off_apply() {
	local pv p v args want extra up=0
	pv=$(cat /etc/php/hestia/php-version 2> /dev/null)
	if ! [[ "$pv" =~ ^[0-9]+\.[0-9]+$ ]]; then
		echo "[ ! ] no panel PHP version in /etc/php/hestia/php-version, the php meta stays"
		return 0
	fi
	args=("php$pv" php-)
	want=$'php\n'
	for p in $(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'libapache2-mod-php*' 2> /dev/null \
		| awk '$1 == "ii" { print $2 }'); do
		v=${p#libapache2-mod-php}
		args+=("$p-")
		want+="$p"$'\n'
		if [ "$v" != "$pv" ] && dpkg-query -W -f='${db:Status-Abbrev}' "php$v" 2> /dev/null | grep -q '^ii'; then
			args+=("php$v-")
			want+="php$v"$'\n'
		fi
	done
	extra=$(comm -23 <(apt-get -s install "${args[@]}" 2> /dev/null | awk '$1 == "Remv" { print $2 }' | sort) \
		<(printf '%s' "$want" | sort))
	if [ -n "$extra" ]; then
		echo "[ ! ] taking the php meta off would also remove $(tr '\n' ' ' <<< "$extra"), nothing done"
		return 0
	fi
	systemctl -q is-active apache2 2> /dev/null && up=1
	if ! DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 -y install "${args[@]}" > /dev/null; then
		echo "[ ! ] apt could not take the php meta off: apt-get install ${args[*]}"
		return 0
	fi
	[ "$up" = 1 ] || systemctl -q stop apache2 2> /dev/null
	[ -d /etc/apache2/mods-enabled ] && a2query -q -m mpm_prefork 2> /dev/null || return 0
	a2dismod -q mpm_prefork > /dev/null
	a2enmod -q mpm_event > /dev/null
	if apache2ctl -t > /dev/null 2>&1 && { [ "$up" = 0 ] || systemctl restart apache2; }; then
		return 0
	fi
	a2dismod -q mpm_event > /dev/null
	a2enmod -q mpm_prefork > /dev/null
	if [ "$up" = 0 ] || systemctl restart apache2; then
		echo "[ ! ] apache2 did not take mpm_event, back on prefork: apache2ctl -t; journalctl -u apache2"
	else
		echo "[ ! ] apache2 starts neither with mpm_event nor back on prefork: journalctl -u apache2"
	fi
	return 0
}

# A static v6 address is still tentative (DAD) when apache2 and nginx start at boot, and both bind it by name: without
# this they stay down. Set at once too, for an address h-add-sys-ip has just added. The `-` keeps systemd-sysctl quiet
# on a box without IPv6. A web server the race already took down is started again; one stopped on purpose stays stopped.
ipv6_nonlocal_bind_apply() {
	local f='/etc/sysctl.d/60-hestia-ipv6.conf' s
	printf -- '-net.ipv6.ip_nonlocal_bind = 1\n' > "$f" || return 1
	chmod 644 "$f"
	[ -e /proc/sys/net/ipv6/ip_nonlocal_bind ] || return 0
	sysctl -q -w net.ipv6.ip_nonlocal_bind=1 > /dev/null || return 1
	for s in apache2 nginx; do
		systemctl -q is-failed "$s" 2> /dev/null || continue
		systemctl restart "$s" > /dev/null 2>&1 || echo "[ ! ] $s still does not start: journalctl -u $s"
	done
	return 0
}

# panel_caddy_site_edit SED CHECK: in place, never a copy, since the site carries the panel port. An edit that
# misses CHECK, or a file that no longer parses, gets the old one back.
panel_caddy_site_edit() {
	local f='/etc/caddy/hestia.conf' bak
	bak=$(mktemp) && cp -p "$f" "$bak" || return 1
	sed -i "$1" "$f"
	if ! grep -q -- "$2" "$f" || ! caddy adapt --config /etc/caddy/Caddyfile --adapter caddyfile > /dev/null 2>&1; then
		cp -p "$bak" "$f"
		rm -f "$bak"
		return 1
	fi
	rm -f "$bak"
	# Not reload: the panel Caddy runs with the admin API off. Updates start from a shell only, so no answer is cut.
	systemctl try-restart caddy
}

# Path from the pool's php.ini, never spelled again: #974 moved the store and left this sweeping a
# directory that no longer exists. check_panel_session_store holds the two together.
panel_session_cleanup_apply() {
	local _sess _dst='/etc/cron.daily/php-session-cleanup'
	_sess=$(sed -n 's/^session\.save_path[[:space:]]*=[[:space:]]*//p' "$HESTIA/share/panel-php/fpm/php.ini" | head -1)
	# Never interpolate an empty path into the find below: it would sweep and DELETE from / downwards.
	[ -n "$_sess" ] && [ "$_sess" != / ] || return 1
	printf '#!/bin/sh\nfind -O3 /home/*/tmp/ -ignore_readdir_race -depth -mindepth 1 -name '"'"'sess_*'"'"' -type f -cmin '"'"'+10080'"'"' -delete > /dev/null 2>&1\nfind -O3 %s/ -ignore_readdir_race -depth -mindepth 1 -name '"'"'sess_*'"'"' -type f -cmin '"'"'+10080'"'"' -delete > /dev/null 2>&1\n' \
		"$_sess" > "$_dst" || return 1
	# cron REFUSES a group-writable file, which is the failure this mode pins down.
	chmod 755 "$_dst"
}

# redis, igbinary and mcrypt joined the set (#1069). Packages only; whatever else of the set a version
# lacks comes along. A module the mirror does not serve is left out with a warning, as h-add-web-php does: the entry
# stays pending and the smoke names the gap.
php_modules_apply() {
	local v p miss want="" touched="" gap=""
	while read -r v; do
		[ -n "$v" ] || continue
		miss=""
		for p in $(php_module_pkgs "$v"); do
			[ "$(dpkg-query -W -f='${db:Status-Status}' "$p" 2> /dev/null)" = installed ] || miss="$miss $p"
		done
		[ -n "$miss" ] || continue
		# shellcheck disable=SC2086 # one package per word
		if ! miss=$(filter_installable_php_pkgs "opcache:8.5" $miss 2> /dev/null); then
			echo "Warning: PHP $v: apt could not be asked for the missing modules, the next update tries again" >&2
			continue
		fi
		[ -n "$miss" ] || continue
		want="$want $miss"
		touched="$touched $v"
	done < <("$BIN/h-list-sys-php" plain 2> /dev/null)
	[ -n "$want" ] || return 0
	dpkg --configure -a > /dev/null 2>&1
	# shellcheck disable=SC2086 # one package per word
	apt_install_tolerant $want || true
	for p in $want; do
		[ "$(dpkg-query -W -f='${db:Status-Status}' "$p" 2> /dev/null)" = installed ] || gap="$gap $p"
	done
	[ -z "$gap" ] \
		|| echo "Warning: PHP modules not installed:$gap; the next update or h-add-web-php VERSION tries again" >&2
	for v in $touched; do
		systemctl reload-or-restart "php$v-fpm" > /dev/null 2>&1 \
			|| echo "Warning: php$v-fpm did not come back after its modules, check: systemctl status php$v-fpm" >&2
	done
	return 0
}

# The OPcache isolation drop-in in a customer version's FPM conf.d. The panel master has its own conf.d and keeps it.
OPCACHE_ISOLATION_INI='99-hestia-opcache-isolation.ini'
opcache_isolation_write() { # VERSION
	install -m 644 "$HESTIA/share/php-fpm/$OPCACHE_ISOLATION_INI" "/etc/php/$1/fpm/conf.d/$OPCACHE_ISOLATION_INI"
}

# A reload is enough for the workers to read it. A version whose FPM rejects its configuration with the drop-in loses
# it again and stays pending; a stopped one reads it when it starts.
opcache_isolation_apply() {
	local v f
	while read -r v; do
		[ -n "$v" ] || continue
		f=/etc/php/$v/fpm/conf.d/$OPCACHE_ISOLATION_INI
		cmp -s "$HESTIA/share/php-fpm/$OPCACHE_ISOLATION_INI" "$f" && continue
		if ! opcache_isolation_write "$v"; then
			echo "Warning: PHP $v: $f could not be written, the next update tries again" >&2
			continue
		fi
		if ! "/usr/sbin/php-fpm$v" -t > /dev/null 2>&1; then
			rm -f "$f"
			echo "Warning: php-fpm$v -t fails with $f, removed again; the OPcache of PHP $v stays shared" >&2
			continue
		fi
		systemctl -q is-active "php$v-fpm" 2> /dev/null || continue
		systemctl reload "php$v-fpm" > /dev/null 2>&1 \
			|| echo "Warning: php$v-fpm did not reload, its workers read $f on the next restart" >&2
	done < <("$BIN/h-list-sys-php" plain 2> /dev/null)
	return 0
}

# Same for the ionCube loader.
ioncube_pin_apply() {
	"$BIN/h-add-sys-ioncube" > /dev/null 2>&1
}

# The update path calls no h-add-sys-* of its own, so a moved pin reaches an installed box only here.
tachyon_pin_apply() {
	"$BIN/h-add-sys-tachyon" > /dev/null 2>&1 \
		|| echo "Warning: Tachyon is not at its pin yet, h-add-sys-tachyon failed; the next update tries again" >&2
	return 0
}

# The login alias content is the admin's once the file exists, owner and mode stay ours: the installer's
# chown -R /etc/dovecot* takes the group on a re-run, and dovecot then reads no alias. dovecot 2.4 only.
dovecot_login_aliases_ensure() {
	local f=/etc/dovecot/login-aliases
	[ -L "$f" ] && return 0
	if [ -f "$f" ]; then
		chown root:dovecot "$f" && chmod 640 "$f"
		return
	fi
	[ -e "$f" ] && return 0
	install -m 640 -o root -g dovecot "$HESTIA/share/dovecot/2.4/login-aliases" "$f"
}

# Patched, not copied: the operator may have edited the template and the addons set their macros in it. exim reads
# config.autogenerated, which only update-exim4.conf writes, so a restart alone would change nothing.
exim_template_patch() { # PATCH below share/updates/patches
	local tpl=/etc/exim4/exim4.conf.template
	local pf="$HESTIA/share/updates/patches/$1"
	[ -f "$tpl" ] && [ -f "$pf" ] || return 1
	patch --dry-run -F0 -s "$tpl" < "$pf" > /dev/null 2>&1 || return 1
	patch -F0 -s --no-backup-if-mismatch "$tpl" < "$pf" > /dev/null 2>&1 || return 1
	/usr/sbin/update-exim4.conf > /dev/null 2>&1 || return 1
	systemctl restart exim4 || return 1
	systemctl is-active --quiet exim4
}

# Authentication-Results carries rspamd's SPF and DMARC beside exim's iprev and DKIM, in one header.
exim_authresults_apply() {
	exim_template_patch 0.39/exim-authresults-rspamd.patch
}

exim_null_sender_domain_apply() {
	exim_template_patch 0.39/exim-null-sender-domain.patch
}

# No router delivers through local_delivery since exim hands every mailbox mail to dovecot over LMTP.
exim_local_delivery_off_apply() {
	exim_template_patch 0.43/exim-local-delivery.patch
}

# An application on the box saying HELO 127.0.0.1 was dropped as a bare IP.
exim_local_submission_apply() {
	exim_template_patch 0.45/exim-local-submission.patch \
		|| echo '[ ! ] /etc/exim4/exim4.conf.template did not take the accept for local submissions'
	return 0
}

# A relay without login gets its own transport, so the domain's pin can stay with a relay of its own.
exim_relay_source_apply() {
	exim_template_patch 0.45/exim-relay-source.patch \
		|| echo '[ ! ] /etc/exim4/exim4.conf.template did not take the relay transport'
	return 0
}

# A relay like SES refuses a forward for its foreign From, so forwards from Sieve go out directly.
exim_sieve_forward_direct_apply() {
	exim_template_patch 0.46/exim-sieve-forward-direct.patch \
		|| echo '[ ! ] /etc/exim4/exim4.conf.template did not take the router for forwards'
	return 0
}

# Same line as share/panel-caddy/hestia.conf, after the header block.
panel_logo_csp_apply() {
	local l='    header /images/custom/* Content-Security-Policy "default-src '"'none'; style-src 'unsafe-inline'; sandbox"'"'
	panel_caddy_site_edit "/^        -Server\$/{n;s|^    }\$|&\n\n    # An uploaded logo may be an SVG; opened directly, it runs no script in the panel origin.\n$l|}" \
		'header /images/custom/\*' || echo '[ ! ] /etc/caddy/hestia.conf did not take the logo CSP line, the old one is back.'
	return 0
}

# The link is the entry's condition; a box whose accent file is missing keeps the entry open.
pma_accent_apply() {
	"$BIN/h-update-sys-pma-accent" || echo '[ ! ] phpMyAdmin navigation not tinted'
	return 0
}

# The overlay never deletes, so without the rm light-green would stay in the theme list. The file is also the entry's
# condition: it goes only once every switch took, so a failed one leaves the entry open for the next run.
light_green_theme_off_apply() {
	local conf u failed=0
	if grep -qx "THEME='light-green'" "$HESTIA/conf/hestia.conf"; then
		"$BIN/h-change-sys-config-value" THEME light > /dev/null 2>&1 || failed=1
	fi
	for conf in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$conf" ] || continue
		grep -qx "THEME='light-green'" "$conf" || continue
		u=${conf%/user.conf}
		update_user_value "${u##*/}" '$THEME' light || failed=1
	done
	if [ "$failed" -eq 0 ]; then
		rm -f "$HESTIA/web/css/src/themes/light-green.css"
	else
		echo '[ ! ] a theme stayed on light-green; light-green.css stays, and the next update tries again.'
	fi
	return 0
}

# doveadm and delivery read a compressed mail raw without the plugin; only imap and pop3 loaded it.
dovecot_mail_compress_apply() {
	local f=/etc/dovecot/conf.d/10-mail.conf keep
	# The condition matches a longer line too; one changed by hand is the operator's.
	grep -qx 'mail_plugins = quota' "$f" || return 0
	keep=$(mktemp) && cp -p "$f" "$keep" || return 0
	sed -i 's/^mail_plugins = quota$/mail_plugins = mail_compress quota/' "$f"
	if doveconf -n > /dev/null 2>&1 && systemctl restart dovecot && systemctl is-active --quiet dovecot; then
		rm -f "$keep"
		return 0
	fi
	cat "$keep" > "$f"
	rm -f "$keep"
	systemctl restart dovecot
	echo '[ ! ] dovecot did not take mail_compress globally, doveadm still reads a compressed mail raw.'
	return 0
}

# nginx answers without TLS 0-RTT: the shipped line goes off, one changed by hand stays as it is.
nginx_early_data_off_apply() {
	local f=/etc/nginx/nginx.conf keep d='ssl_early_data                  '
	local c="# Off: 0-RTT is replayable, and with it on nginx 1.21.4 to 1.31.9 can be made to burn CPU"
	c+=" (CVE-2026-132779)."
	keep=$(mktemp) && cp -p "$f" "$keep" || return 0
	sed -i -E "s|^([[:space:]]*)${d}on;\$|\\1$c\\n\\1${d}off;|" "$f"
	# The condition finds the line anywhere in the file, the sed only in the shipped form.
	if cmp -s "$f" "$keep"; then
		rm -f "$keep"
		echo "[ ! ] ssl_early_data in $f is not in the shipped form and stays as it is: check it by hand."
		return 0
	fi
	if nginx_test > /dev/null 2>&1 && systemctl reload nginx && systemctl is-active --quiet nginx; then
		rm -f "$keep"
		return 0
	fi
	cat "$keep" > "$f"
	rm -f "$keep"
	systemctl reload nginx
	echo '[ ! ] nginx did not take ssl_early_data off, it stays on.'
	return 0
}

# The Sieve variant of 15-lda.conf for this dovecot, then a restart: a copy alone leaves dovecot started before its
# config, and the smoke reports that.
sieve_lda_conf_apply() {
	local f=/etc/dovecot/conf.d/15-lda.conf dir=2.3 keep
	[ "$(printf '%s\n2.4' "$(dovecot --version 2> /dev/null | cut -d. -f1,2)" | sort -V | head -1)" = '2.4' ] && dir=2.4
	keep=$(mktemp) && cp -p "$f" "$keep" || return 0
	# Through > so the file keeps its inode, owner and mode.
	cat "$HESTIA/share/dovecot/$dir/sieve/15-lda.conf" > "$f"
	if doveconf -n > /dev/null 2>&1 && systemctl restart dovecot && systemctl is-active --quiet dovecot; then
		rm -f "$keep"
		return 0
	fi
	cat "$keep" > "$f"
	rm -f "$keep"
	systemctl restart dovecot
	echo '[ ! ] dovecot did not take the new 15-lda.conf, the old one is back.'
	return 0
}

# reject mails its refusal to the envelope sender, forged in most spam. A script that still uses it no longer compiles,
# and its mail goes to the inbox instead, so nothing is lost.
sieve_reject_off_apply() {
	local f=/etc/dovecot/conf.d/90-sieve.conf keep
	local c='# reject mails its refusal to the envelope sender, which spam forges: backscatter.'
	[ -f "$f" ] || return 0
	grep -qE -- '-reject$|^  reject = no$' "$f" && return 0
	keep=$(mktemp) && cp -p "$f" "$keep" || return 0
	# Rewritten through > so the file keeps its inode, owner and mode.
	if grep -q '^#sieve_extensions {' "$keep"; then
		awk -v c="$c" '
			{ print }
			/^#sieve_extensions \{/ { b = 1 }
			b && /^#}$/ { print c; print "sieve_extensions {"; print "  reject = no"; print "}"; b = 0 }' "$keep" > "$f"
	else
		awk -v c="$c" '
			/^[[:space:]]*sieve_extensions = \+notify \+imapflags$/ {
				i = $0; sub(/[^[:space:]].*/, "", i); print i c; print $0 " -reject"; next
			}
			{ print }' "$keep" > "$f"
	fi
	# The manifest's file_contains is a substring test, so a line extended by hand still lands here.
	if cmp -s "$keep" "$f"; then
		rm -f "$keep"
		echo '[ * ] sieve_extensions in 90-sieve.conf was changed by hand and stays as it is; Sieve reject is still on.'
		return 0
	fi
	if doveconf -n > /dev/null 2>&1 && systemctl restart dovecot && systemctl is-active --quiet dovecot; then
		rm -f "$keep"
		return 0
	fi
	cat "$keep" > "$f"
	rm -f "$keep"
	systemctl restart dovecot
	echo '[ ! ] dovecot did not take the Sieve reject switch-off; reject still answers the envelope sender.'
	return 0
}

# A line system_crontab_write writes, added alone: the rest of the crontab is operator surface (#972). Renamed in, as
# there: the crontabs directory is sticky, where opening the file is EACCES even for root.
hestia_crontab_line_add() { # COMMAND LINE WHAT
	local ct='/var/spool/cron/crontabs/hestia' tmp="/var/spool/cron/crontabs/.hestia.$$"
	# Empty counts as missing: the daily repair writes it whole, with this line.
	[ -s "$ct" ] || return 0
	grep -qF -- "$1" "$ct" && return 0
	if { sed -e '$a\' "$ct" && echo "$2"; } > "$tmp" \
		&& chmod 600 "$tmp" && chown hestia:hestia "$tmp" && mv -f "$tmp" "$ct"; then
		return 0
	fi
	rm -f "$tmp"
	echo "[ ! ] The hestia crontab did not take $3."
	return 0
}

ptr_check_cron_apply() {
	hestia_crontab_line_add h-check-sys-ip-ptr "50 03 * * * sudo $HESTIA/bin/h-check-sys-ip-ptr" \
		'the daily reverse DNS check of the system IPs'
	# Once now, so the banner does not wait for the first night.
	"$HESTIA/bin/h-check-sys-ip-ptr" > /dev/null 2>&1 || echo '[ ! ] The reverse DNS check did not run, the night will.'
	return 0
}

# The mysql/mysqldump names for whoever still types them: from 11.x they sit in mariadb-client-compat, which
# mariadb-client only recommends; 10.11 ships them itself and has no such package. Pinned to the client's
# version, so this never upgrades the client and with it the server.
mariadb_compat_apply() {
	local v avail out
	case "$(dpkg-query -W -f='${db:Status-Abbrev}' mariadb-client 2> /dev/null)" in ii*) ;; *) return 0 ;; esac
	# No pipe into grep -q: under the installer's pipefail apt-cache dies of SIGPIPE and the test reads false.
	avail=$(apt-cache madison mariadb-client-compat 2> /dev/null)
	[ -n "$avail" ] || return 0
	v=$(dpkg-query -W -f='${Version}' mariadb-client 2> /dev/null)
	# The MariaDB repo lists only its newest version, and a client behind it must not stop an update.
	if [[ "$avail" != *" $v |"* ]]; then
		echo "[ ! ] mariadb-client-compat $v is not in the index, the client is behind its repo:" \
			"upgrade MariaDB, then apt-get install mariadb-client-compat"
		return 0
	fi
	# A convenience package: a failure is a warning and never stops an install or an update.
	if ! out=$(DEBIAN_FRONTEND=noninteractive apt-get -y -qq -o DPkg::Lock::Timeout=300 \
		install "mariadb-client-compat=$v" 2>&1); then
		echo "[ ! ] mariadb-client-compat could not be installed, no mysql/mysqldump names: ${out##*$'\n'}"
	fi
	return 0
}

# The panel translates only under a locale that is not C: glibc 2.39+ ignores LANGUAGE under C.UTF-8 (#1157),
# and web/inc/i18n.php asks for en_US.UTF-8 first. Ubuntu's image lacks the locales package. The line goes into
# /etc/locale.gen because a locales upgrade regenerates from there, and Debian's locale-gen ignores an argument
# and still returns 0, so the answer comes from locale -a.
panel_locale_apply() {
	locale_present en_US.UTF-8 && return 0
	locale_generate en_US.UTF-8 || return 1
	# Measured: a running panel FPM keeps English until it restarts. update.sh stops it anyway, a direct call does not.
	if systemctl is-active --quiet hestia-php; then
		systemctl restart hestia-php
	fi
	return 0
}

# The panel's default language follows the system locale where a catalog exists (#1164), en otherwise. Read from
# the file, not from this shell: the installer runs in whatever LANG the admin's SSH session brought along.
panel_language_follow_system() {
	local lang
	# Under the installer's pipefail a missing file or LANG line fails the assignment, and errexit would end the run.
	lang=$(grep -m1 '^LANG=' /etc/default/locale 2> /dev/null | cut -d= -f2 | tr -d '"' | cut -d_ -f1) || lang=''
	[[ "$lang" =~ ^[a-z]{2,3}$ ]] && [ "$lang" != en ] || return 0
	language_offered "$lang" || return 0
	if "$BIN/h-change-sys-language" "$lang" > /dev/null \
		&& "$BIN/h-change-user-language" "$HESTIA_ADMIN" "$lang" > /dev/null; then
		echo "[ * ] Panel language follows the system locale: $lang"
	else
		echo "[ ! ] Panel language could not be set to $lang, it stays en" >&2
	fi
}

# The rules for a new account name, without dependencies: include/main.sh and the install wizard, which runs before
# hestia.conf exists, read the same ones. Each prints why a name is refused and returns 0, or prints nothing and
# returns 1.

# Names a service account owns, or will own once its component is installed. passwd and group know only today's box,
# so a curated list is the only way to keep a later component's name free.
login_name_reserved_reason() {
	local name="${1,,}" reserved r
	reserved=(
		# ours
		hestia hestia-users hestia-alias procvis sftp-jailed
		# always installed
		nginx apache2 www-data caddy php mysql mariadb phpmyadmin
		# standard profile + optional components (h-add-sys-*, h-add-user-*)
		exim dovecot dovenull rspamd roundcube tachyon crowdsec fail2ban
		docker containerd proftpd ftp clamav postgres postgresql redis opensearch filemanager
		# MariaDB/MySQL database names, and sudo (that group always has sudo rights)
		aria aria_log mysql_upgrade ib ib_buffer ddl ddl_recovery performance sudo
		# with a one-letter database, mys and m_s make a grant that covers mysql while _ is a wildcard; mysq by decision
		mys m_s mysq
		# h-backup-server writes server.*.tar into the same /backup namespace as customer archives
		server
		# the user name the log commands read as the global activity log
		system
	)
	for r in "${reserved[@]}"; do
		if [ "$name" = "$r" ]; then
			echo 'is reserved for system use'
			return 0
		fi
	done
	# h-add-user-docker names the companion account <user>-docker
	if [ "${name%-docker}" != "$name" ]; then
		echo 'is reserved: -docker is the companion suffix'
		return 0
	fi
	return 1
}

# Length and form of a new user name; the reserved names are login_name_reserved_reason's.
new_user_name_refusal() {
	# A database is <user>_<name>: with a one- or two-letter prefix, a wildcard grant reaches far more names.
	if [ ${#1} -lt 3 ]; then
		echo 'is too short: at least 3 characters'
		return 0
	fi
	if ! [[ "$1" =~ ^[a-zA-Z][-_[:alnum:]]{0,28}[[:alnum:]]$ ]] || [ "$1" != "${1//[^[:ascii:]]/}" ]; then
		echo 'is not valid: 3 to 30 characters, a letter first, a letter or digit last, letters, digits, - or _ between'
		return 0
	fi
	return 1
}

# Ports HestiaRE declares for its own listeners (#730), derived from the shipped configs so a
# listener added later cannot fall out. Nothing is bound at wizard time, so a live check cannot
# replace it. Excluded: comment lines, *.php (vendored code declares ports too), IP octets.

# (?!...) drops comment lines, \K keeps the number, (?![\d.]) stops an IP octet reading as a port.
PORT_DECL_RE='^(?!\s*(?:#|;|//|--)).*?(?:listen[\s=]+(?:[0-9a-fA-F.:\[\]*]+:)?|127\.0\.0\.1:|localhost:|https?://:|[a-z_]*port\s*=\s*['"'"'"]?)\K\d{2,5}(?![\d.])'

# The panel's own port is no conflict for the panel; read from the template so it follows.
panel_port_shipped() {
	local root="${1:-${HESTIA:-/usr/local/hestia}}"
	sed -n 's|^[[:space:]]*https\?://:\([0-9]\{2,5\}\).*|\1|p' "$root/share/panel-caddy/hestia.conf" 2> /dev/null | head -n1
}

# PORT<TAB>SOURCE. Empty is a broken tree, not a free choice: return 1 so the callers refuse.
reserved_ports() {
	local root="${1:-${HESTIA:-/usr/local/hestia}}" own out
	own=$(panel_port_shipped "$root")
	out=$(grep -rPnoi --exclude='*.php' "$PORT_DECL_RE" "$root/share" "$root/include" 2> /dev/null \
		| sed "s|^$root/||" \
		| awk -F: '{print $NF"\t"$1}' \
		| awk -v own="$own" '$1 != own' | sort -u)
	[ -n "$out" ] || return 1
	printf '%s\n' "$out"
}

# Listener and proxies both declare the port, so the most specific wins; unknown ones by path.
reserved_port_owner() {
	local port="$1" root="${2:-${HESTIA:-/usr/local/hestia}}" src
	src=$(reserved_ports "$root" \
		| awk -v p="$port" '$1 == p {rank = 4; if ($2 ~ /panel-caddy\/webmail-/) rank = 1; else if ($2 ~ /panel-caddy/) rank = 2; else if ($2 ~ /firewall\/rules.conf/) rank = 5; else if ($2 ~ /^share\//) rank = 3; print rank "\t" $2}' \
		| sort -k1,1n | head -n1 | cut -f2) || return 1
	[ -n "$src" ] || return 1
	case "$src" in
		*/panel-caddy/webmail-roundcube.conf) echo "the Roundcube webmail listener" ;;
		*/panel-caddy/webmail-tachyon.conf) echo "the SnappyMail/Tachyon webmail listener" ;;
		*/panel-caddy/*) echo "the panel webserver ($(basename "$src"))" ;;
		*/nginx/*) echo "nginx ($(basename "$src"))" ;;
		*/apache2/*) echo "apache2 ($(basename "$src"))" ;;
		*/crowdsec*) echo "the CrowdSec local API" ;;
		*/mysql/*) echo "the database server" ;;
		*/dovecot/*) echo "dovecot ($(basename "$src"))" ;;
		*/firewall/rules.conf) echo "the firewall rule set" ;;
		*/db.sh) echo "the database stack" ;;
		*/web-model.sh) echo "the web stack backend (WEB_PORT/WEB_SSL_PORT)" ;;
		*) echo "$src" ;;
	esac
}

# One validator for wizard and h-change-sys-port.
panel_port_refusal() {
	local port="$1" root="${2:-${HESTIA:-/usr/local/hestia}}" owner
	if [[ ! "$port" =~ ^[0-9]+$ ]]; then
		echo "must be a number"
		return 1
	fi
	# Below 1024 needs root and collides with the web stack.
	if [ "$port" -lt 1024 ] || [ "$port" -gt 65535 ]; then
		echo "must be between 1024 and 65535"
		return 1
	fi
	if ! reserved_ports "$root" > /dev/null; then
		echo "the reserved-port scan found no listener declaration under $root - refusing to validate against an empty set"
		return 1
	fi
	if owner=$(reserved_port_owner "$port" "$root"); then
		echo "reserved for $owner"
		return 1
	fi
	return 0
}

# What is bound right now: little during the install, decisive on a live box.
panel_port_live_holder() {
	local port="$1" line name
	line=$(ss -H -tlnp 2> /dev/null | awk -v p="[:.]$port$" '$4 ~ p {print; exit}')
	[ -n "$line" ] || return 1
	# Without root the process column is empty and $NF would be the peer address.
	name=$(sed -n 's/.*users:((\"\([^\"]*\)\".*/\1/p' <<< "$line")
	echo "${name:-an unidentified process (run as root to name it)}"
}
