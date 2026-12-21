#!/bin/bash
# Customer PHP-FPM: one master per customer and version, as the systemd instance hestia-php<ver>-fpm@<user>. Its pools
# live in /etc/php/<ver>/fpm/users/<user>/, its [global] beside them; the version master php<ver>-fpm keeps only the
# dummy pool and anchors restart, reload and boot. Socket paths stay as they were, so no vhost knows about any of this.
# Keep in step with share/php-fpm/hestia-php-fpm@.service and share/php-fpm/php-fpm-user.conf.

CUSTOMER_FPM_UNIT_SRC="$HESTIA/share/php-fpm/hestia-php-fpm@.service"
CUSTOMER_FPM_GLOBAL_SRC="$HESTIA/share/php-fpm/php-fpm-user.conf"

customer_fpm_unit() { echo "hestia-php$1-fpm@$2.service"; }
customer_fpm_dir() { echo "/etc/php/$1/fpm/users/$2"; }

# customer_fpm_unit_write VERSION: the template unit of one version; 0 changed, 1 unchanged, 2 not written.
customer_fpm_unit_write() {
	local f="/etc/systemd/system/hestia-php$1-fpm@.service" new
	new=$(sed "s|%version%|$1|g" "$CUSTOMER_FPM_UNIT_SRC") || return 2
	[ -f "$f" ] && [ "$(< "$f")" = "$new" ] && return 1
	{ printf '%s\n' "$new" > "$f" && chmod 644 "$f"; } 2> /dev/null || return 2
}

# customer_fpm_users VERSION: every customer with a pool dir or an enabled instance of that version, so an instance
# whose last pool went is found as well.
customer_fpm_users() {
	local d w
	{
		for d in /etc/php/"$1"/fpm/users/*/; do
			[ -e "$d" ] || continue
			d=${d%/}
			echo "${d##*/}"
		done
		for w in /etc/systemd/system/php"$1"-fpm.service.wants/hestia-php"$1"-fpm@*.service; do
			[ -e "$w" ] || [ -L "$w" ] || continue
			w=${w##*@}
			echo "${w%.service}"
		done
	} | sort -u
}

# customer_fpm_versions USER: every version the customer has a pool dir or an enabled instance on.
customer_fpm_versions() {
	local d v w
	{
		for d in /etc/php/*/fpm/users/"$1"/; do
			[ -e "$d" ] || continue
			v=${d#/etc/php/}
			echo "${v%%/*}"
		done
		for w in /etc/systemd/system/php*-fpm.service.wants/hestia-php*-fpm@"$1".service; do
			[ -e "$w" ] || [ -L "$w" ] || continue
			w=${w##*/hestia-php}
			echo "${w%%-fpm@*}"
		done
	} | sort -u
}

# Sockets of the customer's pools that another process still listens on: the instance would refuse its whole start
# over one of them, every site of the customer with it.
customer_fpm_foreign_sockets() {
	local unit="$1" dir="$2" cg procs s pids p listen held=''
	cg=$(systemctl show -p ControlGroup --value "$unit" 2> /dev/null)
	procs=''
	[ -n "$cg" ] && procs=$(cat "/sys/fs/cgroup$cg/cgroup.procs" 2> /dev/null)
	listen=$(ss -Hxlp 2> /dev/null)
	for s in $(sed -n 's/^[[:space:]]*listen[[:space:]]*=[[:space:]]*\(\/[^[:space:]]*\).*/\1/p' "$dir"/*.conf 2> /dev/null); do
		pids=$(awk -v p="$s" '$5 == p' <<< "$listen" | grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u)
		for p in $pids; do
			grep -qx "$p" <<< "$procs" || {
				held="$held $s"
				break
			}
		done
	done
	echo "${held# }"
}

# customer_fpm_test USER VERSION: write the customer's [global] for VERSION and test it with all their pools there, and
# with the admin's ini of the customer as the unit reads it. PHP starts despite a broken ini line, so that is a warning.
customer_fpm_test() {
	local user="$1" ver="$2" global new out scan msg
	global="/etc/php/$ver/fpm/users/$user.conf"
	new=$(sed -e "s|%version%|$ver|g" -e "s|%user%|$user|g" "$CUSTOMER_FPM_GLOBAL_SRC") || return 1
	[ -f "$global" ] && [ "$(< "$global")" = "$new" ] || { printf '%s\n' "$new" > "$global" && chmod 644 "$global"; }
	scan=$(sed -n 's/^Environment=PHP_INI_SCAN_DIR=//p' "/etc/systemd/system/hestia-php$ver-fpm@.service" 2> /dev/null)
	# Set but empty, PHP_INI_SCAN_DIR would drop conf.d as well: a unit without the line tests without it.
	if ! out=$(
		if [ -n "$scan" ]; then export PHP_INI_SCAN_DIR="${scan//%i/$user}"; else unset PHP_INI_SCAN_DIR; fi
		"/usr/sbin/php-fpm$ver" -t --fpm-config "$global" 2>&1
	); then
		# The ini's syntax errors come first, so the cause the test failed on is looked for without them.
		msg=$(grep -vF "$CONF_DIR/users/$user/php/" <<< "$out" | grep -m1 -iE 'error')
		[ -n "$msg" ] || msg=$(grep -m1 -iE 'error' <<< "$out")
		echo "Error: the PHP $ver master of $user fails its test, left as it runs: $msg" >&2
		return 1
	fi
	grep -E "$CONF_DIR/users/$user/php/" <<< "$out" | sed "s/^/Warning: PHP $ver of $user: /" | head -n 5 >&2
	return 0
}

# customer_fpm_sync USER VERSION [ensure]: bring the customer's master of VERSION in line with their pools on disk.
# With pools: write [global], test, enable, and reload a running master or start it. Without: disable and stop, and the
# [global] goes. 'ensure' leaves a running master alone (a version restart has just restarted it through PartOf).
# A failed test or a socket still held elsewhere leaves the running master as it was and returns 1.
customer_fpm_sync() {
	local user="$1" ver="$2" mode="${3-}" dir unit global held _
	dir=$(customer_fpm_dir "$ver" "$user")
	unit=$(customer_fpm_unit "$ver" "$user")
	global="/etc/php/$ver/fpm/users/$user.conf"
	if ! compgen -G "$dir/*.conf" > /dev/null; then
		systemctl disable --now "$unit" > /dev/null 2>&1
		systemctl reset-failed "$unit" > /dev/null 2>&1
		rm -f "$global"
		rmdir "$dir" 2> /dev/null
		return 0
	fi
	[ -f "/etc/systemd/system/hestia-php$ver-fpm@.service" ] || {
		echo "Error: PHP $ver has no customer master unit, run h-add-web-php $ver" >&2
		return 1
	}
	[ "$mode" = 'ensure' ] && systemctl is-active --quiet "$unit" && systemctl is-enabled --quiet "$unit" 2> /dev/null \
		&& return 0
	customer_fpm_test "$user" "$ver" || return 1
	systemctl is-enabled --quiet "$unit" 2> /dev/null || systemctl enable --quiet "$unit" > /dev/null 2>&1
	# A socket is free a moment after the master that held it reloaded.
	for _ in $(seq 1 50); do
		held=$(customer_fpm_foreign_sockets "$unit" "$dir")
		[ -z "$held" ] && break
		sleep 0.1
	done
	if [ -n "$held" ]; then
		echo "Error: another PHP-FPM master still listens on $held, the PHP $ver master of $user left as it runs" >&2
		return 1
	fi
	if systemctl is-active --quiet "$unit"; then
		systemctl reload "$unit" > /dev/null 2>&1 || {
			echo "Error: the PHP $ver master of $user did not reload: journalctl -u $unit" >&2
			return 1
		}
	else
		systemctl reset-failed "$unit" > /dev/null 2>&1
		systemctl start "$unit" > /dev/null 2>&1 || {
			echo "Error: the PHP $ver master of $user did not start: journalctl -u $unit" >&2
			return 1
		}
	fi
	return 0
}

# customer_fpm_sync_user USER [VERSION] [ensure]: every version of the customer, or only VERSION; one failure does not
# stop the others.
customer_fpm_sync_user() {
	local v rc=0
	for v in ${2:-$(customer_fpm_versions "$1")}; do
		customer_fpm_sync "$1" "$v" "${3-}" || rc=1
	done
	return "$rc"
}

# Customer PHP CPU cap (#212).
#
# Defense in depth, not a per-customer limit: all customer php-fpm masters share one
# slice, so a hammered site or a runaway PHP loop cannot take panel, mail, database
# and ssh down with it. Each customer's own master (hestia-php<ver>-fpm@<user>, customer_fpm_sync)
# names the slice in its unit and is a cgroup of its own inside it; the version masters
# keep only their dummy pool and get it through the drop-in below.
#
# The panel PHP is a different master (hestia-php.service, /etc/php/hestia) and stays
# outside. The per-user filemanager pools (fm-<user>.conf) live in the customer's master
# and are inside the cap - they are that customer's own load.
#
# Every dash in the name is a level, so the cgroup is
# hestia.slice/hestia-customer.slice/hestia-customer-php.slice; systemd creates both
# parents implicitly and neither carries a limit of its own.
#
# The value is computed at boot, see sbin/hestia-customer-php-limit.

CUSTOMER_PHP_SLICE='hestia-customer-php.slice'
CUSTOMER_PHP_LIMIT_UNIT='hestia-customer-php-limit.service'
CUSTOMER_PHP_DROPIN='hestia-slice.conf'

# Derived from what is on disk, never a list: a version installed later must not fall
# out of the cap because nobody remembered to add it here. "hestia" is the panel master.
customer_php_versions() {
	local d ver
	for d in /etc/php/*/fpm; do
		[ -d "$d" ] || continue
		ver=$(basename "$(dirname "$d")")
		[ "$ver" = 'hestia' ] && continue
		[ -f "/lib/systemd/system/php$ver-fpm.service" ] \
			|| [ -f "/usr/lib/systemd/system/php$ver-fpm.service" ] || continue
		echo "$ver"
	done
}

# Wants= as well as After=: with ordering alone, a master started outside the boot
# transaction would come up before the cap was ever computed.
customer_php_slice_dropin() {
	local version="$1" dir="/etc/systemd/system/php$1-fpm.service.d"
	[ -n "$version" ] || return 1
	mkdir -p "$dir" || return 1
	cat > "$dir/$CUSTOMER_PHP_DROPIN" <<- DROPIN
		# Written by sbin/hestia-customer-php-limit on every run. Do not edit.
		[Unit]
		Wants=$CUSTOMER_PHP_LIMIT_UNIT
		After=$CUSTOMER_PHP_LIMIT_UNIT

		[Service]
		Slice=$CUSTOMER_PHP_SLICE
	DROPIN
	chmod 644 "$dir/$CUSTOMER_PHP_DROPIN"
}

# The LIVE cgroup, never the Slice property: the property reads the new value the moment
# the drop-in is written, while the running master stays in its old cgroup until it is
# restarted. Comparing configuration against configuration is how a whole fleet reported
# itself capped with every master still in system.slice.
customer_php_in_slice() {
	case "$(systemctl show -p ControlGroup --value "php$1-fpm" 2> /dev/null)" in
		*/"$CUSTOMER_PHP_SLICE"/*) return 0 ;;
	esac
	return 1
}

# ONE reader for the configured share, range check included: the boot script and the smoke check
# both ask here, so a value the script refuses cannot be reported anywhere as configured.
#
# Sets variables instead of echoing: a $(...) caller would run it in a subshell, and the raw value
# needed for the warning would never come back.
#   CUSTOMER_PHP_PERCENT      the effective share, always usable
#   CUSTOMER_PHP_PERCENT_RAW  what the file actually said, only when it was refused
# Returns 1 when the file said something else, so the caller can say so out loud.
CUSTOMER_PHP_PERCENT_DEFAULT=75
customer_php_percent() {
	local raw
	# Read, never source: an admin-edited file should not execute, and this is one scalar.
	raw=$(sed -n 's/^[[:space:]]*CUSTOMER_PHP_CPU_PERCENT[[:space:]]*=[[:space:]]*\([0-9]\{1,4\}\)[[:space:]]*$/\1/p' \
		/etc/hestia/limits.conf 2> /dev/null | tail -n1)
	CUSTOMER_PHP_PERCENT_RAW=''
	# Range-checked, not just parsed: one extra digit would otherwise read as "more machine
	# than exists" and quietly lift the cap.
	if [[ "$raw" =~ ^[0-9]+$ ]] && [ "$raw" -ge 10 ] && [ "$raw" -le 100 ]; then
		CUSTOMER_PHP_PERCENT="$raw"
		return 0
	fi
	CUSTOMER_PHP_PERCENT="$CUSTOMER_PHP_PERCENT_DEFAULT"
	CUSTOMER_PHP_PERCENT_RAW="${raw:-unset}"
	return 1
}

# The enforced value, from the cgroup the kernel actually reads. Empty means uncapped, in
# both of its shapes: an inactive slice has no directory, and a slice whose quota was removed
# loses the cpu controller, so cpu.max is gone rather than reading "max".
customer_php_cpu_max() {
	local cg
	cg=$(systemctl show -p ControlGroup --value "$CUSTOMER_PHP_SLICE" 2> /dev/null)
	[ -n "$cg" ] || return 1
	cat "/sys/fs/cgroup$cg/cpu.max" 2> /dev/null
}

customer_php_slice_remove() {
	local dir="/etc/systemd/system/php$1-fpm.service.d"
	[ -n "$1" ] || return 1
	rm -f "$dir/$CUSTOMER_PHP_DROPIN"
	rmdir "$dir" 2> /dev/null
	return 0
}

# One writer for the wiring: the boot unit. This installs only what has to exist before it
# can run - the unit files and the config file - and then lets it do the rest, so there is no
# second copy of the drop-in logic to drift.
#
# Idempotent and safe on a half-built box: the installer calls it while PHP versions are
# still arriving, and h-add-web-php calls it again for each new one.
customer_php_limit_apply() {
	local src="${HESTIA:-/usr/local/hestia}/share/limits"

	[ -d "$src/systemd" ] || {
		echo "Warning: $src/systemd missing - customer PHP cap not installed" >&2
		return 1
	}
	install -m 644 "$src/systemd/$CUSTOMER_PHP_SLICE" "/etc/systemd/system/$CUSTOMER_PHP_SLICE" || return 1
	install -m 644 "$src/systemd/$CUSTOMER_PHP_LIMIT_UNIT" "/etc/systemd/system/$CUSTOMER_PHP_LIMIT_UNIT" || return 1

	# Seeded once. The file is the admin's, and an update that rewrote it would silently undo
	# a deliberate value.
	[ -f /etc/hestia/limits.conf ] || install -m 644 "$src/limits.conf" /etc/hestia/limits.conf

	systemctl daemon-reload
	systemctl enable "$CUSTOMER_PHP_LIMIT_UNIT" > /dev/null 2>&1
	# restart, not start: it is RemainAfterExit, so a start on an already-finished unit does
	# nothing at all - and doing the work again is the point of every caller.
	systemctl restart "$CUSTOMER_PHP_LIMIT_UNIT" > /dev/null 2>&1
	return 0
}

# ionCube loader (#1069). Loads before OPcache via priority 10; a new pin reaches the versions only through
# h-add-sys-ioncube, the fetch alone leaves every installed ioncube.so on the old loader.

IONCUBE_DIR="/usr/local/lib/ioncube"
IONCUBE_PIN_FILE="$IONCUBE_DIR/hestia-pin"
IONCUBE_URL="https://downloads.ioncube.com/loader_downloads"
# downloads.ioncube.com has no AAAA.
IONCUBE_MIRROR="https://hestiare.com/ioncube"

ioncube_arch() {
	case "$(dpkg --print-architecture 2> /dev/null)" in
		amd64) echo "x86-64" ;;
		arm64) echo "aarch64" ;;
		*) return 1 ;;
	esac
}

ioncube_fetch() {
	local ver arch sum
	ver=$(manifest_get '.software_versions.ioncube')
	arch=$(ioncube_arch) || {
		echo "ERROR: no ionCube loader for architecture $(dpkg --print-architecture 2> /dev/null)"
		return 1
	}
	sum=$(manifest_get ".software_versions.ioncube_sha256[\"$arch\"]")
	{ [ -n "$ver" ] && [ "$ver" != null ] && [ -n "$sum" ] && [ "$sum" != null ]; } || {
		echo "ERROR: share/manifest.json carries no ionCube pin for $arch"
		return 1
	}
	ioncube_intact "$ver" && return 0
	# Again under the lock: a parallel run may have fetched it meanwhile.
	ioncube_lock -x || return 1
	if ioncube_intact "$ver"; then
		ioncube_unlock
		return 0
	fi
	ioncube_fetch_locked "$ver" "$arch" "$sum"
	local rc=$?
	ioncube_unlock
	return "$rc"
}

# The payload, not just the pin file we wrote ourselves.
ioncube_intact() {
	[ "$(cat "$IONCUBE_PIN_FILE" 2> /dev/null)" = "$1" ] || return 1
	(cd "$IONCUBE_DIR" && sha256sum --quiet -c hestia-sums > /dev/null 2>&1)
}

# -x swaps IONCUBE_DIR, -s copies a loader out of it.
ioncube_lock() {
	# Not nestable: a second fd blocks on our own lock, and the shared variable would orphan the first.
	if [ -n "${IONCUBE_LOCK_FD:-}" ]; then
		echo "ERROR: the ionCube lock is already held by this run"
		return 1
	fi
	mkdir -p /run/hestia || return 1
	exec {IONCUBE_LOCK_FD}> /run/hestia/ioncube.lock || {
		unset IONCUBE_LOCK_FD
		return 1
	}
	flock -n "$1" "$IONCUBE_LOCK_FD" && return 0
	# Said once, so a panel call stuck behind a slow download does not look hung.
	echo "Waiting for the ionCube lock held by another run..."
	flock "$1" -w 900 "$IONCUBE_LOCK_FD" && return 0
	echo "ERROR: the ionCube lock is held by another run"
	ioncube_unlock
	return 1
}

ioncube_unlock() {
	exec {IONCUBE_LOCK_FD}>&-
	unset IONCUBE_LOCK_FD
}

ioncube_fetch_locked() {
	local ver="$1" arch="$2" sum="$3" name tmp src ok=""
	name="ioncube_loaders_lin_${arch}_${ver}.tar.gz"
	# Left by a run killed mid-swap; nobody else can own one while we hold -x.
	rm -rf "${IONCUBE_DIR%/*}"/.ioncube.*
	# Same filesystem, so the swap below is two renames.
	mkdir -p "${IONCUBE_DIR%/*}" && tmp=$(mktemp -d "${IONCUBE_DIR%/*}/.ioncube.XXXXXX") || return 1
	# Judged by the sum, not by wget: a portal answers 200 too.
	for src in "$IONCUBE_URL" "$IONCUBE_MIRROR"; do
		wget "$src/$name" --timeout=30 --tries=3 --retry-connrefused --quiet -O "$tmp/$name" || continue
		if [ "$(sha256sum "$tmp/$name" | cut -d' ' -f1)" = "$sum" ]; then
			ok=yes
			break
		fi
		echo "WARNING: $src/$name does not match its pinned sha256"
	done
	if [ -z "$ok" ]; then
		echo "ERROR: no source delivered $name with its pinned sha256"
		rm -rf "$tmp"
		return 1
	fi
	# The archive ships group-writable files; modes last, so our two files do not follow the umask.
	if ! tar -xzf "$tmp/$name" -C "$tmp" --no-same-owner --no-same-permissions \
		|| ! (cd "$tmp/ioncube" && sha256sum ioncube_loader_lin_*.so > hestia-sums) \
		|| ! printf '%s\n' "$ver" > "$tmp/ioncube/hestia-pin" \
		|| ! chmod 0755 "$tmp/ioncube" || ! find "$tmp/ioncube" -type f -exec chmod 0644 {} +; then
		rm -rf "$tmp"
		return 1
	fi
	if [ -e "$IONCUBE_DIR" ] && ! mv "$IONCUBE_DIR" "$tmp/old"; then
		rm -rf "$tmp"
		return 1
	fi
	if ! mv "$tmp/ioncube" "$IONCUBE_DIR"; then
		[ -e "$tmp/old" ] && mv "$tmp/old" "$IONCUBE_DIR"
		rm -rf "$tmp"
		return 1
	fi
	rm -rf "$tmp"
}

# -n: a broken ioncube.ini must not break the lookup.
ioncube_ext_dir() {
	[ -x "/usr/bin/php$1" ] || return 1
	"/usr/bin/php$1" -n -r 'echo PHP_EXTENSION_DIR;' 2> /dev/null
}

# rc 3: ionCube ships no loader for this version (8.0, and 8.6 so far).
ioncube_version_apply() {
	local rc
	ioncube_lock -s || return 1
	ioncube_version_apply_locked "$1"
	rc=$?
	ioncube_unlock
	return "$rc"
}

ioncube_version_apply_locked() {
	local v="$1" ext
	ext=$(ioncube_ext_dir "$v") && [ -d "$ext" ] || return 1
	[ -f "$IONCUBE_DIR/ioncube_loader_lin_$v.so" ] || return 3
	install -m 0644 "$IONCUBE_DIR/ioncube_loader_lin_$v.so" "$ext/ioncube.so" || return 1
	# JIT cannot run next to the loader anyway; with a buffer, 8.4 warns on every FPM reload.
	printf '; priority=10\nzend_extension=ioncube.so\nopcache.jit_buffer_size=0\n' \
		> "/etc/php/$v/mods-available/ioncube.ini" && chmod 0644 "/etc/php/$v/mods-available/ioncube.ini" || return 1
	phpenmod -v "$v" ioncube || return 1
	# FPM has its own conf.d, and its reload returns before the new master loads anything.
	if ! "/usr/bin/php$v" -v 2> /dev/null | grep -q 'ionCube' \
		|| ! "/usr/sbin/php-fpm$v" -v 2> /dev/null | grep -q 'ionCube'; then
		ioncube_version_remove "$v"
		return 1
	fi
	if ! ioncube_fpm_reload "$v"; then
		ioncube_version_remove "$v"
		return 1
	fi
}

# A master stopped on purpose stays stopped.
ioncube_fpm_reload() {
	systemctl is-active --quiet "php$1-fpm" || return 0
	systemctl reload "php$1-fpm" > /dev/null 2>&1
}

# The .so belongs to no package, so a purge would leave it behind. Takes no lock: callers may hold one.
ioncube_version_remove() {
	local v="$1" ext
	[ -f "/etc/php/$v/mods-available/ioncube.ini" ] && phpdismod -v "$v" ioncube
	rm -f "/etc/php/$v/mods-available/ioncube.ini"
	ext=$(ioncube_ext_dir "$v") && [ -n "$ext" ] && rm -f "$ext/ioncube.so"
	# rc is the reload's: the files are gone either way, a running master may still hold the loader.
	ioncube_fpm_reload "$v"
}

# File manager: which web server carries the private listener, and what it needs besides the per-customer vhosts.
# Keep in step with share/filemanager/{nginx,apache}.tpl.

FM_CODE_SRC="$HESTIA/share/filemanager/fm"
FM_CODE_DIR="/usr/share/filemanager/fm"
FM_SECRET_FILE="/etc/hestia/conf/.filemanager.key"
FM_ROUTE="/etc/caddy/apps/filemanager.conf"

# fm_render TEMPLATE [USER]: the template with port, secret and user filled in. Builtins only, so the secret
# never shows in a process's argv.
fm_render() {
	local text p_user='%user%' p_port='%FILE_MANAGER_PORT%' p_secret='%FM_SECRET%' secret
	secret=$(< "$FM_SECRET_FILE") || return 1
	text=$(< "$1") || return 1
	text=${text//"$p_user"/"${2-}"}
	text=${text//"$p_port"/"$FILE_MANAGER_PORT"}
	text=${text//"$p_secret"/"$secret"}
	printf '%s\n' "$text"
}

# nginx wherever it fronts the stack, apache2 in apache-only, nothing on mail-only.
fm_front() {
	if [ "$WEB_SYSTEM" = 'nginx' ] || [ "$PROXY_SYSTEM" = 'nginx' ]; then
		echo nginx
	elif [ "$WEB_SYSTEM" = 'apache2' ]; then
		echo apache2
	fi
}

# fm_sock_listened SOCKET: whether a php-fpm master listens on it. A second master refuses to start while one does.
fm_sock_listened() {
	ss -Hxl 2> /dev/null | awk -v p="$1" '$5 == p { f = 1 } END { exit !f }'
}

fm_code_install() {
	mkdir -p "$FM_CODE_DIR" || return 1
	cp -rf "$FM_CODE_SRC/." "$FM_CODE_DIR/" || return 1
	chown -R root:root "$FM_CODE_DIR"
	find "$FM_CODE_DIR" -type d -exec chmod 755 {} +
	find "$FM_CODE_DIR" -type f -exec chmod 644 {} +
}

# The catch-all refuses a Host no customer vhost carries and holds the port from install on, so nothing else can bind
# it. Apache takes the first vhost of a port as its default: the name sorts before every fm-<user>.conf, and no user
# name starts with '-', which also keeps fm--listen.conf apart from them. Root-only like the customer listeners, so the
# update's mode check covers every fm-*.conf.
fm_front_write() {
	local port="${FILE_MANAGER_PORT:-8092}" front
	front=$(fm_front)
	rm -f /etc/nginx/conf.d/fm--default.conf /etc/apache2/conf.d/fm--default.conf /etc/apache2/conf.d/fm--listen.conf
	# The Listen file's old name is also a user's vhost name, so only a file that is just the Listen line goes.
	grep -qx 'Listen 127\.0\.0\.1:[0-9]*' /etc/apache2/conf.d/fm-listen.conf 2> /dev/null \
		&& rm -f /etc/apache2/conf.d/fm-listen.conf
	(
		umask 077
		case "$front" in
			nginx)
				cat > /etc/nginx/conf.d/fm--default.conf <<- EOF
					server {
					    listen 127.0.0.1:$port default_server;
					    server_name _;
					    return 403;
					}
				EOF
				;;
			apache2)
				echo "Listen 127.0.0.1:$port" > /etc/apache2/conf.d/fm--listen.conf
				cat > /etc/apache2/conf.d/fm--default.conf <<- EOF
					<VirtualHost 127.0.0.1:$port>
					    ServerName fm-default.invalid
					    <Location />
					        Require all denied
					    </Location>
					</VirtualHost>
				EOF
				;;
			*) exit 1 ;;
		esac
	)
}

# Code, front files and every enabled customer's listener, rendered for the current web model. The departing model's
# files go first, or its listener keeps the port.
fm_refresh() { # RESTART
	local uconf u
	[ -s "$FM_SECRET_FILE" ] && [ -f "$FM_CODE_DIR/index.php" ] || return 0
	fm_code_install || return 1
	rm -f /etc/nginx/conf.d/fm-*.conf /etc/apache2/conf.d/fm-*.conf
	fm_front_write || return 1
	for uconf in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$uconf" ] || continue
		grep -q "^FILE_MANAGER='yes'" "$uconf" || continue
		u=$(basename "$(dirname "$uconf")")
		"$BIN/h-add-user-filemanager" "$u" no > /dev/null 2>&1 && continue
		echo "Warning: file manager for $u not restored" >&2
		# A suspended account's pool may still be the writable one, so it goes; the flag stays for a later add.
		grep -q "^SUSPENDED='yes'" "$uconf" && "$BIN/h-delete-user-filemanager" "$u" no keep > /dev/null 2>&1
	done
	[ "$1" = 'no' ] && return 0
	"$BIN/h-restart-service" "$(fm_front)" > /dev/null 2>&1
}

# fm_route_render: the panel route; the port falls back as in fm_front_write, or Caddy would refuse "127.0.0.1:".
fm_route_render() {
	local FILE_MANAGER_PORT="${FILE_MANAGER_PORT:-8092}"
	fm_render "$HESTIA/share/panel-caddy/apps/filemanager.tpl"
}

# fm_route_write: root:caddy 640 because the route carries the secret.
fm_route_write() {
	mkdir -p /etc/caddy/apps || return 1
	(umask 077 && fm_route_render > "$FM_ROUTE") || return 1
	chown root:caddy "$FM_ROUTE"
	chmod 640 "$FM_ROUTE"
}

# filemanager_route_apply: the route of an installed file manager rendered anew, Caddy restarted only when it changed;
# a Caddy that refuses it gets the previous one back.
filemanager_route_apply() {
	local prev new
	[ -f "$FM_ROUTE" ] && [ -s "$FM_SECRET_FILE" ] || return 0
	prev=$(< "$FM_ROUTE")
	new=$(fm_route_render) && [ "$new" = "$prev" ] && return 0
	if ! fm_route_write || ! "$BIN/h-restart-service" caddy > /dev/null 2>&1; then
		(umask 077 && printf '%s\n' "$prev" > "$FM_ROUTE")
		"$BIN/h-restart-service" caddy > /dev/null 2>&1
		echo "Warning: the file manager route was not renewed, run h-add-sys-filemanager" >&2
	fi
	return 0
}

filemanager_refresh_apply() {
	fm_refresh yes || echo "Warning: the file manager was not renewed completely, run h-add-sys-filemanager" >&2
	return 0
}
