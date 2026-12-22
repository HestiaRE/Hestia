#!/bin/bash

#===========================================================================#
#                                                                           #
# Hestia Control Panel - System Health Check and Repair Function Library    #
#                                                                           #
#===========================================================================#

# Regenerate one key registry from the list in this file, or a box installed before a key was added skips exactly that
# one. Callers set $system AFTER this: each format function ends with `unset system`. Never reports failure: carrying on
# with the keys on disk beats aborting a domain add.
syshealth_refresh_registry() {
	case "$1" in
		web) syshealth_update_web_config_format ;;
		mail) syshealth_update_mail_config_format ;;
		mail_accounts) syshealth_update_mail_account_config_format ;;
		user | cron) syshealth_update_user_config_format ;;
		db) syshealth_update_db_config_format ;;
		ip) syshealth_update_ip_config_format ;;
		# system: no registry on the box, the key set is share/hestia/sys-keys.json in the tree
		system) return 0 ;;
		# Unknown falls through to an empty key list otherwise, which every caller takes as valid.
		*)
			echo "ERROR: unknown configuration subsystem '$1'" >&2
			return 1
			;;
	esac
}

function read_kv_config_file() {
	local system=$1

	if [ ! -f "$HESTIA/conf/defaults/$system.conf" ]; then
		# Unknown subsystem: no key list to fall back to, and an empty answer would read as valid.
		syshealth_refresh_registry "$system" || return 1
	fi
	while read -r str; do
		echo "$str"
	done < <(cat $HESTIA/conf/defaults/$system.conf)
	unset system
}

function write_kv_config_file() {
	if [ ! -d "$HESTIA/conf/defaults/" ]; then
		mkdir "$HESTIA/conf/defaults/"
	fi

	# Only on drift: the repairs call this per domain and mail account.
	local tmp want conf="$HESTIA/conf/defaults/$system.conf"
	want=$(printf '%s\n' $known_keys)
	# An empty set is never legitimate: persisted, it would turn every later repair into a no-op, and the smoke would
	# compare it against the same empty source and agree.
	[ -n "$want" ] || return 0
	[ -f "$conf" ] && [ "$(cat "$conf")" = "$want" ] && return 0

	# Renamed into place, so a repair never reads a half-written registry as a shorter key list.
	tmp=$(mktemp "$HESTIA/conf/defaults/.$system.conf.XXXXXX") || return 0
	printf '%s\n' "$want" > "$tmp"
	chmod 664 "$tmp"
	mv -f "$tmp" "$conf" || rm -f "$tmp"
}

function sanitize_config_file() {
	local system=$1
	known_keys=$(read_kv_config_file "$system")
	for key in $known_keys; do
		unset $key
	done
}

# The one list per subsystem: the registry is written from it and the smoke compares against it. Everything a command
# writes with add_object_key or update_object_value belongs here, or a record called healthy misses fields. An unknown
# subsystem is an error, not an empty list, which would agree with itself.
syshealth_known_keys() {
	case "$1" in
		web) echo "DOMAIN IP IP6 CUSTOM_DOCROOT CUSTOM_PHPROOT FASTCGI_CACHE FASTCGI_DURATION PROXY_CACHE PROXY_CACHE_DURATION ALIAS TPL SSL SSL_FORCE SSL_HSTS HTTP3 DOCKER DOCKER_PORT DOCKER_OCTET LETSENCRYPT LETSENCRYPT_FAIL_COUNT SSL_KEY_ALGO WP FTP_USER FTP_MD5 FTP_PATH BACKEND PHP_VERSION PROXY PROXY_EXT STATS STATS_USER STATS_CRYPT U_DISK U_BANDWIDTH REDIRECT REDIRECT_CODE AUTH_USER AUTH_HASH ALLOW_USERS DIR_LIST CROWDSEC BOTLIMIT OFFLINE SUSPENDED TIME DATE" ;;
		mail) echo "DOMAIN ANTIVIRUS ANTISPAM DKIM DKIM_SELECTOR WEBMAIL SSL LETSENCRYPT LETSENCRYPT_FAIL_COUNT SSL_KEY_ALGO CATCHALL ACCOUNTS RATE_LIMIT REJECT U_SMTP_RELAY U_SMTP_RELAY_HOST U_SMTP_RELAY_PORT U_SMTP_RELAY_USERNAME U_SMTP_RELAY_PASSWORD U_SMTP_RELAY_EXCLUDE U_SPAM_SCORE U_SPAM_REJECT_SCORE U_SPAM_SUBJECT_TAG U_SPAM_WHITELIST U_SPAM_BLACKLIST U_DISK SUSPENDED TIME DATE" ;;
		mail_accounts) echo "ACCOUNT ALIAS AUTOREPLY FWD FWD_ONLY MD5 QUOTA RATE_LIMIT U_DISK SUSPENDED TIME DATE" ;;
		user) echo "NAME PACKAGE CONTACT CRON_REPORTS MD5 RKEY TWOFA QRCODE PHPCLI ROLE SUSPENDED SUSPENDED_USERS SUSPENDED_WEB SUSPENDED_MAIL SUSPENDED_DB SUSPENDED_CRON IP_AVAIL IP_OWNED WEB_TEMPLATE PROXY_TEMPLATE BACKEND_TEMPLATE WEB_DOMAINS WEB_ALIASES MAIL_DOMAINS MAIL_ACCOUNTS RATE_LIMIT DATABASES CRON_JOBS DISK_QUOTA BANDWIDTH SHELL BACKUPS BACKUPS_MODE BACKUPS_STAGE U_USERS U_DISK U_DISK_DIRS U_DISK_WEB U_DISK_MAIL U_DISK_DB U_BANDWIDTH U_WEB_DOMAINS U_WEB_SSL U_WEB_ALIASES U_MAIL_DKIM U_MAIL_ACCOUNTS U_MAIL_DOMAINS U_DATABASES U_CRON_JOBS U_BACKUPS LANGUAGE THEME NOTIFICATIONS PREF_UI_SORT FILE_MANAGER LOGIN_DISABLED LOGIN_USE_IPLIST LOGIN_ALLOW_IPS DOCKER_BACKUP DOCKER_IP DOCKER_LIMIT TIME DATE" ;;
		package) echo "$PACKAGE_KEYS TIME DATE" ;;
		cron) echo "JOB MIN HOUR DAY MONTH WDAY CMD SUSPENDED TIME DATE" ;;
		backup_excludes) echo "WEB MAIL DB CRON USER" ;;
		db) echo "DB DBUSER MD5 DBUSER_SECOND MD5_SECOND DBUSER_SECOND_RO HOST TYPE CHARSET U_DISK SUSPENDED TIME DATE" ;;
		# For callers that iterate every subsystem; answered from the registry, so no second list exists.
		system) sysreg_keys | tr '\n' ' ' ;;
		ip) echo "OWNER STATUS NAME U_SYS_USERS U_WEB_DOMAINS INTERFACE NETMASK NAT TIME DATE" ;;
		*) return 1 ;;
	esac
}

function syshealth_update_web_config_format() {

	system="web"
	known_keys=$(syshealth_known_keys web)
	write_kv_config_file
	unset system
	unset known_keys
}

function syshealth_update_mail_config_format() {

	system="mail"
	known_keys=$(syshealth_known_keys mail)
	write_kv_config_file
	unset system
	unset known_keys
}

function syshealth_update_mail_account_config_format() {
	system="mail_accounts"
	known_keys=$(syshealth_known_keys mail_accounts)
	write_kv_config_file
	unset system
	unset known_keys
}

function syshealth_update_user_config_format() {

	system="user"
	known_keys=$(syshealth_known_keys user)
	write_kv_config_file
	unset system
	unset known_keys

	system="cron"
	known_keys=$(syshealth_known_keys cron)
	write_kv_config_file
	unset system
	unset known_keys
}

function syshealth_update_db_config_format() {

	system="db"
	known_keys=$(syshealth_known_keys db)
	write_kv_config_file
	unset system
	unset known_keys
}

function syshealth_update_ip_config_format() {

	system="ip"
	known_keys=$(syshealth_known_keys ip)
	write_kv_config_file
	unset system
	unset known_keys
}

function syshealth_repair_web_config() {
	syshealth_refresh_registry 'web'
	system="web"
	sanitize_config_file "$system"
	get_domain_values 'web'
	prev="DOMAIN"
	for key in $known_keys; do
		# "${!key}", not "$key": the loop variable holds the key NAME and is never empty.
		if [ -z "${!key}" ]; then
			add_object_key 'web' 'DOMAIN' "$domain" "$key" "$prev"
		fi
		prev=$key
	done
}

# syshealth_user_key_default KEY: the value a missing user.conf key gets, in REPLY. Returns 1 when it must NOT be
# inserted: it belongs to the package and this customer's cannot answer, and an empty limit reads as zero. Package
# membership comes from default.pkg; the named defaults mirror h-add-user.
syshealth_user_key_default() {
	local _key="$1"
	REPLY=$(package_key_value "$_key")
	[ -n "$REPLY" ] && return 0
	if grep -q "^${_key}='" "$CONF_DIR/packages/default.pkg" 2> /dev/null; then
		return 1
	fi
	case "$_key" in
		ROLE) REPLY='user' ;;
		PREF_UI_SORT) REPLY='name' ;;
		LOGIN_DISABLED | LOGIN_USE_IPLIST | NOTIFICATIONS) REPLY='no' ;;
		*) REPLY='' ;;
	esac
	return 0
}

syshealth_repair_user_config() {
	local key line pending i seen_dup='' missing='' add=() lines=()
	[ -f "$USER_DATA/user.conf" ] || return 0
	syshealth_refresh_registry 'user'
	sanitize_config_file 'user'

	for key in $(read_kv_config_file 'user'); do
		grep -q "^${key}='" "$USER_DATA/user.conf" && continue
		# A real default, not '': an empty limit is zero to every reader, not "no limit".
		if ! syshealth_user_key_default "$key"; then
			missing="$missing $key"
			continue
		fi
		# The value lands inside KEY='...' on its own line: a quote closes it early, a newline
		# splits it, and either way two readers disagree about the record.
		case "$REPLY" in
			*"'"* | *$'\n'*)
				echo "Warning!: the package value for $key cannot be written as a record field - left out"
				continue
				;;
		esac
		add+=("${key}='${REPLY}'")
	done
	[ -z "$missing" ] || echo "Warning!: package '$(sed -n "s/^PACKAGE='\(.*\)'$/\1/p" "$USER_DATA/user.conf" | head -n1)' cannot supply${missing} - left out rather than guessed"

	# Also the pass that drops a key appearing twice: the loop above skips a key that is present, however often.
	mapfile -t lines < "$USER_DATA/user.conf"
	declare -A _cnt=() _last=()
	for i in "${!lines[@]}"; do
		key="${lines[$i]%%=*}"
		case "${lines[$i]}" in "$key='"*) ;; *) continue ;; esac
		_cnt[$key]=$((${_cnt[$key]:-0} + 1))
		_last[$key]=$i
	done
	for key in "${!_cnt[@]}"; do
		[ "${_cnt[$key]}" -gt 1 ] || continue
		seen_dup="$seen_dup $key"
		# The last wins because source_conf does, and that is what nearly every reader uses.
		echo "Warning!: user.conf had ${_cnt[$key]} lines for $key - keeping line $((_last[$key] + 1)), the value source_conf was already using"
	done

	# printf, never sed's i command: the value is data here, and i eats a backslash in it and wants
	# the text escaped for its own syntax on top.
	if [ -n "$seen_dup" ] || [ ${#add[@]} -gt 0 ]; then
		{
			for i in "${!lines[@]}"; do
				line="${lines[$i]}"
				key="${line%%=*}"
				case "$line" in "$key='"*)
					if [ -n "${_last[$key]:-}" ] && [ "${_last[$key]}" != "$i" ]; then continue; fi
					;;
				esac
				case "$line" in
					TIME=*)
						for pending in "${add[@]}"; do printf '%s\n' "$pending"; done
						add=()
						;;
				esac
				printf '%s\n' "$line"
			done
			# No TIME= line: append rather than lose them.
			for pending in "${add[@]}"; do printf '%s\n' "$pending"; done
		} > "$USER_DATA/user.conf.repair" && mv -f "$USER_DATA/user.conf.repair" "$USER_DATA/user.conf"
		chmod 660 "$USER_DATA/user.conf"
	fi
	# Sourced last: sanitize_config_file cleared these, so an earlier read would leave every inserted key unset.
	source_conf "$USER_DATA/user.conf"
}

function syshealth_repair_mail_config() {
	syshealth_refresh_registry 'mail'
	system="mail"
	sanitize_config_file "$system"
	get_domain_values 'mail'
	prev="DOMAIN"
	for key in $known_keys; do
		if [ -z "${!key}" ]; then
			add_object_key 'mail' 'DOMAIN' "$domain" "$key" "$prev"
		fi
		prev=$key
	done
}

function syshealth_repair_mail_account_config() {
	syshealth_refresh_registry 'mail_accounts'
	system="mail_accounts"
	sanitize_config_file "$system"
	get_object_values "mail/$domain" 'ACCOUNT' "$account"
	# Anchor the first insert, as the web and mail siblings do: without it $prev carries over from a
	# previous call, and add_object_key would anchor the new key on some other object's last field.
	prev="ACCOUNT"
	for key in $known_keys; do
		if [ -z "${!key}" ]; then
			add_object_key "mail/$domain" 'ACCOUNT' "$account" "$key" "$prev"
		fi
		prev=$key
	done
}

function check_key_exists() {
	grep -e "^$1=" $HESTIA/conf/hestia.conf
}

# Whether a system key needs its default: absent, or empty where the default is not, because the gates read an empty
# value as the PERMISSIVE side.
function key_needs_default() {
	local key="$1" default="$2" line value
	# Not `| head -1`: that SIGPIPEs the grep, which is inert today and stops being inert the moment
	# a sourcing script runs under `set -o pipefail`. The first line is taken with an expansion.
	line=$(check_key_exists "$key")
	line="${line%%$'\n'*}"
	[ -z "$line" ] && return 0
	[ -z "$default" ] && return 1
	value="${line#*=}"
	value="${value#\'}"
	value="${value%\'}"
	[ -z "$value" ]
}

function repair_key() {
	local key="$1" default="$2"
	key_needs_default "$key" "$default" || return 0
	if [ -z "$(check_key_exists "$key")" ]; then
		echo "[ ! ] Adding missing variable to hestia.conf: $key ('$default')"
	else
		echo "[ ! ] Setting empty value in hestia.conf: $key ('$default')"
	fi
	$BIN/h-change-sys-config-value "$key" "$default" || syshealth_repair_failed=$((syshealth_repair_failed + 1))
}

function syshealth_repair_system_config() {
	# Counted, then returned: a sub-command that failed must not end in a logged "Executed repair".
	syshealth_repair_failed=0
	# Every betreiber key gets its default when absent or empty; a system key is never filled here. The commands that
	# install things decide it, and the smoke says whether it agrees with the box: a repair that fills it would write
	# the very assumption it should check.
	local _key _keys
	if ! _keys=$(sysreg_keys betreiber); then
		echo "[ !! ] system key registry unusable - no config repair" >&2
		syshealth_repair_failed=1
		return 1
	fi
	for _key in $_keys; do
		repair_key "$_key" "$(sysreg_default "$_key")"
	done

	local -A conf_last=()
	local -a conf_order=()
	local conf_line conf_key
	: > "$HESTIA/conf/hestia.conf.new"
	while IFS= read -r conf_line || [ -n "$conf_line" ]; do
		# Blank and comment lines are dropped, as before. hestia.conf is generated and holds none.
		[[ $conf_line =~ ^[[:space:]]*(#|$) ]] && continue
		conf_key="${conf_line%%=*}"
		[ "$conf_key" = "$conf_line" ] && continue
		[ -n "${conf_last[$conf_key]:-}" ] || conf_order+=("$conf_key")
		conf_last[$conf_key]="$conf_line"
	done < "$HESTIA/conf/hestia.conf"
	for conf_key in "${conf_order[@]}"; do
		printf '%s\n' "${conf_last[$conf_key]}" >> "$HESTIA/conf/hestia.conf.new"
	done

	if ! cmp --silent "$HESTIA/conf/hestia.conf" "$HESTIA/conf/hestia.conf.new"; then
		echo "[ ! ] Duplicated keys found repair config"
		cp "$HESTIA/conf/hestia.conf.new" "$HESTIA/conf/hestia.conf"
	fi
	rm -f "$HESTIA/conf/hestia.conf.new"

	source_conf "$HESTIA/conf/hestia.conf"
	return "$syshealth_repair_failed"
}
# The hestia crontab is OPERATOR SURFACE, so only a MISSING file is restored: the panel edits it and
# h-add-letsencrypt-domain appends to it. /etc/cron.d/hestia-repair calls this repair and is restored the same way; it
# is outside the crontab it repairs.
syshealth_repair_system_cron() {
	local _ct='/var/spool/cron/crontabs/hestia' _cd='/etc/cron.d/hestia-repair' _rc=0
	if [ ! -s "$_ct" ]; then
		echo "Restoring the hestia crontab: $_ct was missing"
		system_crontab_write || {
			echo "Error: could not write $_ct" >&2
			_rc=1
		}
	fi
	if [ ! -s "$_cd" ]; then
		echo "Restoring the repair schedule: $_cd was missing"
		system_repair_cron_write || {
			echo "Error: could not write $_cd" >&2
			_rc=1
		}
	fi
	return "$_rc"
}
