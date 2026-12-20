#!/bin/bash

# Backup and restore function library.

# record_line_valid, record_keys and record_rewrite live in include/main.sh, which is sourced before this file.

# record_set_field VAR KEY VALUE: replace KEY's value in the record held in VAR, keeping its position; append the
# field at the end when it is not there yet. rc 1, VAR unchanged, when the record is not KEY='VALUE' fields.
record_set_field() {
	local -n _rec_ref="$1"
	local _rsf_new
	record_rewrite _rsf_new "$_rec_ref" set "$2" "$3" || return 1
	_rec_ref="$_rsf_new"
}

# record_zero_counters VAR KEY...: a counter in the record held in VAR that is not a number becomes 0. Readers add
# these in bash arithmetic, which evaluates a subscript in the value; the disk queue counts them again anyway.
record_zero_counters() {
	local -n _rzc_ref="$1"
	local _rzc_key _rzc_val _rzc_new
	shift
	for _rzc_key in "$@"; do
		_rzc_val=$(record_field "$_rzc_ref" "$_rzc_key") || continue
		[[ "$_rzc_val" =~ ^[0-9]*$ ]] && continue
		record_rewrite _rzc_new "$_rzc_ref" set "$_rzc_key" 0 || return 1
		_rzc_ref="$_rzc_new"
		echo "Warning!: a non-numeric $_rzc_key in the archived record is set to 0"
	done
}

# restore_parse_record KEYVAR LINE: parse a record and remember, in KEYVAR, which keys it set.
# Derived per parse site, so the cleanup between two objects cannot cover less than was parsed.
restore_parse_record() {
	local -n _keys_ref="$1"
	_keys_ref="$(record_keys "$2" | tr '\n' ' ')"
	parse_object_kv_list "$2"
}

# restore_forget_record KEYVAR: unset every key the last record set, then clear the register.
restore_forget_record() {
	local -n _keys_ref="$1"
	local _k
	for _k in $_keys_ref; do unset -v "$_k"; done
	_keys_ref=''
}

# restore_passwd_read FILE: old_user and old_uid from the archived passwd line; rc 1 unless both are well formed.
# They reach sed, find and arithmetic as root, so the archive's word is checked like an argument.
restore_passwd_read() {
	old_user=$(cut -f 1 -d : "$1" 2> /dev/null)
	old_uid=$(cut -f 3 -d : "$1" 2> /dev/null)
	[[ "$old_uid" =~ ^[0-9]+$ ]] || return 1
	restore_quiet is_user_format_valid "$old_user" 'user'
}

# restore_alias DIR: the archived secondary user (DIR/alias.conf, DIR/alias-keys) of old_user, renamed onto $user as
# the FTP accounts are, once $user's account exists. Every field is checked, the archive is hostile input; a name
# taken here leaves out only this part.
restore_alias() {
	local dir="$1" line name md5 twofa qr d t k n=0 skipped=0
	local qr_re='^data:image/svg\+xml;base64,[A-Za-z0-9+/=]+$'
	[ -f "$dir/alias.conf" ] && [ ! -L "$dir/alias.conf" ] || return 0
	read -r line < "$dir/alias.conf" || [ -n "$line" ] || return 0
	# As h-add-user-alias: the secondary user enters the customer's session, so never one of an admin.
	if [ "$user" = "$ROOT_USER" ] || [ "$(get_user_value '$ROLE')" != 'user' ]; then
		echo "Warning!: $user is restored with the role '$(get_user_value '$ROLE')', not user; the secondary user is left out"
		return 0
	fi
	_ra_field() { [[ "$line" =~ (^|\ )$1=\'([^\']*)\' ]] && printf '%s' "${BASH_REMATCH[2]}"; }
	name=$(_ra_field NAME)
	if [[ "$name" != "${old_user}_"?* ]]; then
		echo "Warning!: the archived secondary user '$name' does not belong to $old_user, left out"
		return 0
	fi
	name="${user}_${name#"${old_user}_"}"
	if ! restore_quiet is_user_format_valid "$name" 'name'; then
		echo "Warning!: the secondary user would be called '$name', which is no valid name, left out"
		return 0
	fi
	if [ -n "$(user_alias_value NAME)" ]; then
		echo "Note: $user has a secondary user already, it is kept"
		return 0
	fi
	if getent passwd "$name" > /dev/null 2>&1 || getent group "$name" > /dev/null 2>&1 || [ -e "$CONF_DIR/users/$name" ]; then
		echo "Warning!: the name $name is taken on this box, the secondary user is left out"
		return 0
	fi
	md5=$(_ra_field MD5)
	[[ "$md5" =~ ^!?[$./A-Za-z0-9]+$ ]] || md5=''
	twofa=$(_ra_field TWOFA)
	qr=$(_ra_field QRCODE)
	if [[ -n "$twofa" && ! "$twofa" =~ ^[A-Z2-7]{16,}$ ]] || [[ -n "$twofa" && ! "$qr" =~ $qr_re ]]; then
		echo "Warning!: the archived 2FA of $name is not usable and was left out, set it up again"
		twofa=''
	fi
	d=$(_ra_field DATE)
	[[ "$d" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || d=$(date +%F)
	t=$(_ra_field TIME)
	[[ "$t" =~ ^[0-9]{2}:[0-9]{2}:[0-9]{2}$ ]] || t=$(date +%T)
	if ! { user_alias_set NAME "$name" && user_alias_set MD5 "$md5" && user_alias_set DATE "$d" \
		&& user_alias_set TIME "$t" && { [ -z "$twofa" ] || { user_alias_set TWOFA "$twofa" && user_alias_set QRCODE "$qr"; }; }; }; then
		rm -f "$USER_DATA/alias.conf"
		echo "Warning!: the record of the secondary user $name could not be written, left out"
		return 0
	fi
	# No account holds the name, so a key file under it is a leftover whose keys would log in next to the archived ones.
	rm -f "${USER_ALIAS_KEYS:?}/$name"
	# rebuild_user_alias reads the suspension from the record it is called for.
	SUSPENDED=$(get_user_value '$SUSPENDED') rebuild_user_alias
	if [ "$(user_alias_account)" != "$name" ]; then
		rm -f "$USER_DATA/alias.conf"
		echo "Warning!: the account $name could not be created on the uid of $user, the secondary user is left out"
		return 0
	fi
	# Through the command, which checks each key as a typed one; it refuses a suspended user.
	if [ -f "$dir/alias-keys" ] && [ ! -L "$dir/alias-keys" ]; then
		if [ "$(get_user_value '$SUSPENDED')" = 'yes' ]; then
			echo "Warning!: $user is suspended, the archived SSH keys of $name are left out; add them after unsuspending"
		else
			while IFS= read -r k || [ -n "$k" ]; do
				[[ -n "${k// /}" && "$k" != \#* ]] || continue
				if "$BIN/h-add-user-ssh-key" "$user" "$k" alias > /dev/null 2>&1; then
					n=$((n + 1))
				else
					skipped=$((skipped + 1))
				fi
			done < "$dir/alias-keys"
		fi
	fi
	[ "$skipped" -eq 0 ] || echo "Warning!: $skipped archived SSH key(s) of $name were not accepted"
	echo "$(date "+%F %T") $name${twofa:+, with 2FA}, $n SSH key(s)"
}

# restore_quiet VALIDATOR ARGS...: the rc of a check_result validator, without its message, log line or exit.
restore_quiet() {
	(
		_rq_quiet() { :; }
		CHECK_RESULT_CALLBACK=_rq_quiet
		"$@"
	) > /dev/null 2>&1
}

# restore_line_fields_ok TYPE LINE: the field rules a restored record line meets before a root renderer reads it.
# Only the fields that reach a rendered file are checked; TIME, DATE and the cron command are left as stored.
restore_line_fields_ok() {
	local _l="$2" _k _v
	local -a _lfo_list
	case "$1" in
		cron)
			cron_record_safe "$_l" || return 1
			[[ "$(record_field "$_l" JOB)" =~ ^[0-9]+$ ]] || return 1
			for _k in MIN HOUR DAY MONTH WDAY; do
				cron_field_valid "$(record_field "$_l" "$_k")" "${_k,,}" || return 1
			done
			[[ "$(record_field "$_l" SUSPENDED)" =~ ^(yes|no)$ ]]
			;;
		mail_accounts)
			record_line_valid "$_l" || return 1
			restore_quiet is_localpart_format_valid "$(record_field "$_l" ACCOUNT)" account 64 || return 1
			IFS=, read -ra _lfo_list <<< "$(record_field "$_l" ALIAS)"
			for _v in "${_lfo_list[@]}"; do
				[ -z "$_v" ] || restore_quiet is_localpart_format_valid "$_v" alias 64 || return 1
			done
			IFS=, read -ra _lfo_list <<< "$(record_field "$_l" FWD)"
			for _v in "${_lfo_list[@]}"; do
				[ -z "$_v" ] || [ "$_v" = ':blackhole:' ] || restore_quiet is_email_format_valid "$_v" || return 1
			done
			# The hash is one field of the dovecot passwd line: a colon or a blank would open the next one.
			[[ "$(record_field "$_l" MD5)" =~ ^[^:[:space:]]*$ ]] || return 1
			[[ "$(record_field "$_l" QUOTA)" =~ ^([0-9]*|unlimited)$ ]] || return 1
			for _k in RATE_LIMIT U_DISK; do
				[[ "$(record_field "$_l" "$_k")" =~ ^[0-9]*$ ]] || return 1
			done
			for _k in AUTOREPLY FWD_ONLY SUSPENDED; do
				[[ "$(record_field "$_l" "$_k")" =~ ^(yes|no|)$ ]] || return 1
			done
			;;
		*) return 1 ;;
	esac
}

# restore_php_installed VERSION: rc 0 when VERSION is a version string and installed here. The format comes first:
# matched against the joined list, an archived value with a blank could span two installed versions.
restore_php_installed() {
	[[ "$1" =~ ^[0-9]+\.[0-9]+$ ]] || return 1
	case " $($BIN/h-list-sys-php plain | tr '\n' ' ') " in
		*" $1 "*) return 0 ;;
	esac
	return 1
}

# web_conftest: the configtest of each web server the model runs, their messages on stdout; fails if one fails.
web_conftest() {
	local rc=0
	if [ "$WEB_SYSTEM" = nginx ] || [ "$PROXY_SYSTEM" = nginx ]; then
		nginx_test 2>&1 || rc=1
	fi
	if [ "$WEB_SYSTEM" = apache2 ]; then
		apache2ctl configtest 2>&1 || rc=1
	fi
	return $rc
}

# restore_web_own_confs DOMAIN FILE...: FILEs are what the archive brought into DOMAIN's conf dir. One that needs what
# only the old box had (a map, an include) fails the configtest box-wide, and the restart after the web part would end
# the whole restore. Fails when it parked any: those are in $USER_DATA/web-restored/DOMAIN, named in RESTORE_PARKED,
# one line per file with the server's complaint in RESTORE_CONFTEST. Decided by the test, not by name: the archive also
# carries fragments HestiaRE wrote (a redirect) that no rebuild brings back, so each file goes back unless it breaks the
# test. Nothing is parked when the test fails without them as well; then they are not the cause.
restore_web_own_confs() {
	local domain=$1 dir="$HOMEDIR/$user/conf/web/$1" park="$USER_DATA/web-restored/$1" f m more
	local -a files=() left=()
	local -A why=()
	shift
	RESTORE_PARKED=''
	RESTORE_CONFTEST=''
	# The rebuild may have reconciled one away since the copy.
	for f in "$@"; do
		[ -e "$dir/$f" ] && files+=("$f")
	done
	[ "${#files[@]}" -gt 0 ] || return 0
	web_conftest > /dev/null && return 0
	if ! mkdir -p "$park"; then
		echo "Warning!: $park could not be made, the own confs of $domain stay in place" >&2
		return 0
	fi
	for f in "${files[@]}"; do
		mv -f -- "$dir/$f" "$park/$f"
	done
	if ! web_conftest > /dev/null; then
		for f in "${files[@]}"; do
			mv -f -- "$park/$f" "$dir/$f"
		done
		rmdir "$park" 2> /dev/null
		return 0
	fi
	# Another pass while one came back: a file may need one that comes after it.
	left=("${files[@]}")
	more=1
	while [ -n "$more" ] && [ "${#left[@]}" -gt 0 ]; do
		more=''
		files=("${left[@]}")
		left=()
		for f in "${files[@]}"; do
			mv -f -- "$park/$f" "$dir/$f"
			if m=$(web_conftest); then
				more=1
				continue
			fi
			mv -f -- "$dir/$f" "$park/$f"
			left+=("$f")
			why[$f]=$(grep -v -i -E 'syntax (is )?ok|test is successful|test failed|configtest. failed|error log may|AH00558' \
				<<< "$m" | head -n 2 | paste -sd ' ')
		done
	done
	[ "${#left[@]}" -gt 0 ] || return 0
	for f in "${left[@]}"; do
		RESTORE_PARKED="${RESTORE_PARKED:+$RESTORE_PARKED }$f"
		RESTORE_CONFTEST="${RESTORE_CONFTEST:+$RESTORE_CONFTEST$'\n'}$f: ${why[$f]}"
	done
	return 1
}

# restore_web_own_confs_report DOMAIN: the warning after restore_web_own_confs parked confs of DOMAIN.
restore_web_own_confs_report() {
	echo "Warning!: $1: own web server confs from the archive broke the configtest, parked in" \
		"$USER_DATA/web-restored/$1:"
	sed 's/^/   /' <<< "$RESTORE_CONFTEST"
	echo "   Put them back into $HOMEDIR/$user/conf/web/$1 once what they need is in place."
	$BIN/h-log-action "$user" "Warning" "Backup" "Own web server confs of $1 parked in web-restored: $RESTORE_PARKED."
}

# restore_web_fields_check RECVAR: switch off what an archived web record names outside the bounds the add commands
# set, both in the record line RECVAR and in the parsed variables. Prints one line per switched-off part.
# Needs $user and default_proxy_ext (include/domain.sh).
restore_web_fields_check() {
	local _wf_name="$1" _wf_line
	_wf_line=${!_wf_name}
	if [ -n "$STATS" ] && { ! [[ "$STATS" =~ ^[a-z0-9]+$ ]] || [[ ",$STATS_SYSTEM," != *",$STATS,"* ]]; }; then
		echo "stats '$STATS' is not offered here, switched off"
		STATS='' STATS_USER='' STATS_CRYPT=''
		record_set_field _wf_line STATS ''
		record_set_field _wf_line STATS_USER ''
		record_set_field _wf_line STATS_CRYPT ''
	fi
	# Each field on its own: the port reaches the vhost template even where DOCKER is empty.
	local _dk_ok=yes
	[ -z "$DOCKER" ] || { [[ "$DOCKER" =~ ^[A-Za-z0-9._-]+$ ]] && [ -n "$DOCKER_PORT" ]; } || _dk_ok=no
	[ -z "$DOCKER_PORT" ] || { [[ "$DOCKER_PORT" =~ ^[0-9]{4,5}$ ]] && [ "$DOCKER_PORT" -ge 1024 ] \
		&& [ "$DOCKER_PORT" -le 65535 ]; } || _dk_ok=no
	[ -z "$DOCKER_OCTET" ] || { [[ "$DOCKER_OCTET" =~ ^[0-9]{1,3}$ ]] && [ "$DOCKER_OCTET" -ge 1 ] \
		&& [ "$DOCKER_OCTET" -le 254 ]; } || _dk_ok=no
	if [ "$_dk_ok" = no ]; then
		echo "the docker proxy fields are outside the bounds of h-add-web-domain-docker, switched off"
		DOCKER='' DOCKER_PORT='' DOCKER_OCTET=''
		record_set_field _wf_line DOCKER ''
		record_set_field _wf_line DOCKER_PORT ''
		record_set_field _wf_line DOCKER_OCTET ''
	fi
	if [ -n "$PROXY_EXT" ] && ! restore_quiet is_extention_format_valid "$PROXY_EXT"; then
		echo "the proxy extension list is not a list of extensions, the default applies"
		PROXY_EXT=$(default_proxy_ext)
		record_set_field _wf_line PROXY_EXT "$PROXY_EXT"
	fi
	# By path, not by existence: the target domain may come later in the run. Rule of h-change-web-domain-docroot.
	local _root _rt _root_ok=yes
	for _root in "$CUSTOM_DOCROOT" "$CUSTOM_PHPROOT"; do
		[ -n "$_root" ] || continue
		_rt=${_root#"$HOMEDIR/$user/web/"}
		[ "$_rt" != "$_root" ] && [[ "$_rt" =~ ^[^/]+/public_html(/|$) ]] && [[ "/$_rt/" != *"/../"* ]] \
			&& record_path_ok "$_root" "$HOMEDIR/$user/web" || _root_ok=no
	done
	if [ "$_root_ok" = no ]; then
		echo "the custom document root lies outside the web folder of $user, the default applies"
		CUSTOM_DOCROOT='' CUSTOM_PHPROOT=''
		record_set_field _wf_line CUSTOM_DOCROOT ''
		record_set_field _wf_line CUSTOM_PHPROOT ''
	fi
	printf -v "$_wf_name" '%s' "$_wf_line"
}

# restore_record_name TYPE LINE N: what a dropped line stood for. The name comes from the archive, so it is only
# printed where it passes its own field rule.
restore_record_name() {
	local _v
	case "$1" in
		cron)
			_v=$(record_field "$2" JOB)
			if [[ "$_v" =~ ^[0-9]+$ ]]; then
				echo "job $_v"
				return
			fi
			;;
		mail_accounts)
			_v=$(record_field "$2" ACCOUNT)
			if restore_quiet is_localpart_format_valid "$_v" account 64; then
				echo "account $_v"
				return
			fi
			;;
	esac
	echo "line $3 (no usable name)"
}

# restore_records_filter SRC DST TYPE: write the lines of SRC that pass. A key this host does not use is removed and
# the line kept; a line with a field outside its rule is dropped. Both are named on stderr, and the dropped entries
# are left in RESTORE_DROPPED for the caller's failure report. An empty result is valid: no jobs, no accounts.
restore_records_filter() {
	local _src="$1" _dst="$2" _t="$3" _allow _line _orig _k _v _n=0 _tmp _unknown=''
	RESTORE_DROPPED=''
	[ -f "$_src" ] || return 1
	_allow=" $(syshealth_known_keys "$_t") " || return 1
	[ -n "${_allow// /}" ] || return 1
	_tmp=$(mktemp "$_dst.XXXXXX") || return 1
	while IFS= read -r _line || [ -n "$_line" ]; do
		_line=${_line%$'\r'}
		_orig=$_line
		_n=$((_n + 1))
		[ -n "${_line// /}" ] || continue
		# Removed, not kept: the readers bind every key of these records as a variable.
		for _k in $(record_keys "$_line"); do
			case "$_allow" in *" $_k "*) continue ;; esac
			record_del_field _line "$_k" || {
				_line=''
				break
			}
			[[ " $_unknown " == *" $_k "* ]] || _unknown="${_unknown:+$_unknown }$_k"
		done
		# HestiaCP encodes only ' in a command, so " ` and \ arrive raw; ours are encoded already and stay as they are.
		if [ "$_t" = cron ] && [ -n "$_line" ] && _v=$(record_field "$_line" CMD); then
			record_rewrite _line "$_line" set CMD "$(record_value_encode "$_v")" || true
		fi
		# The shape check is per type: a cron command may hold quotes that no other record carries.
		if [ -n "$_line" ] && restore_line_fields_ok "$_t" "$_line"; then
			printf '%s\n' "$_line" >> "$_tmp"
			continue
		fi
		_k=$(restore_record_name "$_t" "$_orig" "$_n")
		RESTORE_DROPPED="${RESTORE_DROPPED:+$RESTORE_DROPPED, }$_k"
		echo "Warning: the archived $_t entry $_k does not pass the $_t rules, not restored" >&2
	done < "$_src"
	[ -z "$_unknown" ] || echo "Warning: the archived $_t record carries key(s) unused here, removed: $_unknown" >&2
	chmod 660 "$_tmp" && mv -f "$_tmp" "$_dst"
}

# record_del_field VAR KEY: remove KEY from the record held in VAR; rc 1 as in record_set_field.
record_del_field() {
	local -n _rec_ref="$1"
	local _rdf_new
	record_rewrite _rdf_new "$_rec_ref" del "$2" || return 1
	_rec_ref="$_rdf_new"
}

# The one container directory an archive carries its records in. Vesta's './vesta' is refused, not threaded through.
BACKUP_CONTAINER='hestia'

# BACKUP_USER_DATA_CORE: data-dir entries that travel in NEITHER direction, rebuilt per object
# (web|mail|db|cron.conf, mail), box-local (backup.conf, dns-move.conf, notes-restored.conf, php-restored,
# web-restored, mail-parked), gone (dns), or secret (restic.conf, auth.log).
BACKUP_USER_DATA_CORE='web.conf mail.conf db.conf cron.conf mail backup.conf dns-move.conf notes-restored.conf dns.conf dns
restic.conf auth.log php-restored web-restored mail-parked'
BACKUP_USER_DATA_CORE=${BACKUP_USER_DATA_CORE//$'\n'/ }
# user_php_ini_copy SRC DEST: the admin's PHP ini of a customer (the record dir's php/), regular *.ini files only, at
# the top or in a version dir. DEST is replaced, but left alone without SRC: an older snapshot has none. rc 1 when a
# file could not be copied.
user_php_ini_copy() {
	local src="$1" dest="$2" f rel d
	[ -d "$src" ] && [ ! -L "$src" ] || return 0
	rm -rf "${dest:?}"
	while IFS= read -r -d '' f; do
		rel=${f#"$src"/}
		[[ "$rel" =~ ^([0-9]+\.[0-9]+/)?[A-Za-z0-9._-]+\.ini$ ]] || continue
		d=$dest
		[[ "$rel" == */* ]] && d="$dest/${rel%/*}"
		mkdir -p "$d" && cp "$f" "$dest/$rel" && chmod 644 "$dest/$rel" || return 1
	done < <(find "$src" -mindepth 1 -maxdepth 2 -type f -name '*.ini' -print0 2> /dev/null)
	return 0
}

# What the container says about the ARCHIVE rather than about the customer: written into hestia/ by
# the backup side, read by probe and restore, never copied into $USER_DATA. .gitea/tools/check-tree.sh
# holds this against what the writers actually emit, because a hand-kept list is how the last two leaked.
BACKUP_CONTAINER_META='web-system origin export-map backup.map backup.base backup.members'

# The text identifying a queued job: command plus the arguments that tell it apart. One per
# queueable command.
QUEUE_JOB=''
# One drop per run, tracked here and not by each caller (there are forty of them).
QUEUE_JOB_DROPPED=''

# queue_drop_job PIPE: drop the line QUEUE_JOB prefixes, at most ONCE per run: it is a prefix, so a
# second drop would take the next queued line of the same customer. Padded to a word boundary.
queue_drop_job() {
	local _pipe="$1" _job="$QUEUE_JOB" _n
	[ -n "$_job" ] || return 0
	# A subshell cannot keep the once flag, so its drop would leave the main shell's trap a second one.
	[ "$BASHPID" = "$$" ] || return 0
	[ -n "$QUEUE_JOB_DROPPED" ] && return 0
	QUEUE_JOB_DROPPED='yes'
	[ -f "$_pipe" ] || return 0
	case "$_job" in *"'" | *" ") ;; *) _job="$_job " ;; esac
	_n=$(grep -nF -m1 -- "$_job" "$_pipe" 2> /dev/null | cut -d: -f1)
	[ -n "$_n" ] || return 0
	sed -i "${_n}d" "$_pipe"
}

# queue_job_exit: the EXIT trap of every queued command. The queue runs backup.pipe as a script, so a line left by an
# abort runs again on every pass and is_backup_scheduled refuses the customer meanwhile.
queue_job_exit() {
	queue_drop_job "$CONF_DIR/queue/backup.pipe"
}

# The origin line's format number. One definition for the writer and the reader.
BACKUP_ORIGIN_FORMAT='1'

# backup_write_origin PATH: state who produced this archive. Forensics only: web-system stays the
# source for the web model, and nothing detects by this.
backup_write_origin() {
	printf "PRODUCER='hestiare' VERSION='%s' FORMAT='%s' BACKUP_MODE='%s' CREATED='%s'\n" \
		"${VERSION//\'/}" "$BACKUP_ORIGIN_FORMAT" "${BACKUP_MODE//\'/}" "$(date '+%F %T')" > "$1"
}

# The codec follows BACKUP_MODE when writing, but the member's own suffix when reading: an archive
# written on a zstd box gets restored on whatever box holds it, whose mode is none of its business.
backup_codec_suffix() {
	if [ "$BACKUP_MODE" = 'zstd' ]; then echo 'zst'; else echo 'gz'; fi
}
# -q on both: pzstd reports every file's size on stderr, which in a restore log reads like an error.
backup_compress() {
	if [ "$BACKUP_MODE" = 'zstd' ]; then pzstd -q -"${BACKUP_GZIP:-3}" -; else gzip -"${BACKUP_GZIP:-3}" -; fi
}
backup_decompress() {
	case "$1" in
		*.zst) pzstd -q -dc -- "$1" ;;
		*) gzip -dc -- "$1" ;;
	esac
}

# backup_dump_complete FILE: does the dump carry its engine's completion marker? The pipeline's status
# is the compressor's, so a dump that died halfway looks fine. pg_dump puts a \unrestrict line behind
# its marker, hence a window wider than two.
backup_dump_complete() {
	[ -s "$1" ] || return 1
	backup_decompress "$1" 2> /dev/null | tail -n 12 \
		| grep -qE '^-- Dump completed|^-- PostgreSQL database dump complete'
}

# backup_origin_field KEY: one field of the probed origin line. Not parse_object_kv_list: that assigns
# into the caller's scope, where VERSION and BACKUP_MODE are live config.
backup_origin_field() {
	sed -n "s/.*[[:space:]]$1='\([^']*\)'.*/\1/p" <<< " $PROBE_ORIGIN"
}

# backup_member_abort USER WHAT PATH: the one way out for a member that was not written. Lifts the
# loop's IFS and noglob first: an abort must not run under settings the loop needed.
backup_member_abort() {
	set +f
	IFS=$' \t\n'
	echo "Backup of $1 aborted: $2 could not be written - the archive would be incomplete" \
		| $SENDMAIL -s "$subj" "$email" "yes"
	queue_drop_job "$CONF_DIR/queue/backup.pipe"
	check_result "$E_DISK" "$1: $2 could not be written to $3 - refusing to finish a partial archive"
}

# backup_member_write DEST TAR-ARG...: both ends of the pipe must succeed, or a truncated member
# passes as a whole one. The compressor follows from the DEST extension.
backup_member_write() {
	local _dest="$1"
	shift
	local -a _st
	if [ "${_dest##*.}" = 'zst' ]; then
		tar "$@" | pzstd -"$BACKUP_GZIP" - > "$_dest"
		_st=("${PIPESTATUS[@]}")
	else
		tar "$@" | gzip -n -"$BACKUP_GZIP" - > "$_dest"
		_st=("${PIPESTATUS[@]}")
	fi
	[ "${_st[0]}" -eq 0 ] && [ "${_st[1]}" -eq 0 ]
}

# backup_members ARCHIVE: the member list names are read from. C.UTF-8, because in C tar escapes every byte above ASCII
# and an IDN then matches nothing unpacked; the default quoting stays, as it keeps a newline from splitting a name in two.
backup_members() { LC_ALL=C.UTF-8 tar -tf "$1"; }

# backup_probe ARCHIVE WORKDIR: describe an archive. Sets PROBE_* and extracts the record members
# into WORKDIR, so the caller can read them without unpacking the archive again.
backup_probe() {
	local _arc="$1" _wd="$2" _members _dir

	PROBE_MODE='gzip'
	PROBE_VESTA='no'
	PROBE_WEB='' PROBE_MAIL='' PROBE_DB='' PROBE_UDIR='' PROBE_DNS='' PROBE_TPL=''
	PROBE_CRON='no' PROBE_PACKAGES='' PROBE_WEB_SYSTEM='' PROBE_PROXY_SYSTEM='' PROBE_EXPORT_MAP=''
	PROBE_ORIGIN='' PROBE_RECORDS="$_wd"
	PROBE_DIFF_BASE='' PROBE_DIFF_MEMBERS=''

	[ -f "$_arc" ] || return 1
	_members=$(backup_members "$_arc" 2> /dev/null) || return 1
	[ -n "$_members" ] || return 1

	# Feature detection, not a marker: no archive carries an origin line, so absence would decide. Vesta
	# is only detected here; refusing it is the caller's.
	if grep -qx './vesta/' <<< "$_members" || grep -qx './vesta' <<< "$_members"; then
		PROBE_VESTA='yes'
	fi
	grep -qx './.zstd' <<< "$_members" && PROBE_MODE='zstd'

	# Names from the member paths, one pass per subsystem: the archive is compressed, so per-object
	# extraction would walk it N times. One name per LINE: a home entry can be called "my documents".
	PROBE_WEB=$(sed -n 's|^\./web/\([^/]*\)/'"$BACKUP_CONTAINER"'/web\.conf$|\1|p' <<< "$_members" | sort -u)
	PROBE_MAIL=$(sed -n 's|^\./mail/\([^/]*\)/'"$BACKUP_CONTAINER"'/mail\.conf$|\1|p' <<< "$_members" | sort -u)
	PROBE_DB=$(sed -n 's|^\./db/\([^/]*\)/'"$BACKUP_CONTAINER"'/db\.conf$|\1|p' <<< "$_members" | sort -u)
	# Two expressions, not one alternation: | is the delimiter, so \| inside the pattern would be an
	# escaped delimiter and match nothing. Greedy \(.*\) so a name with a dot of its own survives.
	PROBE_UDIR=$(sed -n -e 's|^\./user_dir/\(.*\)\.tar\.gz$|\1|p' -e 's|^\./user_dir/\(.*\)\.tar\.zst$|\1|p' \
		<<< "$_members" | sort -u)
	# dns/ is the one we never write and never restore. Zones by NAME, because for somebody moving
	# off HestiaCP the count is not the answer to the question they are actually asking.
	PROBE_DNS=$(sed -n 's|^\./dns/\([^/]*\)/.*|\1|p' <<< "$_members" | sort -u)
	# Custom templates: archived by HestiaCP, never read back here, so they are a loss to name.
	PROBE_TPL=$(sed -n 's|^\./web/\([^/]*\)/template/.*|\1|p' <<< "$_members" | sort -u)
	grep -qx "\./cron/cron\.conf" <<< "$_members" && PROBE_CRON='yes'
	PROBE_PACKAGES=$(sed -n "s|^\./$BACKUP_CONTAINER/packages/\(.*\)\.pkg$|\1|p" <<< "$_members" | sort -u)

	# One extraction for every record member. A pattern that matches nothing is not an error: an
	# archive without a mail section is a fact to report, not a failure to read.
	mkdir -p "$_wd" || return 1
	tar -xf "$_arc" -C "$_wd" --wildcards --no-wildcards-match-slash \
		"./$BACKUP_CONTAINER/user.conf" "./$BACKUP_CONTAINER/web-system" "./$BACKUP_CONTAINER/origin" \
		"./$BACKUP_CONTAINER/export-map" \
		2> /dev/null || true
	tar -xf "$_arc" -C "$_wd" --wildcards \
		"./$BACKUP_CONTAINER/packages/*" "./web/*/$BACKUP_CONTAINER/web.conf" \
		"./mail/*/$BACKUP_CONTAINER/mail.conf" "./db/*/$BACKUP_CONTAINER/db.conf" \
		"./cron/cron.conf" 2> /dev/null || true

	_dir="$_wd/$BACKUP_CONTAINER"
	if [ -f "$_dir/web-system" ]; then
		PROBE_WEB_SYSTEM=$(sed -n "s/.*WEB_SYSTEM='\([^']*\)'.*/\1/p" "$_dir/web-system")
		PROBE_PROXY_SYSTEM=$(sed -n "s/.*PROXY_SYSTEM='\([^']*\)'.*/\1/p" "$_dir/web-system")
	fi
	[ -f "$_dir/origin" ] && PROBE_ORIGIN=$(head -n1 "$_dir/origin")
	# Only an export carries this: what it translated for foreign readers, with the originals.
	[ -f "$_dir/export-map" ] && PROBE_EXPORT_MAP="$_dir/export-map"

	# A differential archive has to say so before anyone restores it: everything else it carries is
	# complete, but these members are not, and the base is the only thing that completes them.
	if grep -qx "\./$BACKUP_CONTAINER/backup.base" <<< "$_members"; then
		PROBE_DIFF_BASE=$(tar -xOf "$_arc" "./$BACKUP_CONTAINER/backup.base" 2> /dev/null \
			| sed -n "s/.*BASE='\([^']*\)'.*/\1/p")
		PROBE_DIFF_MEMBERS=$(tar -xOf "$_arc" "./$BACKUP_CONTAINER/backup.members" 2> /dev/null \
			| sed -n 's/=diff$//p')
	fi
	return 0
}

# backup_report_count LIST: how many entries a probe list holds (it is newline separated, and an
# empty string is zero entries, not one).
backup_report_count() {
	[ -n "$1" ] || {
		echo 0
		return
	}
	grep -c . <<< "$1"
}

# Keys this host can write for KIND. Three sources because each alone under-reports: the registry lags,
# live records show only what is in use, the command sweep is the population-independent one.
backup_local_keys() {
	local _kind="$1" _f _line
	# A missing user directory is the wrong place, not "no keys", the other two sources cannot stand in.
	if [ ! -d "$CONF_DIR/users" ]; then
		echo "Warning!: $CONF_DIR/users is not there - the live-record key source read nothing" >&2
	fi
	{
		syshealth_known_keys "$_kind" 2> /dev/null | tr ' ' '\n'
		for _f in "$CONF_DIR"/users/*/"$_kind.conf"; do
			[ -f "$_f" ] || continue
			while IFS= read -r _line || [ -n "$_line" ]; do
				record_keys "$_line"
			done < "$_f"
		done
		# What any command on this box could add to such a record, independent of who uses it today.
		grep -ho "add_object_key[^#]*'\([A-Z][A-Z0-9_]*\)'[[:space:]]*'" "$BIN"/h-* 2> /dev/null \
			| grep -o "'[A-Z][A-Z0-9_]*'" | tr -d "'"
		[ "$_kind" = web ] && echo PHP_PROFILE
	} 2> /dev/null | sed '/^$/d' | sort -u
}

# backup_report: what this host cannot restore from the probed archive, all derived. An empty report
# is PRINTED: "nothing falls away" must not look like "the probe read nothing".
backup_report() {
	local _found=0 _n _obj _rec _keys _unknown _tpl _eff _ver _missing _pkg _local _hostkeys _installed
	local _o_mode _o_fmt _o_who _prot _dom _file _bl _e _bl_list _dip _dnet _dholder

	echo "-- ARCHIVE --"
	printf '   %s compressed\n' "$PROBE_MODE"
	# Nothing below is printed for a Vesta archive: every count is derived from ./hestia, so it would
	# read 0 web, 0 mail and then "nothing falls away" about a file this host will not read at all.
	if [ "$PROBE_VESTA" = 'yes' ]; then
		printf '   VESTA archive - HestiaRE does not restore these, and this one will be refused\n'
		return 0
	fi
	# "home entries", not directories: h-backup-user walks `ls -a`, so plain files are in there too.
	printf '   objects: %s web, %s mail, %s database, %s home entr%s, cron %s\n' \
		"$(backup_report_count "$PROBE_WEB")" "$(backup_report_count "$PROBE_MAIL")" \
		"$(backup_report_count "$PROBE_DB")" "$(backup_report_count "$PROBE_UDIR")" \
		"$([ "$(backup_report_count "$PROBE_UDIR")" = 1 ] && echo y || echo ies)" "$PROBE_CRON"
	if [ -n "$PROBE_DIFF_BASE" ]; then
		printf '   DIFFERENTIAL against %s\n' "$PROBE_DIFF_BASE"
		if [ -n "$PROBE_DIFF_MEMBERS" ]; then
			printf '   incomplete without it: %s\n' "$(tr '\n' ' ' <<< "$PROBE_DIFF_MEMBERS")"
		fi
	fi
	# The origin line describes, never decides: on a disagreement the members are what the restore
	# acts on, and the disagreement is worth printing.
	if [ -n "$PROBE_ORIGIN" ]; then
		_o_mode=$(backup_origin_field BACKUP_MODE)
		_o_fmt=$(backup_origin_field FORMAT)
		printf '   origin: %s %s, format %s, written %s\n' \
			"$(backup_origin_field PRODUCER)" "$(backup_origin_field VERSION)" \
			"${_o_fmt:-?}" "$(backup_origin_field CREATED)"
		if [ -n "$_o_mode" ] && [ "$_o_mode" != "$PROBE_MODE" ]; then
			printf '   origin says %s compression, the archive is %s - the contents decide\n' \
				"$_o_mode" "$PROBE_MODE"
		fi
		if [ -n "$_o_fmt" ] && [ "$_o_fmt" != "$BACKUP_ORIGIN_FORMAT" ]; then
			printf '   origin format %s, this host knows %s - read as far as the members allow\n' \
				"$_o_fmt" "$BACKUP_ORIGIN_FORMAT"
		fi
		# A producer nobody here writes is what a forensic marker is for. Said, not acted on.
		_o_who=$(backup_origin_field PRODUCER)
		if [ "$_o_who" != 'hestiare' ]; then
			printf '   origin names a producer this host does not write: %s\n' "${_o_who:-none at all}"
		fi
	else
		printf '   origin: not stated - recognised by its contents\n'
	fi

	echo "-- WHAT THIS HOST CANNOT RESTORE --"

	# Named rather than counted: for a migration this is the question actually being asked.
	if [ -n "$PROBE_DNS" ]; then
		_found=1
		printf '   %s DNS zone(s), which this host does not serve at all (#58) - the records are in\n' \
			"$(backup_report_count "$PROBE_DNS")"
		printf '   the archive and stay there, nothing here reads them:\n'
		sed 's/^/      /' <<< "$PROBE_DNS"
	fi

	if [ -n "$PROBE_TPL" ]; then
		_found=1
		printf '   custom web template(s) for %s domain(s) - this host renders from its own set\n' \
			"$(backup_report_count "$PROBE_TPL")"
	fi

	# Webmail settings and address books sit in one table set per box, shared by every mailbox, so
	# the server backup carries them. Said whenever the archive has mail domains.
	if [ -n "$PROBE_MAIL" ]; then
		_found=1
		printf '   webmail settings and address books for %s mail domain(s) - shared per box, so the server backup carries them\n' \
			"$(backup_report_count "$PROBE_MAIL")"
	fi

	# An uninstalled webmail client degrades to the disabled vhost while the record keeps the archived
	# name, so the domain serves nothing and only the report can say so.
	_wm=''
	while IFS= read -r _dom; do
		[ -n "$_dom" ] || continue
		_file=$(backup_record_file mail "$_dom")
		[ -s "$_file" ] || continue
		_client=$(sed -n "s/.*WEBMAIL='\([^']*\)'.*/\1/p" <<< "$(head -n1 "$_file")")
		# Ask about the value the restore will WRITE, not the translated one an export carries.
		if [ -n "$PROBE_EXPORT_MAP" ]; then
			_orig=$(awk -F'\t' -v d="$_dom" '$1 == "mail" && $2 == d && $3 == "WEBMAIL" {print $4}' \
				"$PROBE_EXPORT_MAP")
			[ -n "$_orig" ] && _client="$_orig"
		fi
		if [ -n "$_client" ] && [ "$_client" != 'disabled' ] \
			&& ! grep -qwF -- "$_client" <<< "${WEBMAIL_SYSTEM//,/ }"; then
			_wm="$_wm$_dom: $_client"$'\n'
		fi
	done <<< "$PROBE_MAIL"
	if [ -n "$_wm" ]; then
		_found=1
		printf '   webmail on %s mail domain(s) - the archived client is not installed here (this host offers: %s),\n' \
			"$(backup_report_count "$_wm")" "${WEBMAIL_SYSTEM:-none}"
		printf '   so they get the disabled vhost until h-add-mail-domain-webmail names one this host has:\n'
		sed '/^$/d;s/^/      /' <<< "$_wm"
	fi

	# Protections a domain asks for that this host cannot render. The setting survives on purpose, so only
	# the report can say it does nothing here. Asked of the renderers, and only where present.
	[ -f "$HESTIA/include/botpolicy.sh" ] && { type botpolicy_family_enabled > /dev/null 2>&1 || source "$HESTIA/include/botpolicy.sh"; }
	_prot=''
	while IFS= read -r _dom; do
		[ -n "$_dom" ] || continue
		_file=$(backup_record_file web "$_dom")
		[ -s "$_file" ] || continue
		_rec=$(head -n1 "$_file")
		# The switch decides whether CrowdSec reads the domain's log, so it acts wherever CrowdSec runs, L7 or not.
		if [ "$(sed -n "s/.*CROWDSEC='\([^']*\)'.*/\1/p" <<< "$_rec")" = 'yes' ] && [ -z "$CROWDSEC_SYSTEM" ]; then
			_prot="$_prot$_dom: CrowdSec"$'\n'
		fi
		_bl=$(sed -n "s/.*BOTLIMIT='\([^']*\)'.*/\1/p" <<< "$_rec")
		type botpolicy_family_enabled > /dev/null 2>&1 || continue
		# Split on the comma and only there: unquoted, a '*' would glob against the cwd.
		IFS=',' read -r -a _bl_list <<< "$_bl"
		for _e in "${_bl_list[@]}"; do
			[ -n "$_e" ] || continue
			botpolicy_family_enabled "${_e%%:*}" || _prot="$_prot$_dom: bot family ${_e%%:*}"$'\n'
		done
	done <<< "$PROBE_WEB"
	if [ -n "$_prot" ]; then
		_found=1
		printf '   protection(s) restored as a setting but inactive here, because this host cannot render them:\n'
		sed '/^$/d;s/^/      /' <<< "$_prot"
	fi

	# A section this host has no subsystem for is dropped in full. With the count: "mail is skipped"
	# and "your 40 mail domains are skipped" are different sentences.
	for _n in web:WEB_SYSTEM:PROBE_WEB mail:MAIL_SYSTEM:PROBE_MAIL db:DB_SYSTEM:PROBE_DB cron:CRON_SYSTEM:PROBE_CRON; do
		_obj="${_n%%:*}"
		_rec="${_n#*:}"
		_keys="${_rec#*:}"
		_rec="${_rec%%:*}"
		[ -n "${!_rec}" ] && continue
		if [ "$_obj" = cron ]; then
			[ "$PROBE_CRON" = 'yes' ] || continue
			_found=1
			printf '   the cron section, because this host has no CRON_SYSTEM\n'
		else
			_n=$(backup_report_count "${!_keys}")
			[ "$_n" -gt 0 ] || continue
			_found=1
			printf '   %s %s object(s), because this host has no %s\n' "$_n" "$_obj" "$_rec"
		fi
	done

	# Finer than the section check above: a host can have a DB_SYSTEM and still not the engine one
	# database was dumped from, and the import has no default branch to survive that.
	if [ -n "$DB_SYSTEM" ]; then
		while IFS= read -r _obj; do
			[ -n "$_obj" ] || continue
			_eff=$(backup_db_type "$_obj")
			backup_db_type_supported "$_eff" && continue
			_found=1
			if [ -n "$_eff" ]; then
				printf '   database %s, a %s dump, and this host runs %s\n' "$_obj" "$_eff" "$DB_SYSTEM"
			else
				printf '   database %s, whose record names no engine at all\n' "$_obj"
			fi
		done <<< "$PROBE_DB"
	fi

	[ "$_found" -eq 0 ] && printf '   nothing - every object in this archive has a home on this host\n'

	echo "-- WHAT WILL BE REWRITTEN --"
	_found=0

	# The archived docker /24 is kept when it is free and reallocated when another customer holds it. Applications may
	# carry that address, so the answer belongs HERE, before the run, not only in a line the restore prints.
	_dip=$(sed -n "s/.*DOCKER_IP='\([^']*\)'.*/\1/p" "$PROBE_RECORDS/$BACKUP_CONTAINER/user.conf" 2> /dev/null | head -1)
	if [ -n "$_dip" ]; then
		# -F on the net: it carries dots, and as a regex they match any character.
		_dnet="${_dip%.*}"
		_dholder=$(grep -lF "DOCKER_IP='$_dnet." "$CONF_DIR"/users/*/user.conf 2> /dev/null \
			| grep -Fxv "$CONF_DIR/users/$user/user.conf" | head -1)
		if [ -n "$_dholder" ]; then
			_found=1
			printf '   docker subnet %s.0/24 is held by %s - the restore takes another one, and an\n' \
				"$_dnet" "$(basename "$(dirname "$_dholder")")"
			printf '   application with a hardcoded address needs its configuration updated\n'
		fi
	fi

	# A different web model on the archive side means custom includes may not apply.
	if [ -n "$PROBE_WEB" ]; then
		if [ -z "$PROBE_WEB_SYSTEM" ]; then
			_found=1
			printf '   web model unknown (archive predates it) - review the restored vhosts by hand\n'
		elif [ "$PROBE_WEB_SYSTEM" != "$WEB_SYSTEM" ] || [ "$PROBE_PROXY_SYSTEM" != "$PROXY_SYSTEM" ]; then
			_found=1
			printf '   web model %s/%s -> %s/%s, so custom includes may not apply\n' \
				"${PROBE_WEB_SYSTEM:-none}" "${PROBE_PROXY_SYSTEM:-none}" \
				"${WEB_SYSTEM:-none}" "${PROXY_SYSTEM:-none}"
		fi
	fi

	# accept_web_template is asked, not re-implemented, and the PHP versions come from
	# backup_php_missing: a second copy of either is how a report and a gate come to disagree.
	backup_php_missing "$PROBE_WEB"
	_missing="$BACKUP_PHP_MISSING"
	while IFS= read -r _obj; do
		[ -n "$_obj" ] || continue
		_rec=$(head -n1 "$(backup_record_file web "$_obj")" 2> /dev/null) || continue
		[ -n "$_rec" ] || continue
		for _n in TPL:web PROXY:proxy; do
			_tpl=$(sed -n "s/.*[[:space:]]${_n%%:*}='\([^']*\)'.*/\1/p" <<< " $_rec")
			[ -n "$_tpl" ] || continue
			read -r _eff _ < <(accept_web_template "${_n#*:}" "$_tpl" 2> /dev/null)
			# An empty answer is not a remap to nothing: a role this model lacks must print no line.
			[ -n "$_eff" ] || continue
			[ "$_eff" = "$_tpl" ] && continue
			_found=1
			printf '   %s: %s template %s -> %s\n' "$_obj" "${_n#*:}" "$_tpl" "$_eff"
		done
	done <<< "$PROBE_WEB"
	if [ -n "$_missing" ]; then
		_found=1
		printf '   not installed here: PHP %s - these domains would move to the default (%s):\n' \
			"${_missing// /, }" "$(multiphp_default_version 2> /dev/null)"
		printf '%s' "$BACKUP_PHP_MOVES" | while read -r _dom _ver; do printf '     %s (%s)\n' "$_dom" "$_ver"; done
	fi

	# Record keys this host neither knows nor writes, three-way so our own newer fields do not read
	# as foreign.
	for _n in web mail db; do
		_hostkeys=" $(backup_local_keys "$_n" | tr '\n' ' ') "
		_unknown=''
		_keys="PROBE_${_n^^}"
		while IFS= read -r _obj; do
			[ -n "$_obj" ] || continue
			_rec=$(head -n1 "$(backup_record_file "$_n" "$_obj")" 2> /dev/null) || continue
			while IFS= read -r _tpl; do
				[ -n "$_tpl" ] || continue
				[[ "$_hostkeys" == *" $_tpl "* ]] && continue
				[[ " $_unknown " == *" $_tpl "* ]] && continue
				_unknown="$_unknown $_tpl"
			done < <(record_keys "$_rec")
		done <<< "${!_keys}"
		if [ -n "$_unknown" ]; then
			_found=1
			printf '   %s records carry key(s) this host does not use:%s\n' "$_n" "$_unknown"
		fi
	done

	# Package limits from a box with subsystems this one lacks. Derived by comparing key sets, so a
	# future divergence shows up without an edit here.
	for _pkg in $PROBE_PACKAGES; do
		[ -f "$PROBE_RECORDS/$BACKUP_CONTAINER/packages/$_pkg.pkg" ] || continue
		_local=" $(cat "$CONF_DIR/packages/"*.pkg 2> /dev/null | grep -o "^[A-Z][A-Z0-9_]*=" | tr -d '=' | sort -u | tr '\n' ' ') "
		_unknown=$(grep -o "^[A-Z][A-Z0-9_]*=" "$PROBE_RECORDS/$BACKUP_CONTAINER/packages/$_pkg.pkg" | tr -d '=' | sort -u \
			| while IFS= read -r _tpl; do [[ "$_local" == *" $_tpl "* ]] || printf ' %s' "$_tpl"; done)
		if [ -n "$_unknown" ]; then
			_found=1
			printf '   package %s sets limit(s) this host has no subsystem for:%s\n' "$_pkg" "$_unknown"
		fi
	done

	[ "$_found" -eq 0 ] && printf '   nothing - every value comes back exactly as it was archived\n'
	return 0
}

# backup_db_type OBJECT: the engine a database record asks for (mysql, pgsql), or nothing.
backup_db_type() {
	local _rec
	_rec=$(head -n1 "$(backup_record_file db "$1")" 2> /dev/null) || return 0
	sed -n "s/.*[[:space:]]TYPE='\([^']*\)'.*/\1/p" <<< " $_rec"
}

# backup_db_type_supported TYPE: DB_SYSTEM is a COMMA LIST, so "is it set" would say yes to a
# postgres dump on a box without postgres.
backup_db_type_supported() {
	[ -n "$1" ] || return 1
	[[ ",${DB_SYSTEM}," == *",$1,"* ]]
}

# Consent before the first write: selector, CONSENT argument or TTY prompt. An argument, never an env
# prefix, and a closed set, never a character class.
RESTORE_CONSENT_TOKENS='all web mail db cron udir leftovers php-fallback'

# restore_consent_parse LIST [TOKENSET]: validate against a closed set; an unknown token is refused,
# not dropped. TOKENSET is a parameter because the server restore consents to COMPONENTS.
restore_consent_parse() {
	local _item _set="${2:-$RESTORE_CONSENT_TOKENS}"
	RESTORE_CONSENT=' '
	[ -n "$1" ] || return 0
	for _item in ${1//,/ }; do
		[ -n "$_item" ] || continue
		case " $_set " in
			*" $_item "*) RESTORE_CONSENT="$RESTORE_CONSENT$_item " ;;
			*) return 1 ;;
		esac
	done
	return 0
}

# restore_consent_has TOKEN: named, or covered by 'all'. 'all' covers the sections and not
# php-fallback: moving domains onto another PHP version is not part of "restore everything".
restore_consent_has() {
	[ "$1" = 'php-fallback' ] || case "${RESTORE_CONSENT:- }" in
		*" all "*) return 0 ;;
	esac
	case "${RESTORE_CONSENT:- }" in
		*" $1 "*) return 0 ;;
	esac
	return 1
}

# restore_consent_selector SELECTOR: does it name specific objects? Empty and '*' mean the whole
# section, which is the case that needs asking; 'no' means the section is off.
restore_consent_selector() {
	case "$1" in
		'' | '*' | 'no') return 1 ;;
		*) return 0 ;;
	esac
}

# restore_consent_ask TOKEN QUESTION: 0 if this run may write TOKEN, 1 if not.
restore_consent_ask() {
	local _ans
	restore_consent_has "$1" && return 0
	# A prompt only where somebody can answer: `read` on a queue's stdin eats the next pipe line.
	if [ -t 0 ]; then
		# php-fallback is outside 'all', so it offers no 'a', and an 'a' typed from habit counts as no.
		if [ "$1" = 'php-fallback' ]; then
			read -r -p "$2 [y/N] " _ans
		else
			read -r -p "$2 [y/N/a=all] " _ans
		fi
		case "$_ans" in
			y | Y)
				RESTORE_CONSENT="$RESTORE_CONSENT$1 "
				return 0
				;;
			# 'a' sets the all token, which does not cover php-fallback.
			a | A)
				[ "$1" != 'php-fallback' ] || return 1
				RESTORE_CONSENT="$RESTORE_CONSENT$1 all "
				return 0
				;;
		esac
	fi
	return 1
}

# backup_php_missing DOMAIN-LIST: one derivation, two readers, so the list is a parameter. Globals,
# not stdout: in a $() subshell the unreadable register would not reach the caller. BACKUP_PHP_MOVES holds one
# "DOMAIN VERSION" line per domain that would leave its version.
backup_php_missing() {
	local _list="$1" _dom _rec _ver _missing='' _installed _file
	BACKUP_PHP_UNREADABLE=''
	BACKUP_PHP_MISSING=''
	BACKUP_PHP_MOVES=''
	[ -n "$WEB_BACKEND" ] || return 0
	_installed=" $($BIN/h-list-sys-php plain 2> /dev/null | tr '\n' ' ') "
	while IFS= read -r _dom; do
		[ -n "$_dom" ] || continue
		# A record that is not there is a broken assumption, not a domain without a version: read as
		# the latter it reports "nothing missing" and waves the run onto the default PHP.
		_file=$(backup_record_file web "$_dom")
		if [ ! -s "$_file" ]; then
			BACKUP_PHP_UNREADABLE="$BACKUP_PHP_UNREADABLE $_dom"
			continue
		fi
		_rec=$(head -n1 "$_file")
		_ver=$(sed -n "s/.*PHP_VERSION='\([^']*\)'.*/\1/p" <<< "$_rec")
		[ -z "$_ver" ] && _ver=$(sed -n "s/.*BACKEND='PHP-\([0-9]*\)_\([0-9]*\)'.*/\1.\2/p" <<< "$_rec")
		{ [ -z "$_ver" ] || [ "$_ver" = 'none' ]; } && continue
		# Format first, as in restore_php_installed: a value with a blank could span two installed versions.
		[[ "$_ver" =~ ^[0-9]+\.[0-9]+$ ]] && [[ "$_installed" == *" $_ver "* ]] && continue
		_missing="$_missing $_ver"
		BACKUP_PHP_MOVES="$BACKUP_PHP_MOVES$_dom $_ver"$'\n'
	done <<< "$_list"
	BACKUP_PHP_MISSING=$(tr ' ' '\n' <<< "$_missing" | sed '/^$/d' | sort -u | tr '\n' ' ' | sed 's/ $//')
}

# What the restore cannot put back but the archive holds. Same derivation as the loss report, so the two
# cannot drift. Sets LEFTOVERS_PATTERNS, LEFTOVERS_SUMMARY and LEFTOVERS_DEGRADED.
backup_leftovers_plan() {
	local _obj _eff
	LEFTOVERS_PATTERNS=''
	LEFTOVERS_SUMMARY=''
	LEFTOVERS_DEGRADED=''
	# <mode>TAB<pattern>: 'w' lets tar read it as a wildcard, 'x' literally; only OUR patterns are
	# wildcards, or a database named x* extracts xyz too. A fourth argument marks a whole missing section.
	_lo() {
		LEFTOVERS_PATTERNS="$LEFTOVERS_PATTERNS$1"$'\t'"$2"$'\n'
		LEFTOVERS_SUMMARY="$LEFTOVERS_SUMMARY$3"$'\n'
		[ -n "$4" ] && LEFTOVERS_DEGRADED="$LEFTOVERS_DEGRADED$3"$'\n'
		return 0
	}

	[ -n "$PROBE_DNS" ] && _lo w './dns/*' "$(backup_report_count "$PROBE_DNS") DNS zone(s), records and zone files"
	[ -n "$PROBE_TPL" ] && _lo w './web/*/template/*' "custom web template(s) for $(backup_report_count "$PROBE_TPL") domain(s)"

	[ -z "$WEB_SYSTEM" ] && [ -n "$PROBE_WEB" ] && _lo w './web/*' "$(backup_report_count "$PROBE_WEB") web object(s), no WEB_SYSTEM here" d
	[ -z "$MAIL_SYSTEM" ] && [ -n "$PROBE_MAIL" ] && _lo w './mail/*' "$(backup_report_count "$PROBE_MAIL") mail object(s), no MAIL_SYSTEM here" d
	[ "$PROBE_CRON" = 'yes' ] && [ -z "$CRON_SYSTEM" ] && _lo w './cron/*' "the cron section, no CRON_SYSTEM here" d

	if [ -z "$DB_SYSTEM" ]; then
		[ -n "$PROBE_DB" ] && _lo w './db/*' "$(backup_report_count "$PROBE_DB") database(s), no DB_SYSTEM here" d
	else
		# Per object: a host can have a DB_SYSTEM and still not the engine one dump was taken from.
		while IFS= read -r _obj; do
			[ -n "$_obj" ] || continue
			_eff=$(backup_db_type "$_obj")
			backup_db_type_supported "$_eff" && continue
			_lo x "./db/$_obj" "database $_obj, a ${_eff:-nameless} dump this host cannot load"
		done <<< "$PROBE_DB"
	fi
	unset -f _lo
}

# backup_leftovers_export ARCHIVE OWNER STAMP: hand over what the plan named, into ~OWNER/leftovers/STAMP, 0700, never
# under web/: these are database dumps and mail spools. The home is the customer's, so root fills a directory of its own
# it entered through home_cd and gives it away only at the end; a planted link would take the chown elsewhere.
backup_leftovers_export() {
	local _arc="$1" _owner="$2" _rel="leftovers/$3" _mode _pat _why _before _after _i=0
	LEFTOVERS_DONE=''
	LEFTOVERS_FAILED=''
	[ -n "$LEFTOVERS_PATTERNS" ] || return 0
	# Nothing landed is said as such, or the caller's report goes silent about the whole plan.
	if ! [[ "$3" =~ ^[0-9A-Za-z_-]+$ ]] || ! home_dir_own "$_owner" leftovers "$_owner:$_owner" 0700 \
		|| ! home_run "$_owner" leftovers -- mkdir -m 0700 -- "$3"; then
		LEFTOVERS_FAILED=$LEFTOVERS_SUMMARY
		return 1
	fi
	while IFS=$'\t' read -r _mode _pat; do
		[ -n "$_pat" ] || continue
		_i=$((_i + 1))
		_why=$(sed -n "${_i}p" <<< "$LEFTOVERS_SUMMARY")
		# Counted, not trusted: tar's exit status does not say whether anything landed.
		_before=$(home_run "$_owner" "$_rel" root -- find . -type f 2> /dev/null | wc -l)
		if [ "$_mode" = 'w' ]; then
			home_run "$_owner" "$_rel" root -- tar -xf "$_arc" -C . --no-same-owner --wildcards "$_pat" 2> /dev/null
		else
			home_run "$_owner" "$_rel" root -- tar -xf "$_arc" -C . --no-same-owner --no-wildcards "$_pat" 2> /dev/null
		fi
		_after=$(home_run "$_owner" "$_rel" root -- find . -type f 2> /dev/null | wc -l)
		if [ "$_after" -gt "$_before" ]; then
			LEFTOVERS_DONE="$LEFTOVERS_DONE$_why"$'\n'
		else
			LEFTOVERS_FAILED="$LEFTOVERS_FAILED$_why"$'\n'
		fi
	done <<< "$LEFTOVERS_PATTERNS"
	_lo_report() { backup_report > loss-report.txt 2> /dev/null; }
	# chmod while the directory is still root's; chown -R walks without following links.
	home_run "$_owner" "$_rel" root -- _lo_report
	home_run "$_owner" "$_rel" root -- chmod -R u=rwX,go= .
	home_run "$_owner" "$_rel" root -- chown -R "$_owner:$_owner" .
	unset -f _lo_report
	[ -z "$LEFTOVERS_FAILED" ]
}

# Server backup: state that belongs to the box, not to one customer (the webmail databases hold every mailbox's
# identities and settings in ONE table set). Components are derived from what the box has, not from a fixed list.

# sqlite_snapshot FILE DEST: .backup, not cp: WAL mode lets a copy tear. Without the client the copy
# is still taken, but the caller is told the guarantee is gone.
sqlite_snapshot() {
	command -v sqlite3 > /dev/null 2>&1 || return 2
	sqlite3 "$1" ".backup '$2'" 2> /dev/null || return 1
	sqlite_ok "$2"
}

# sqlite_is_db FILE: sqlite's file header, so a foreign .db in the store directory can be named and
# passed over instead of read as a store that failed.
sqlite_is_db() {
	# 15 bytes, not the header's full 16: the 16th is the NUL terminator, and a command substitution
	# drops it with a warning on stderr. Comparing the 15 printable ones is the same test, quietly.
	[ "$(head -c 15 -- "$1" 2> /dev/null)" = 'SQLite format 3' ]
}

# sqlite_ok FILE: is this a sqlite database that reads back whole? The analogue of the dump
# completeness gate, and the reason the restore can verify BEFORE it overwrites anything.
sqlite_ok() {
	command -v sqlite3 > /dev/null 2>&1 || return 2
	[ "$(sqlite3 "$1" 'PRAGMA integrity_check' 2> /dev/null | head -1)" = 'ok' ]
}

# server_components: one line per component: NAME<TAB>WHAT, WHAT being
# dir:<path> | db:<engine>:<name> | sqlite:<file>.
server_components() {
	local _wm _items _f

	_items=''
	# Only the webmail actually installed: WEBMAIL_SYSTEM is a comma list and either side may be off.
	local -a __wm_list
	IFS=, read -ra __wm_list <<< "$WEBMAIL_SYSTEM"
	for _wm in "${__wm_list[@]}"; do
		[ -n "$_wm" ] || continue
		case "$_wm" in
			roundcube)
				[ -d /etc/roundcube ] && _items="$_items dir:/etc/roundcube"
				backup_db_exists mysql roundcube && _items="$_items db:mysql:roundcube"
				# The sqlite store holds what the mysql one does. Found by looking, so a box using both is covered twice
				# rather than by whichever DSN a config parse picked.
				for _f in /var/lib/roundcube/db/*.db; do
					[ -f "$_f" ] && _items="$_items sqlite:$_f"
				done
				;;
			tachyon | snappymail)
				[ -d /etc/tachyon/data ] && _items="$_items dir:/etc/tachyon/data"
				backup_db_exists mysql tachyon && _items="$_items db:mysql:tachyon"
				;;
		esac
	done
	[ -n "$_items" ] && printf 'webmail\t%s\n' "${_items# }"

	[ -f "$HESTIA/conf/hestia.conf" ] && printf 'hestia\tdir:%s\n' "$HESTIA/conf/hestia.conf"
	[ -d "$CONF_DIR/packages" ] && printf 'packages\tdir:%s\n' "$CONF_DIR/packages"

	_items=''
	[ -d "$CONF_DIR/firewall" ] && _items="$_items dir:$CONF_DIR/firewall"
	[ -d /etc/fail2ban/jail.d ] && _items="$_items dir:/etc/fail2ban/jail.d"
	[ -n "$_items" ] && printf 'firewall\t%s\n' "${_items# }"
	return 0
}

# backup_db_exists ENGINE NAME: is that database here? Asked, not assumed from a config key.
backup_db_exists() {
	local _dbs
	case "$1" in
		mysql)
			# A local server that does not answer must not read as "no such database".
			if ! _dbs=$(mariadb -N -e 'SHOW DATABASES' 2> /dev/null); then
				[ -x /usr/sbin/mariadbd ] && echo "Warning!: the local database server did not answer, database $2 left out" >&2
				return 1
			fi
			grep -qxF "$2" <<< "$_dbs"
			;;
		*) return 1 ;;
	esac
}

# server_component_items NAME: the items of one component, or nothing if this box has no such one.
server_component_items() {
	server_components | while IFS=$'\t' read -r _n _i; do
		[ "$_n" = "$1" ] && printf '%s\n' "$_i"
	done
}

# restore_pair_conflict WEB_DOMAINS MAIL_DOMAINS: the reason, if a web name (domain or alias, read from the records under
# PROBE_RECORDS) mail.<d> or webmail.<d> meets the mail domain <d>, in the backup or on the box. Run before writing.
restore_pair_conflict() {
	local _w _names _n _r _m _rec _a
	while IFS= read -r _w; do
		[ -n "$_w" ] || continue
		_names=$_w
		_rec=$(backup_record_file web "$_w")
		if [ -s "$_rec" ] && _a=$(record_field "$(head -n1 "$_rec")" ALIAS); then
			_names="$_names"$'\n'"${_a//,/$'\n'}"
		fi
		while IFS= read -r _n; do
			[ -n "$_n" ] || continue
			for _r in mail ${WEBMAIL_ALIAS:+"$WEBMAIL_ALIAS"}; do
				[ "${_n%%.*}" = "$_r" ] || continue
				if grep -qxF -- "${_n#*.}" <<< "$2"; then
					echo "the backup carries the web name $_n and the mail domain ${_n#*.}, which cannot coexist"
					return 0
				fi
			done
			_m=$(is_mail_web_pair_free "$_n" web) || {
				echo "${_m#Error: }"
				return 0
			}
		done <<< "$_names"
	done <<< "$1"
	while IFS= read -r _m; do
		[ -n "$_m" ] || continue
		_r=$(is_mail_web_pair_free "$_m" mail) || {
			echo "${_r#Error: }"
			return 0
		}
	done <<< "$2"
	return 0
}

# backup_record_file KIND OBJECT: the extracted record of one object, or nothing.
backup_record_file() {
	case "$1" in
		web) echo "$PROBE_RECORDS/web/$2/$BACKUP_CONTAINER/web.conf" ;;
		mail) echo "$PROBE_RECORDS/mail/$2/$BACKUP_CONTAINER/mail.conf" ;;
		db) echo "$PROBE_RECORDS/db/$2/$BACKUP_CONTAINER/db.conf" ;;
		user) echo "$PROBE_RECORDS/$BACKUP_CONTAINER/user.conf" ;;
	esac
}

# Two allowed places per archive: $BACKUP/$user (every run writes here) and $BACKUP itself (hand-off spot: a migration
# archive an operator drops in by hand stays flat). Resolution lives only here, so it cannot fork per command.

# backup_user_dir USER: hestia owns it, the customer's group may enter; $BACKUP is 711 so names are
# not enumerable. The group may not exist yet; the next run repairs it.
backup_user_dir() {
	[ -d "$BACKUP/$1" ] || mkdir -p "$BACKUP/$1"
	chown hestia "$BACKUP/$1"
	getent group "$1" > /dev/null 2>&1 && chgrp "$1" "$BACKUP/$1"
	chmod 750 "$BACKUP/$1"
}

# backup_archive_path USER NAME: the two allowed places, customer folder first. -e follows symlinks,
# so the find must resolve back into its own directory. rc 1 = neither place, 2 = does not resolve.
backup_archive_path() {
	local _user="$1" _name="$2" _dir _real _dreal
	BACKUP_ARCHIVE='' BACKUP_ARCHIVE_DIR=''
	for _dir in "$BACKUP/$_user" "$BACKUP"; do
		[ -e "$_dir/$_name" ] || continue
		_real=$(realpath -e -- "$_dir/$_name" 2> /dev/null)
		_dreal=$(realpath -e -- "$_dir" 2> /dev/null)
		if [ -z "$_real" ] || [ -z "$_dreal" ] || [ "${_real%/*}" != "$_dreal" ] || [ ! -f "$_real" ]; then
			return 2
		fi
		BACKUP_ARCHIVE="$_dir/$_name"
		if [ "$_dir" = "$BACKUP" ]; then BACKUP_ARCHIVE_DIR='root'; else BACKUP_ARCHIVE_DIR='user'; fi
		return 0
	done
	return 1
}

local_backup() {

	rm -f $BACKUP/$user/$user.$backup_new_date.tar

	# Adopted and protected archives carry a date like any other, so the rotation would take them first. Excluded by NAME.
	backup_list=$(ls -lrt $BACKUP/$user/ 2> /dev/null | awk '{print $9}' | grep -E "^${user//./\\.}\.[0-9]{4}-.+\.tar$" \
		| sort | backup_drop_exempt "$USER_DATA/backup.conf")
	backups_count=$(grep -c . <<< "$backup_list")
	local_keep=$(backup_rotation_keep "$BACKUPS" "$USER_DATA/backup.conf")
	if [ "$local_keep" -le "$backups_count" ]; then

		for backup in $(echo "$backup_list" \
			| backup_set_removals "$USER_DATA/backup.conf" "$local_keep" "$diff_base"); do
			backup_date=$(echo $backup | sed -e "s/$user.//" -e "s/.tar$//")
			echo -e "$(date "+%F %T") Rotated: $backup_date" \
				| tee -a $BACKUP/$user/$user.log
			rm -f $BACKUP/$user/$backup
		done
	fi

	disk_usage=$(df $BACKUP | tail -n1 | tr ' ' '\n' | grep % | cut -f 1 -d %)
	if [ "$disk_usage" -ge "$BACKUP_DISK_LIMIT" ]; then
		rm -rf $tmpdir
		rm -f $BACKUP/$user/$user.log
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "Not enough disk space" | $SENDMAIL -s "$subj" "$email" "yes"
		check_result "$E_DISK" "Not enough dsk space"
	fi

	cd $tmpdir
	tar -cf $BACKUP/$user/$user.$backup_new_date.tar .
	chmod 640 $BACKUP/$user/$user.$backup_new_date.tar
	chown "hestia":"$user" $BACKUP/$user/$user.$backup_new_date.tar
	localbackup='yes'
	echo -e "$(date "+%F %T") Local: $BACKUP/$user/$user.$backup_new_date.tar" \
		| tee -a $BACKUP/$user/$user.log
}

# backup_target_keep TYPE: the target's BACKUPS_KEEP, else the customer's $BACKUPS. The pattern starts
# at 1: a keep of 0 handed to the rotation would be a mass deletion.
backup_target_keep() {
	local _k
	_k=$(sed -n "s/^BACKUPS_KEEP='\([1-9][0-9]*\)'.*/\1/p" "$HESTIA/conf/$1.backup.conf" 2> /dev/null | head -1)
	echo "${_k:-$BACKUPS}"
}

# remote_file_present TYPE NAME: asked from a FRESH listing, content over exit codes: the put pipelines
# discard theirs. Same pipelines as the rotation listings, CR stripped.
remote_file_present() {
	local _t="$1" _n="$2" _l=''
	case "$_t" in
		ftp)
			if [ -z "$BPATH" ]; then
				_l=$(ftpc "ls" | tr -d "\r" | awk '{print $9}')
			else
				_l=$(ftpc "cd $BPATH" "ls" | tr -d "\r" | awk '{print $9}')
			fi
			;;
		sftp)
			if [ -z "$BPATH" ]; then
				_l=$(sftpc "ls -l" | tr -d "\r" | awk '{print $9}')
			else
				_l=$(sftpc "cd $BPATH" "ls -l" | tr -d "\r" | awk '{print $9}')
			fi
			;;
		rclone)
			if [ -z "$BPATH" ]; then
				# $HOST is an rclone REMOTE name from rclone.conf, never an address: nothing to bracket
				_l=$(rclone lsf "$HOST:" 2> /dev/null | cut -d' ' -f1)
			else
				_l=$(rclone lsf "$HOST:$BPATH" 2> /dev/null | cut -d' ' -f1)
			fi
			;;
	esac
	grep -qxF -- "$_n" <<< "$_l"
}

# backup_download_norm NAME: a fetched copy carries the same rights picture as a locally
# written archive. The group may not exist yet (DR box, account created later in the restore).
backup_download_norm() {
	[ -f "$BACKUP/$user/$1" ] || return 0
	chmod 640 "$BACKUP/$user/$1"
	chown hestia "$BACKUP/$user/$1"
	getent group "$user" > /dev/null 2>&1 && chgrp "$user" "$BACKUP/$user/$1"
	return 0
}

# Ubuntu 26.04 confines /usr/bin/tnftp: no dac_override for root and no path outside the home. ftpc runs it as hestia,
# the owner of the archives and of $BACKUP/<user>, and this lets the profile reach $BACKUP: all of it, which hestia may
# write anyway. Real path: AppArmor resolves links. Lazy and idempotent, so a moved BACKUP and a profile that arrives
# later are covered alike; a profile the operator disabled stays disabled. rc 2: the path cannot go into a rule.
ftp_apparmor_allow() {
	local profile=/etc/apparmor.d/tnftp rules=/etc/apparmor.d/local/tnftp dir size=0
	[ -f "$profile" ] || return 0
	[ -e /etc/apparmor.d/disable/tnftp ] && return 0
	dir=$(readlink -f -- "$BACKUP")
	# Quoted into the rule, so nothing AppArmor would read as a glob or a quote.
	[[ $dir =~ ^/[A-Za-z0-9/._-]+$ && $dir != / ]] || return 2
	grep -qxF "\"$dir/**\" rw," "$rules" 2> /dev/null && return 0
	[ -f "$rules" ] && size=$(stat -c %s "$rules")
	printf '# HestiaRE: ftp backups\n"%s/" r,\n"%s/**" rw,\n' "$dir" "$dir" >> "$rules" || return 1
	[ "$(cat /sys/module/apparmor/parameters/enabled 2> /dev/null)" = Y ] || return 0
	# A rule that never reached the kernel must not pass the grep above next time.
	apparmor_parser -r "$profile" > /dev/null 2>&1 && return 0
	truncate -s "$size" "$rules"
	return 1
}

# The error for a failed ftp_apparmor_allow, by its rc.
ftp_apparmor_error() {
	if [ "$1" = 2 ]; then
		echo "backup folder $BACKUP cannot go into an AppArmor rule (only letters, digits, / . _ -), ftp is confined by tnftp"
	else
		echo "AppArmor profile tnftp could not be opened for $BACKUP (/etc/apparmor.d/local/tnftp, apparmor_parser -r)"
	fi
}

# /usr/bin/ftp exits 0 even when it cannot connect, so failure is read from the output.
# Host and port are separate arguments, so a v6 goes in BARE: with brackets the client looks up "[:".
# restic composes nothing from $HOST: its repository string is configured whole.
# As hestia, not root: the client parses what a remote server sends.
ftpc() {
	runuser -u hestia -- /usr/bin/ftp -np $HOST $PORT << EOF
    quote USER $USERNAME
    quote PASS $PASSWORD
    binary
    $1
    $2
    $3
    quit
EOF
}

ftp_backup() {
	if [ ! -e "$HESTIA/conf/ftp.backup.conf" ]; then
		error="ftp.backup.conf doesn't exist"
		echo "$error" | $SENDMAIL -s "$subj" $email "yes"
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$E_NOTEXIST"
		return "$E_NOTEXIST"
	fi

	source_conf "$HESTIA/conf/ftp.backup.conf"

	if [ -z "$(grep 'PORT=' $HESTIA/conf/ftp.backup.conf)" ]; then
		PORT='21'
	fi

	if [ -z "$HOST" ] || [ -z "$USERNAME" ] || [ -z "$PASSWORD" ]; then
		error="Can't parse ftp backup configuration"
		echo "$error" | $SENDMAIL -s "$subj" $email "yes"
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$E_PARSING"
		return "$E_PARSING"
	fi

	echo -e "$(date "+%F %T") Remote: ftp://$HOST$BPATH/$user.$backup_new_date.tar"

	ftp_apparmor_allow
	aa_rc=$?
	if [ "$aa_rc" != 0 ]; then
		error="Error: $(ftp_apparmor_error "$aa_rc")"
		echo "$error" | $SENDMAIL -s "$subj" $email $notify
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$E_FTP"
		return "$E_FTP"
	fi

	fconn=$(ftpc)
	ferror=$(echo $fconn | grep -i -e failed -e error -e "Can't" -e "not conn")
	if [ -n "$ferror" ]; then
		error="Error: can't login to ftp ftp://$USERNAME@$HOST"
		echo "$error" | $SENDMAIL -s "$subj" $email $notify
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$E_CONNECT"
		return "$E_CONNECT"
	fi

	if [ -z $BPATH ]; then
		ftmpdir="vst.bK76A9SUkt"
	else
		ftpc "mkdir $BPATH" > /dev/null 2>&1
		ftmpdir="$BPATH/vst.bK76A9SUkt"
	fi
	ftpc "mkdir $ftmpdir" "rm $ftmpdir"
	ftp_result=$(ftpc "mkdir $ftmpdir" "rm $ftmpdir" | grep -v Trying)
	if [ -n "$ftp_result" ]; then
		error="Can't create ftp backup folder ftp://$HOST$BPATH"
		echo "$error" | $SENDMAIL -s "$subj" $email $notify
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$E_FTP"
		return "$E_FTP"
	fi

	# tr -d CR: expect runs in a pty, every line ends CRLF and tar$ never matches.
	if [ -z $BPATH ]; then
		backup_list=$(ftpc "ls" | tr -d "\r" | awk '{print $9}' | grep -E "^${user//./\\.}\.[0-9]{4}-.+\.tar$" | sort)
	else
		backup_list=$(ftpc "cd $BPATH" "ls" | tr -d "\r" | awk '{print $9}' | grep -E "^${user//./\\.}\.[0-9]{4}-.+\.tar$" | sort)
	fi
	backup_list=$(backup_drop_exempt "$USER_DATA/backup.conf" <<< "$backup_list")
	backups_count=$(grep -c . <<< "$backup_list")
	target_keep=$(backup_rotation_keep "$(backup_target_keep ftp)" "$USER_DATA/backup.conf")
	if [ "$backups_count" -ge "$target_keep" ]; then
		for backup in $(echo "$backup_list" \
			| backup_set_removals "$USER_DATA/backup.conf" "$target_keep" "$diff_base"); do
			backup_date=$(echo $backup | sed -e "s/$user.//" -e "s/.tar$//")
			echo -e "$(date "+%F %T") Rotated ftp backup: $backup_date" \
				| tee -a $BACKUP/$user/$user.log
			if [ -z $BPATH ]; then
				ftpc "delete $backup"
			else
				ftpc "cd $BPATH" "delete $backup"
			fi
		done
	fi

	# A diff without its base on THIS target is unrestorable there: a target enabled after the
	# base run never received it. The listing is already fetched; ship the base first.
	if [ -n "$diff_base" ] && ! grep -qxF -- "$diff_base" <<< "$backup_list" \
		&& ! backup_archive_path "$user" "$diff_base"; then
		# Not fatal: the restore chain fetches the base from whichever place still has it. But
		# said out loud: this target alone cannot restore the diff it is about to receive.
		echo "$(date "+%F %T") Warning: base $diff_base is not local and not on the ftp target - a restore needs another source for it" \
			| tee -a $BACKUP/$user/$user.log
	fi
	if [ -n "$diff_base" ] && backup_archive_path "$user" "$diff_base" && ! grep -qxF -- "$diff_base" <<< "$backup_list"; then
		echo "$(date "+%F %T") Uploading base $diff_base missing on ftp target" | tee -a $BACKUP/$user/$user.log
		cd "${BACKUP_ARCHIVE%/*}"
		if [ -z $BPATH ]; then
			ftpc "put $diff_base"
		else
			ftpc "cd $BPATH" "put $diff_base"
		fi
		if ! remote_file_present ftp "$diff_base"; then
			error="base $diff_base did not arrive on the ftp target - every diff there would be unrestorable"
			echo "$error" | $SENDMAIL -s "$subj" $email $notify
			echo "$error"
			errorcode="$E_FTP"
			return "$E_FTP"
		fi
	fi

	if [ "$localbackup" = 'yes' ]; then
		cd $BACKUP/$user
		if [ -z $BPATH ]; then
			ftpc "put $user.$backup_new_date.tar"
		else
			ftpc "cd $BPATH" "put $user.$backup_new_date.tar"
		fi
	else
		cd $tmpdir
		tar -cf $BACKUP/$user/$user.$backup_new_date.tar .
		cd $BACKUP/$user/
		if [ -z $BPATH ]; then
			ftpc "put $user.$backup_new_date.tar"
		else
			ftpc "cd $BPATH" "put $user.$backup_new_date.tar"
		fi
		rm -f $user.$backup_new_date.tar
	fi
	if ! remote_file_present ftp "$user.$backup_new_date.tar"; then
		error="$user.$backup_new_date.tar did not arrive on the ftp target"
		echo "$error" | $SENDMAIL -s "$subj" $email $notify
		echo "$error"
		errorcode="$E_FTP"
		return "$E_FTP"
	fi
}

ftp_download() {
	source_conf "$HESTIA/conf/ftp.backup.conf"
	if [ -z "$PORT" ]; then
		PORT='21'
	fi
	backup_user_dir "$user"
	ftp_apparmor_allow || echo "Error: $(ftp_apparmor_error $?)"
	cd $BACKUP/$user
	if [ -z $BPATH ]; then
		ftpc "get $1"
	else
		ftpc "cd $BPATH" "get $1"
	fi
	backup_download_norm "$1"
}

ftp_delete() {
	source_conf "$HESTIA/conf/ftp.backup.conf"
	if [ -z "$PORT" ]; then
		PORT='21'
	fi
	if [ -z $BPATH ]; then
		ftpc "delete $1"
	else
		ftpc "cd $BPATH" "delete $1"
	fi
}

# restic_exclude_entry BASE ENTRY web|mail: domain[:part...] as paths under BASE, read the way h-backup-user reads it.
# web: each part is a path in the domain, mail: each part is an account, and a star in one means every account. A
# domain * stands for every domain in both, as in the archive.
restic_exclude_entry() {
	local _base="$1" _d="${2%%:*}" _p
	local -a _parts
	if [ "$_d" = "$2" ]; then
		echo "$_base/$2"
		return 0
	fi
	IFS=':' read -r -a _parts <<< "${2#*:}"
	for _p in "${_parts[@]}"; do
		[ -n "$_p" ] || continue
		if [ "$3" = mail ] && [[ "$_p" == *'*'* ]]; then
			echo "$_base/$_d/*"
			return 0
		fi
		echo "$_base/$_d/$_p"
	done
}

# Path-producing exclusions only: DB and CRON exclude objects, not paths. The stage is never
# excluded, whatever the customer writes into the list.
restic_excludes() {
	local _u="$1" _f="$CONF_DIR/users/$1/backup-excludes.conf" _e _list=()
	[ -f "$_f" ] || return 0
	# All five keys local: the file sets them globally, and the caller's subshell is not our guard.
	local WEB='' MAIL='' DB='' CRON='' USER=''
	# shellcheck disable=SC1090
	source "$_f" 2> /dev/null
	# read -a, never an unquoted expansion: a '*' inside the list would glob against the cwd.
	case "$WEB" in
		'*') echo "$HOMEDIR/$_u/web" ;;
		?*)
			IFS=',' read -r -a _list <<< "$WEB"
			for _e in "${_list[@]}"; do
				[ -n "$_e" ] && restic_exclude_entry "$HOMEDIR/$_u/web" "$_e" web
			done
			;;
	esac
	case "$MAIL" in
		'*') echo "$HOMEDIR/$_u/mail" ;;
		?*)
			IFS=',' read -r -a _list <<< "$MAIL"
			for _e in "${_list[@]}"; do
				[ -n "$_e" ] && restic_exclude_entry "$HOMEDIR/$_u/mail" "$_e" mail
			done
			;;
	esac
	case "$USER" in
		'*')
			for _e in "$HOMEDIR/$_u"/* "$HOMEDIR/$_u"/.[!.]*; do
				[ -e "$_e" ] || continue
				case "${_e##*/}" in web | mail) continue ;; esac
				echo "$_e"
			done
			;;
		?*)
			IFS=',' read -r -a _list <<< "$USER"
			for _e in "${_list[@]}"; do
				[ -n "$_e" ] || continue
				echo "$HOMEDIR/$_u/$_e"
			done
			;;
	esac
	return 0
}

# What the dumps really weigh, measured with the command that writes them: a probe with its own
# command line drifts. Bytes; a failed dump returns 1 and no number.
restic_dump_size_measured() {
	local _u="$1" _line _db _type _sum=0 _bytes _rc _scratch _pack=(cat)
	local database TYPE HOST USER PASSWORD PORT mycnf host_str
	[ -f "$CONF_DIR/users/$_u/db.conf" ] || {
		echo 0
		return 0
	}
	restic_stage_gzip "$_u" && _pack=(gzip --rsyncable -n)
	_scratch=$(mktemp -d) || return 1
	while read -r _line; do
		_db=$(sed -n "s/.*DB='\([^']*\)'.*/\1/p" <<< "$_line")
		_type=$(sed -n "s/.*TYPE='\([^']*\)'.*/\1/p" <<< "$_line")
		[ -n "$_db" ] || continue
		database="$_db"
		TYPE="$_type"
		HOST=$(sed -n "s/.*HOST='\([^']*\)'.*/\1/p" <<< "$_line")
		# The dump's own exit code, never wc's: a failed dump measures zero bytes and would wave through the
		# check it feeds. The subshell also contains the helpers' rm -rf and their exit.
		_bytes=$(
			tmpdir="$_scratch"
			notify='no'
			case "$_type" in
				mysql)
					mysql_connect "$HOST"
					mysql_dump /dev/stdout "$_db" | "${_pack[@]}" | wc -c
					exit "${PIPESTATUS[0]}"
					;;
				pgsql)
					psql_connect "$HOST"
					psql_dump /dev/stdout "$_db" | "${_pack[@]}" | wc -c
					exit "${PIPESTATUS[0]}"
					;;
				*) exit 1 ;;
			esac
		)
		_rc=$?
		case "$_rc:$_bytes" in
			0:*[0-9]) _sum=$((_sum + _bytes)) ;;
			*)
				rm -rf "$_scratch"
				return 1
				;;
		esac
	done < "$CONF_DIR/users/$_u/db.conf"
	rm -rf "$_scratch"
	echo "$_sum"
}

# The home tree the backup walks, excludes taken from restic_excludes so the two cannot disagree.
# Bytes; 1 and no number if du cannot read it.
restic_home_size_measured() {
	local _u="$1" _x _ex=() _out
	while read -r _x; do
		[ -n "$_x" ] && _ex+=(--exclude="$_x")
	done < <(restic_excludes "$_u")
	_out=$(nice -n 19 du -sb "${_ex[@]}" "$HOMEDIR/$_u" 2> /dev/null | cut -f1)
	case "$_out" in '' | *[!0-9]*) return 1 ;; esac
	echo "$_out"
}

# Booked per FILESYSTEM, by device number rather than path text: two paths on one device add up.
# Does NOT cover what a repeat snapshot adds to an existing repository, only a backup knows that.
space_budget_refused() {
	local _spec _path _need _dev _free _total _reserve _first _df
	declare -A _by_dev=()
	declare -A _paths=()
	for _spec in "$@"; do
		_path="${_spec%:*}"
		_need="${_spec##*:}"
		# Every argument must mean something. A path that should be there and is not used to be
		# skipped in silence, which dropped its whole demand and let the barrier say yes.
		case "$_need" in '' | *[!0-9]*) return 2 ;; esac
		[ -d "$_path" ] || return 2
		[ "$_need" -gt 0 ] || continue
		_dev=$(stat -c %d "$_path" 2> /dev/null) || return 2
		_by_dev[$_dev]=$((${_by_dev[$_dev]:-0} + _need))
		_paths[$_dev]="${_paths[$_dev]:+${_paths[$_dev]} and }$_path"
	done
	for _dev in "${!_by_dev[@]}"; do
		_first=${_paths[$_dev]%% and *}
		# One df, one moment: two calls gave the two numbers of the comparison different ages.
		_df=$(df -PB1 "$_first" 2> /dev/null) || return 2
		read -r _total _free <<< "$(awk 'END {print $2, $4}' <<< "$_df")"
		case "$_total" in '' | *[!0-9]*) return 2 ;; esac
		case "$_free" in '' | *[!0-9]*) return 2 ;; esac
		_reserve=$((_total / 20))
		if [ "$((${_by_dev[$_dev]} + _reserve))" -gt "$_free" ]; then
			echo "${_paths[$_dev]} needs $((${_by_dev[$_dev]} / 1048576)) MB plus a" \
				"$((_reserve / 1048576)) MB reserve, $((_free / 1048576)) MB free"
			return 1
		fi
	done
	return 0
}

# The package that belongs to a snapshot: over the tag the snapshot carries, and if that is gone,
# over the snapshot id the packages name: the same two directions as the pairing guard.
restic_pkg_for_snapshot() {
	local _u="$1" _s="$2" _key="$CONF_DIR/users/$1/restic.conf" _repo _json _sid _stamp _pkg
	_repo=$(restic_repo_base) || return 1
	_json=$(restic --repo "$_repo$_u" --password-file "$_key" --json snapshots "$_s" 2> /dev/null) || return 1
	_sid=$(grep -o '"short_id":"[^"]*"' <<< "$_json" | head -1 | cut -d'"' -f4)
	[ -n "$_sid" ] || return 1
	_stamp=$(grep -o "\"meta:$_u\.[^\"]*\"" <<< "$_json" | head -1 | tr -d '"')
	if [ -n "$_stamp" ] && [ -f "$BACKUP/$_u/${_stamp#meta:}.meta.tgz" ]; then
		echo "$BACKUP/$_u/${_stamp#meta:}.meta.tgz"
		return 0
	fi
	for _pkg in "$BACKUP/$_u/$_u".*.meta.tgz; do
		[ -f "$_pkg" ] || continue
		[ "$(tar -xzOf "$_pkg" ./restic.meta 2> /dev/null | sed -n "s/^SNAPSHOT='\([^']*\)'.*/\1/p")" = "$_sid" ] || continue
		echo "$_pkg"
		return 0
	done
	return 1
}

# One reader and one unpacker for the package. --no-wildcards: member names carry record values, and
# a name holding a glob would pull foreign objects out.
restic_meta_cat() { tar --no-wildcards -xzOf "$1" "./$2" 2> /dev/null; }
restic_meta_unpack() {
	local _pkg="$1" _dest="$2"
	shift 2
	mkdir -p "$_dest" || return 1
	tar --no-wildcards -xzf "$_pkg" -C "$_dest" "$@" 2> /dev/null
}

# Derived, never an argument: the stager removes both as root.
# One stage per run, root's 700, removed when the run ends: meta/ becomes the package, dumps/ the snapshot's second path.
# Outside the home, where the customer could swap a directory before restic reads it, for a dump the restore imports
# with the admin account.
restic_stage_dir() { echo "${BACKUP_TEMP:-$BACKUP}/restic-stage.$1"; }
restic_meta_dir() { echo "$(restic_stage_dir "$1")/meta"; }
restic_dump_dir() { echo "$(restic_stage_dir "$1")/dumps"; }
# restic_stage_gzip USER: the package's BACKUPS_STAGE. Raw dumps deduplicate best; gzip --rsyncable buys stage space
# with a faster growing repository. Anything but gzip is raw.
restic_stage_gzip() {
	[ "$(sed -n "s/^.*BACKUPS_STAGE='\([^']*\)'.*/\1/p" "$CONF_DIR/users/$1/user.conf" 2> /dev/null | head -1)" = 'gzip' ]
}

# restic_snapshot_dump_dir USER SNAPSHOT: where SNAPSHOT keeps the dumps, the path beside the home that root named, so a
# changed BACKUP_TEMP does not lose them.
restic_snapshot_dump_dir() {
	local json p
	json=$(restic --repo "$REPO$1" --password-file "$CONF_DIR/users/$1/restic.conf" --json snapshots "$2" 2> /dev/null) \
		|| return 1
	p=$(jq -r --arg h "$HOMEDIR/$1" '.[0].paths[]? | select(. != $h)' <<< "$json" | head -1)
	[ -n "$p" ] && echo "$p"
}

# restic_restore_home USER SNAPSHOT REL [--exclude PATH]...: /home/USER/REL from SNAPSHOT, REL empty for the whole home.
# restic writes as root into a stage beside the homes, where the customer swaps nothing; the customer then hardlinks it
# into place, so nothing is stored twice. A copy only where a link is refused. ~/.companion is the companion's: root
# merges it from inside, where the customer has no write bit. The stage takes the home's project id: ext4 refuses a link
# across two. The stage carries the customer's name, so their next restore clears what an abort left behind.
restic_restore_home() {
	local user=$1 snapshot=$2 rel=$3 stage src dest p part pid flags rc=0
	local -a opts=() parts=() above=()
	shift 3
	if [ -n "$rel" ]; then
		opts=(--include "/home/$user/$rel")
	else
		opts=("$@")
		# The dump stage is the snapshot's second path, and only the database restore reads it.
		p=$(restic_snapshot_dump_dir "$user" "$snapshot") && opts+=(--exclude "$p")
	fi
	# Six characters without a dot: user a never matches the stage of user a.b.
	for p in "$HOMEDIR/.hestia-restore.$user".??????; do
		[ -e "$p" ] || continue
		rm -rf -- "$p"
	done
	stage=$(mktemp -d "$HOMEDIR/.hestia-restore.$user.XXXXXX") || return "$E_NOTEXIST"
	restic --repo "$REPO$user" --password-file "$USER_DATA/restic.conf" restore "$snapshot" "${opts[@]}" \
		--target "$stage" || rc=$E_NOTEXIST

	# A link on the way in the snapshot would take root's chown out of the stage; the restored path itself may be one.
	IFS=/ read -ra parts <<< "home/$user${rel:+/$rel}"
	p=$stage
	for part in "${parts[@]}"; do
		[ "$rc" -eq 0 ] || break
		[ -n "$part" ] || continue
		above+=("$p")
		p="$p/$part"
		if [ ! -e "$p" ] && [ ! -L "$p" ]; then
			echo "Error: /home/$user/$rel is not in snapshot $snapshot" >&2
			rc=$E_NOTEXIST
		elif [ -L "$p" ] && [ "$p" != "$stage/home/$user${rel:+/$rel}" ]; then
			echo "Error: ${p#"$stage"} is a link in snapshot $snapshot, not restored" >&2
			rc=$E_FORBIDEN
		fi
	done
	src=$p
	dest="$HOMEDIR/$user${rel:+/$rel}"

	if [ "$rc" -eq 0 ]; then
		if [ -z "$rel" ] && [ -d "$src/.companion" ] && [ ! -L "$src/.companion" ]; then
			mv -- "$src/.companion" "$stage/companion"
		fi
		chown -R -h "$user:$user" -- "$src"
		read -r pid flags _ < <(lsattr -pd "$HOMEDIR/$user" 2> /dev/null)
		if [[ "$flags" == *P* ]]; then
			find "$stage" -mindepth 1 -type d -exec chattr -p "$pid" +P {} + 2> /dev/null
			find "$stage" -mindepth 1 ! -type d -exec chattr -p "$pid" {} + 2> /dev/null
		fi
		# The customer's group only: /home is listable, and the snapshot's modes let others read below.
		for p in "${above[@]}"; do
			chown -h "root:$(id -g "$user")" "$p" && chmod 710 "$p"
		done
		if [ -d "$src" ] && [ ! -L "$src" ]; then
			(cd / && user_exec mkdir -p -- "$dest") || rc=$E_FORBIDEN
			src="$src/." dest="$dest/"
		else
			(cd / && user_exec mkdir -p -- "${dest%/*}") || rc=$E_FORBIDEN
		fi
	fi
	if [ "$rc" -eq 0 ]; then
		(cd / && user_exec cp -al --remove-destination -- "$src" "$dest" 2> /dev/null) \
			|| (cd / && user_exec cp -a --remove-destination -- "$src" "$dest") || rc=$E_FORBIDEN
	fi
	# Not covered: the companion keeps running, so a container can swap an entry below. Stop it first once a box runs
	# docker and restic together; the author left it out, a docker restart carries its own risk.
	if [ "$rc" -eq 0 ] && [ -d "$stage/companion" ]; then
		if [ ! -e "$HOMEDIR/$user/.companion" ] && [ ! -L "$HOMEDIR/$user/.companion" ]; then
			home_dir_own "$user" .companion root:root 0700 || rc=$E_FORBIDEN
		fi
		if [ "$rc" -eq 0 ]; then
			home_run "$user" .companion -- cp -al --remove-destination -- "$stage/companion/." . 2> /dev/null \
				|| home_run "$user" .companion -- cp -a --remove-destination -- "$stage/companion/." . || rc=$E_FORBIDEN
		fi
	fi
	rm -rf -- "$stage"
	return "$rc"
}

# The rc fallback belongs at the END: eof also arrives after the regular exit.
sftpc() {
	# sftp reads host:path, so a v6 needs brackets, ESCAPED: the script below is Tcl and a
	# bare [ starts a command substitution. Not url_host: this quoting is expect's, not a URL's.
	local sftp_host="$HOST"
	case "$HOST" in
		*:*) sftp_host="\\[$HOST\\]" ;;
	esac
	if [ "$PRIVATEKEY" != "yes" ]; then
		expect -f "-" "$@" << EOF
            set timeout 60
            set count 0
            spawn /usr/bin/sftp -o StrictHostKeyChecking=no \
                -o Port=$PORT $USERNAME@$sftp_host
            expect {
                -nocase "password:" {
                    send "$PASSWORD\r"
                    exp_continue
                }

                -re "Password for (.*)@(.*)" {
                    send "$PASSWORD\r"
                    exp_continue
                }

                -re "Couldn't|(.*)disconnect|(.*)stalled|(.*)not found" {
                    set count \$argc
                    set output "Disconnected."
                    set rc $E_FTP
                    exp_continue
                }

                -re ".*denied.*(publickey|password)." {
                    set output "Permission denied, wrong publickey or password."
                    set rc $E_CONNECT
                }

                -re "\[0-9]*%" {
                    exp_continue
                }

                "sftp>" {
                    if {\$count < \$argc} {
                        set arg [lindex \$argv \$count]
                        send "\$arg\r"
                        incr count
                    } else {
                        send "exit\r"
                        set output "Disconnected."
                        if {[info exists rc] != 1} {
                            set rc $OK
                        }
                    }
                    exp_continue
                }

                timeout {
                    set output "Connection timeout."
                    set rc $E_CONNECT
                }
            }

            if {[info exists rc] != 1} {
                set output "Connection to $HOST failed."
                set rc $E_CONNECT
            }
            if {[info exists output] == 1} {
                puts "\$output"
            }

        exit \$rc
EOF
	else

		expect -f "-" "$@" << EOF
            set timeout 60
            set count 0
            spawn /usr/bin/sftp -o StrictHostKeyChecking=no \
                -o Port=$PORT -i $PASSWORD $USERNAME@$sftp_host
            expect {
                -nocase "password:" {
                    send "$PASSWORD\r"
                    exp_continue
                }

                -re "Couldn't|(.*)disconnect|(.*)stalled|(.*)not found" {
                    set count \$argc
                    set output "Disconnected."
                    set rc $E_FTP
                    exp_continue
                }

                -re ".*denied.*(publickey|password)." {
                    set output "Permission denied, wrong publickey or password."
                    set rc $E_CONNECT
                }

                -re "\[0-9]*%" {
                    exp_continue
                }

                "sftp>" {
                    if {\$count < \$argc} {
                        set arg [lindex \$argv \$count]
                        send "\$arg\r"
                        incr count
                    } else {
                        send "exit\r"
                        set output "Disconnected."
                        if {[info exists rc] != 1} {
                            set rc $OK
                        }
                    }
                    exp_continue
                }

                timeout {
                    set output "Connection timeout."
                    set rc $E_CONNECT
                }
            }

            if {[info exists rc] != 1} {
                set output "Connection to $HOST failed."
                set rc $E_CONNECT
            }
            if {[info exists output] == 1} {
                puts "\$output"
            }

        exit \$rc
EOF

	fi
}

sftp_download() {
	source_conf "$HESTIA/conf/sftp.backup.conf"
	if [ -z "$PORT" ]; then
		PORT='22'
	fi
	backup_user_dir "$user"
	cd $BACKUP/$user
	if [ -z $BPATH ]; then
		sftpc "get $1" > /dev/null 2>&1
	else
		sftpc "cd $BPATH" "get $1" > /dev/null 2>&1
	fi
	backup_download_norm "$1"
}

sftp_delete() {
	source_conf "$HESTIA/conf/sftp.backup.conf"
	if [ -z "$PORT" ]; then
		PORT='22'
	fi
	if [ -z "$BPATH" ]; then
		sftpc "rm $1" > /dev/null 2>&1
	else
		sftpc "cd $BPATH" "rm $1" > /dev/null 2>&1
	fi

}

sftp_backup() {
	if [ ! -e "$HESTIA/conf/sftp.backup.conf" ]; then
		error="Can't open sftp.backup.conf"
		echo "$error" | $SENDMAIL -s "$subj" $email "yes"
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$E_NOTEXIST"
		return "$E_NOTEXIST"
	fi

	source_conf "$HESTIA/conf/sftp.backup.conf"

	if [ -z "$(grep 'PORT=' $HESTIA/conf/sftp.backup.conf)" ]; then
		PORT='22'
	fi

	if [ -z "$HOST" ] || [ -z "$USERNAME" ] || [ -z "$PASSWORD" ]; then
		error="Can't parse sftp backup configuration"
		echo "$error" | $SENDMAIL -s "$subj" $email "yes"
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$E_PARSING"
		return "$E_PARSING"
	fi

	echo -e "$(date "+%F %T") Remote: sftp://$HOST/$BPATH/$user.$backup_new_date.tar" \
		| tee -a $BACKUP/$user/$user.log

	if [ -z $BPATH ]; then
		sftmpdir="vst.bK76A9SUkt"
	else
		sftmpdir="$BPATH/vst.bK76A9SUkt"
	fi
	sftpc "mkdir $BPATH" > /dev/null 2>&1
	sftpc "mkdir $sftmpdir" "rmdir $sftmpdir" > /dev/null 2>&1
	rc=$?
	if [[ "$rc" != 0 ]]; then
		case $rc in
			$E_CONNECT) error="Can't login to sftp host $HOST" ;;
			$E_FTP) error="Can't create temp folder on sftp $HOST" ;;
			*) error="sftp to $HOST failed with code $rc" ;;
		esac
		echo "$error" | $SENDMAIL -s "$subj" $email "yes"
		queue_drop_job "$CONF_DIR/queue/backup.pipe"
		echo "$error"
		errorcode="$rc"
		return "$rc"
	fi

	if [ -z $BPATH ]; then
		backup_list=$(sftpc "ls -l" | tr -d "\r" | awk '{print $9}' | grep -E "^${user//./\\.}\.[0-9]{4}-.+\.tar$" | sort)
	else
		backup_list=$(sftpc "cd $BPATH" "ls -l" | tr -d "\r" | awk '{print $9}' | grep -E "^${user//./\\.}\.[0-9]{4}-.+\.tar$" | sort)
	fi
	backup_list=$(backup_drop_exempt "$USER_DATA/backup.conf" <<< "$backup_list")
	backups_count=$(grep -c . <<< "$backup_list")
	target_keep=$(backup_rotation_keep "$(backup_target_keep sftp)" "$USER_DATA/backup.conf")
	if [ "$backups_count" -ge "$target_keep" ]; then
		for backup in $(echo "$backup_list" \
			| backup_set_removals "$USER_DATA/backup.conf" "$target_keep" "$diff_base"); do
			backup_date=$(echo $backup | sed -e "s/$user.//" -e "s/.tar.*$//")
			echo -e "$(date "+%F %T") Rotated sftp backup: $backup_date" \
				| tee -a $BACKUP/$user/$user.log
			if [ -z $BPATH ]; then
				sftpc "rm $backup" > /dev/null 2>&1
			else
				sftpc "cd $BPATH" "rm $backup" > /dev/null 2>&1
			fi
		done
	fi

	# Same edge as on ftp: a base absent on this target makes every diff there unrestorable.
	if [ -n "$diff_base" ] && ! grep -qxF -- "$diff_base" <<< "$backup_list" \
		&& ! backup_archive_path "$user" "$diff_base"; then
		echo "$(date "+%F %T") Warning: base $diff_base is not local and not on the sftp target - a restore needs another source for it" \
			| tee -a $BACKUP/$user/$user.log
	fi
	if [ -n "$diff_base" ] && backup_archive_path "$user" "$diff_base" && ! grep -qxF -- "$diff_base" <<< "$backup_list"; then
		echo "$(date "+%F %T") Uploading base $diff_base missing on sftp target" | tee -a $BACKUP/$user/$user.log
		cd "${BACKUP_ARCHIVE%/*}"
		if [ -z $BPATH ]; then
			sftpc "put $diff_base" "chmod 0600 $diff_base" > /dev/null 2>&1
		else
			sftpc "cd $BPATH" "put $diff_base" "chmod 0600 $diff_base" > /dev/null 2>&1
		fi
		if ! remote_file_present sftp "$diff_base"; then
			error="base $diff_base did not arrive on the sftp target - every diff there would be unrestorable"
			echo "$error" | $SENDMAIL -s "$subj" $email $notify
			echo "$error"
			errorcode="$E_FTP"
			return "$E_FTP"
		fi
	fi

	echo "$(date "+%F %T") Uploading $user.$backup_new_date.tar" | tee -a $BACKUP/$user/$user.log
	if [ "$localbackup" = 'yes' ]; then
		cd $BACKUP/$user
		if [ -z $BPATH ]; then
			sftpc "put $user.$backup_new_date.tar" "chmod 0600 $user.$backup_new_date.tar" > /dev/null 2>&1
		else
			sftpc "cd $BPATH" "put $user.$backup_new_date.tar" "chmod 0600 $user.$backup_new_date.tar" > /dev/null 2>&1
		fi
	else
		cd $tmpdir
		tar -cf $BACKUP/$user/$user.$backup_new_date.tar .
		cd $BACKUP/$user/
		if [ -z $BPATH ]; then
			sftpc "put $user.$backup_new_date.tar" "chmod 0600 $user.$backup_new_date.tar" > /dev/null 2>&1
		else
			sftpc "cd $BPATH" "put $user.$backup_new_date.tar" "chmod 0600 $user.$backup_new_date.tar" > /dev/null 2>&1
		fi
		rm -f $user.$backup_new_date.tar
	fi
	if ! remote_file_present sftp "$user.$backup_new_date.tar"; then
		error="$user.$backup_new_date.tar did not arrive on the sftp target"
		echo "$error" | $SENDMAIL -s "$subj" $email $notify
		echo "$error"
		errorcode="$E_FTP"
		return "$E_FTP"
	fi
}

rclone_backup() {
	source_conf "$HESTIA/conf/rclone.backup.conf"
	echo -e "$(date "+%F %T") Upload With Rclone to $HOST: $user.$backup_new_date.tar"
	if [ "$localbackup" != 'yes' ]; then
		cd $tmpdir
		tar -cf $BACKUP/$user/$user.$backup_new_date.tar .
	fi
	cd $BACKUP/$user/

	if [ -z "$BPATH" ]; then
		# Same edge as on ftp/sftp; rclone lists only after the upload, so ask once beforehand.
		# One listing, one truth: the same answer drives the warning and the upload branch.
		if [ -n "$diff_base" ] \
			&& ! rclone lsf $HOST: 2> /dev/null | cut -d' ' -f1 | grep -qxF -- "$diff_base"; then
			if ! backup_archive_path "$user" "$diff_base"; then
				echo "$(date "+%F %T") Warning: base $diff_base is not local and not on the rclone target - a restore needs another source for it" \
					| tee -a $BACKUP/$user/$user.log
			else
				echo "$(date "+%F %T") Uploading base $diff_base missing on rclone target" | tee -a $BACKUP/$user/$user.log
				if ! rclone copy -v "$BACKUP_ARCHIVE" $HOST:; then
					error="base $diff_base did not arrive on the rclone target - every diff there would be unrestorable"
					echo "$error" | $SENDMAIL -s "$subj" $email $notify
					echo "$error"
					errorcode="$E_CONNECT"
					return "$E_CONNECT"
				fi
			fi
		fi
		# $HOST plain: $backup here is an earlier rotation's loop variable. Return, not check_result: that
		# would exit before the record is written.
		if ! rclone copy -v $user.$backup_new_date.tar $HOST:; then
			error="$user.$backup_new_date.tar did not arrive on the rclone target"
			echo "$error" | $SENDMAIL -s "$subj" $email $notify
			echo "$error"
			errorcode="$E_CONNECT"
			return "$E_CONNECT"
		fi

		# Only include *.tar files
		backup_list=$(rclone lsf $HOST: | cut -d' ' -f1 | grep -E "^${user//./\\.}\.[0-9]{4}-.+\.tar$" | sort)
		backup_list=$(backup_drop_exempt "$USER_DATA/backup.conf" <<< "$backup_list")
		backups_count=$(grep -c . <<< "$backup_list")
		target_keep=$(backup_rotation_keep "$(backup_target_keep rclone)" "$USER_DATA/backup.conf")
		if [ "$backups_count" -ge "$target_keep" ]; then
			for backup in $(echo "$backup_list" \
				| backup_set_removals "$USER_DATA/backup.conf" "$target_keep" "$diff_base"); do
				echo "Delete file: $backup"
				rclone deletefile $HOST:/$backup
			done
		fi
	else
		# One listing, one truth: the same answer drives the warning and the upload branch.
		if [ -n "$diff_base" ] \
			&& ! rclone lsf $HOST:$BPATH 2> /dev/null | cut -d' ' -f1 | grep -qxF -- "$diff_base"; then
			if ! backup_archive_path "$user" "$diff_base"; then
				echo "$(date "+%F %T") Warning: base $diff_base is not local and not on the rclone target - a restore needs another source for it" \
					| tee -a $BACKUP/$user/$user.log
			else
				echo "$(date "+%F %T") Uploading base $diff_base missing on rclone target" | tee -a $BACKUP/$user/$user.log
				if ! rclone copy -v "$BACKUP_ARCHIVE" $HOST:$BPATH; then
					error="base $diff_base did not arrive on the rclone target - every diff there would be unrestorable"
					echo "$error" | $SENDMAIL -s "$subj" $email $notify
					echo "$error"
					errorcode="$E_CONNECT"
					return "$E_CONNECT"
				fi
			fi
		fi
		if ! rclone copy -v $user.$backup_new_date.tar $HOST:$BPATH; then
			error="$user.$backup_new_date.tar did not arrive on the rclone target"
			echo "$error" | $SENDMAIL -s "$subj" $email $notify
			echo "$error"
			errorcode="$E_CONNECT"
			return "$E_CONNECT"
		fi

		# Only include *.tar files
		backup_list=$(rclone lsf $HOST:$BPATH | cut -d' ' -f1 | grep -E "^${user//./\\.}\.[0-9]{4}-.+\.tar$" | sort)
		backup_list=$(backup_drop_exempt "$USER_DATA/backup.conf" <<< "$backup_list")
		backups_count=$(grep -c . <<< "$backup_list")
		target_keep=$(backup_rotation_keep "$(backup_target_keep rclone)" "$USER_DATA/backup.conf")
		if [ "$backups_count" -ge "$target_keep" ]; then
			for backup in $(echo "$backup_list" \
				| backup_set_removals "$USER_DATA/backup.conf" "$target_keep" "$diff_base"); do
				echo "Delete file: $backup"
				rclone deletefile $HOST:$BPATH/$backup
			done
		fi
	fi
	if [ "$localbackup" != 'yes' ]; then
		rm -f $user.$backup_new_date.tar
	fi

}

rclone_delete() {
	source_conf "$HESTIA/conf/rclone.backup.conf"
	if [ -z "$BPATH" ]; then
		rclone deletefile $HOST:/$1
	else
		rclone deletefile $HOST:$BPATH/$1
	fi
}

rclone_download() {

	source_conf "$HESTIA/conf/rclone.backup.conf"
	backup_user_dir "$user"
	cd $BACKUP/$user
	if [ -z "$BPATH" ]; then
		rclone copy -v $HOST:/$1 ./
	else
		rclone copy -v $HOST:$BPATH/$1 ./
	fi
	backup_download_norm "$1"
}

# Content map: one record per entry, five NUL-terminated fields, unordered by design:
#   <path>\0<hash>\0<mode>\0<uid>:<gid>\0<symlink target>\0
# Hash "" = type carries none (dir/symlink/device); "-" = withdrawn or never taken, changed even against itself.
# Paths and metadata come from the member listing, hashes from the tree BEFORE the tar: a race re-ships, never omits.
BACKUP_MAP_ALGO='b3sum'

# tar autodetects zstd but exits non-zero while doing it, so the decompressor is named.
backup_map_taropt() {
	case "$1" in
		*.zst) echo '--zstd' ;;
		*.gz) echo '--gzip' ;;
		*) echo '' ;;
	esac
}

# The start points are mail account names the customer can create, so they reach find through a file: a name
# starting with - is a path there, never an expression. find prints them as given, so the hasher needs -- as well.
backup_map_find() {
	[ $# -gt 0 ] || set -- .
	printf '%s\0' "$@" | find -files0-from - -type f -printf '%p\0%s.%T@\0' 2> /dev/null
}

# backup_map_hash_tree OUTTABLE [PATH...]: <path>\0<hash>\0 off the live tree, batched. Pairing is
# positional, so a vanished file shifts columns; the count check catches it, one retry absorbs it.
backup_map_hash_tree() {
	local _out="$1" _try _paths _hashes
	shift
	_paths=$(mktemp)
	_hashes=$(mktemp)
	for _try in 1 2; do
		# Count runs against the frozen list xargs consumed, never a re-walk: arrival plus
		# expunge would count the same twice with a shifted middle.
		backup_map_find "$@" > "$_out.stat"
		# BEGIN-only; -v keeps awk from re-reading the file in its empty main loop.
		awk -v sf="$_out.stat" 'BEGIN { RS = "\0"; while ((getline p < sf) > 0) { if ((getline s < sf) <= 0) break; printf "%s%c", p, 0 } }' \
			< /dev/null > "$_paths"
		xargs -0 -r "$BACKUP_MAP_ALGO" --no-names -- < "$_paths" 2> "$_hashes.err" > "$_hashes"
		if [ "$(tr -cd '\0' < "$_paths" | wc -c)" -eq "$(grep -c . "$_hashes")" ]; then
			awk -v pf="$_paths" -v hf="$_hashes" 'BEGIN {
				while ((getline h < hf) > 0) { n++; hash[n] = h }
				close(hf)
				RS = "\0"
				while ((getline p < pf) > 0) { i++; printf "%s%c%s%c", p, 0, hash[i], 0 }
			}' < /dev/null > "$_out"
			rm -f "$_paths" "$_hashes" "$_hashes.err"
			return 0
		fi
	done
	# Permanent and transient failures must not read alike: name what the hasher refused.
	sed 's/^/Warning:   /' "$_hashes.err" 2> /dev/null | head -5 >&2
	rm -f "$_paths" "$_hashes" "$_hashes.err" "$_out" "$_out.stat"
	return 1
}

# backup_map_hash_verify OUTTABLE [PATH...]: AFTER the tar: anything whose size or mtime moved gets
# "-". Without it a later revert would read as covered by a base holding the other version.
backup_map_hash_verify() {
	local _out="$1" _now
	shift
	[ -s "$_out" ] || return 0
	[ -s "$_out.stat" ] || return 0
	_now=$(mktemp)
	backup_map_find "$@" > "$_now"
	awk -v tf="$_out.stat" -v nf="$_now" -v of="$_out" 'BEGIN {
		RS = "\0"
		while ((getline p < tf) > 0) { if ((getline s < tf) <= 0) break; then_stat[p] = s }
		close(tf)
		while ((getline p < nf) > 0) { if ((getline s < nf) <= 0) break; now_stat[p] = s }
		close(nf)
		while ((getline p < of) > 0) {
			if ((getline h < of) <= 0) break
			if (then_stat[p] != now_stat[p]) h = "-"
			printf "%s%c%s%c", p, 0, h, 0
		}
	}' < /dev/null > "$_out.checked"
	mv "$_out.checked" "$_out"
	rm -f "$_now" "$_out.stat"
}

# backup_map_member ARCHIVE PREFIX HASHTABLE: one LC_ALL=C listing for paths/types/modes/owners,
# hashes joined by path. Hardlink members join like regular files.
backup_map_member() {
	local _arc="$1" _pre="$2" _tbl="$3" _opt
	[ -f "$_arc" ] || return 0
	_opt=$(backup_map_taropt "$_arc")
	[ -s "$_tbl" ] || _tbl=/dev/null

	# KNOWN LIMIT: the listing is line-based, so a newline in a name leaves a truncated record; only the
	# spill line is detectable. LC_ALL=C pins the hardlink phrase the parser relies on.
	# shellcheck disable=SC2086
	LC_ALL=C tar $_opt -tvf "$_arc" --quoting-style=literal --numeric-owner 2> /dev/null \
		| awk -v pre="$_pre" -v tbl="$_tbl" '
			function octal(p,   i, c, v, r) {
				r = ""
				for (i = 1; i <= 3; i++) {
					v = 0
					c = substr(p, 2 + (i - 1) * 3, 3)
					if (substr(c, 1, 1) == "r") v += 4
					if (substr(c, 2, 1) == "w") v += 2
					if (substr(c, 3, 1) ~ /[xst]/) v += 1
					r = r v
				}
				return "0" r
			}
			BEGIN {
				# Table first, while RS can still be switched back.
				RS = "\0"
				while ((getline p < tbl) > 0) {
					if ((getline h < tbl) > 0) hash[p] = h
					else break
				}
				close(tbl)
				RS = "\n"
			}
			/^[-hdlpbc]/ {
				if (length($1) != 10 || $1 !~ /^[-hdlpbc][rwxsStT-]+$/ || index($2, "/") == 0) { bad++; next }
				typ = substr($0, 1, 1)
				split($2, o, "/")
				# Name = tail after field five (keeps spaces); devices print major,minor as
				# ONE field, so the positions hold for every type.
				n = index($0, $5) + length($5) + 1
				rest = substr($0, n)
				target = ""
				if (typ == "l") {
					i = index(rest, " -> ")
					if (i > 0) { target = substr(rest, i + 4); rest = substr(rest, 1, i - 1) }
				}
				if (typ == "h") {
					i = index(rest, " link to ")
					if (i > 0) rest = substr(rest, 1, i - 1)
				}
				# "-" = withdrawn or never taken, reads as changed forever (see section header).
				h = ""
				if (typ == "-" || typ == "h") { h = hash[rest]; if (h == "") h = "-" }
				# Names EXACTLY as stored ("./" and trailing slash intact): -T matches literally,
				# and the table keys carry the same form. (No apostrophe in this awk block.)
				printf "%s|%s%c%s%c%s%c%s:%s%c%s%c", pre, rest, 0, h, 0, octal($1), 0, o[1], o[2], 0, target, 0
			}
			$0 !~ /^[-dlbcpshD]/ { bad++ }
			END {
				if (bad) printf "Warning: %d unparseable listing line(s) in %s - a record may be truncated or missing\n", bad, pre > "/dev/stderr"
			}'
}

# backup_map_write TMPDIR MAPFILE TBLDIR: the map for everything this archive diffs against: web and mail.
# The other members are always written whole, so they have nothing to compare. Whole names only, on
# purpose: this runs BEFORE backup_diff_build, so no member has been renamed to a diff yet.
backup_map_write() {
	local _tmp="$1" _out="$2" _tbldir="$3" _d _arc _n
	: > "$_out"
	for _d in "$_tmp"/web/*/ "$_tmp"/mail/*/; do
		[ -d "$_d" ] || continue
		_n=$(basename "$_d")
		for _arc in "$_d"domain_data.tar.zst "$_d"domain_data.tar.gz "$_d"accounts.tar.zst "$_d"accounts.tar.gz; do
			[ -f "$_arc" ] || continue
			case "$_d" in
				*/web/*) backup_map_member "$_arc" "web/$_n" "$_tbldir/web.$_n.tbl" ;;
				*/mail/*) backup_map_member "$_arc" "mail/$_n" "$_tbldir/mail.$_n.tbl" ;;
			esac
		done
	done >> "$_out"
	# A member that produced no records is a suspicion, not a success: a tree that could not be read
	# looks exactly like one that is empty. Counted, so the caller can say which.
	backup_map_count "$_out"
}

# backup_map_count MAPFILE: records from the field count (five each). A remainder means every field
# after it is shifted, so such a map counts as unusable (0), not as a smaller number.
backup_map_count() {
	local _f=$((0))
	[ -s "$1" ] || {
		echo 0
		return
	}
	_f=$(tr -cd '\0' < "$1" | wc -c)
	if [ $((_f % 5)) -ne 0 ]; then
		echo "Warning: map $1 holds $_f fields, not a multiple of five - treating it as unreadable" >&2
		echo 0
		return
	fi
	echo $((_f / 5))
}

# backup_map_prune MAPDIR BACKUPCONF: a local map whose archive is gone is dead weight. Derived
# from the records, so a map survives exactly as long as the backup it describes.
backup_map_prune() {
	local _dir="$1" _conf="$2" _f _name
	[ -d "$_dir" ] || return 0
	for _f in "$_dir"/*.map.zst; do
		[ -f "$_f" ] || continue
		_name=$(basename "$_f" .map.zst)
		# Literal and anchored: the name holds dots, and grep would read them as a pattern.
		sed -n "s/^BACKUP='\([^']*\)'.*/\1/p" "$_conf" 2> /dev/null | grep -qxF -- "$_name" || rm -f "$_f"
	done
}

# The map is always the FULL one: a diff without a complete map cannot express a deletion. Members are built
# whole, measured, then rebuilt as diffs: decide after building, never by guessing.
# RS="\0" walking is verified on mawk as well as gawk.
BACKUP_MAP_FIELDS=5

# backup_map_changed BASEMAP CURMAP PREFIX: new or differing in-member paths, NUL-list. Compared
# over the WHOLE record: hash-only would restore the old mode over a chmod.
backup_map_changed() {
	awk -v base="$1" -v pre="$3|" '
		BEGIN { RS = "\0"; ORS = "" }
		{
			i = (FNR - 1) % 5
			if (i == 0) p = $0
			else if (i == 1) h = $0
			else if (i == 2) m = $0
			else if (i == 3) o = $0
			else {
				v = h "\x01" m "\x01" o "\x01" $0
				if (FILENAME == base) { B[p] = v; BH[p] = h; next }
				if (index(p, pre) != 1) next
				inpath = substr(p, length(pre) + 1)
				# "-" is changed even against itself - a twice-raced file must not read as covered.
				if (!(p in B) || B[p] != v || h == "-" || BH[p] == "-") print inpath "\0"
			}
		}' "$1" "$2"
}

# backup_map_keep BASEMAP CURMAP PREFIX SKIPLIST: paths in both maps minus what the diff carries.
# A deleted path is in neither and never written: that IS the deletion.
backup_map_keep() {
	awk -v base="$1" -v pre="$3|" -v skip="$4" '
		BEGIN {
			# Skip list BEFORE RS changes: getline honours RS, at NUL the listing becomes one key.
			if (skip != "") { while ((getline line < skip) > 0) S[line] = 1 }
			RS = "\0"; ORS = ""
		}
		{
			i = (FNR - 1) % 5
			if (i == 0) p = $0
			else if (i > 0 && i < 4) next
			else {
				if (FILENAME == base) { B[p] = 1; next }
				if (!(p in B)) next
				if (index(p, pre) != 1) next
				inpath = substr(p, length(pre) + 1)
				if (inpath in S) next
				print inpath "\0"
			}
		}' "$1" "$2"
}

# backup_base_reachable NAME: a local copy answers it; otherwise a configured target's FRESH listing
# must. Each conf is sourced in a SUBSHELL with the connection keys blanked, so none inherits another's.
backup_base_reachable() {
	local _n="$1" _t
	backup_archive_path "$user" "$_n" && return 0
	for _t in $(echo -e "${BACKUP_SYSTEM//,/\\n}"); do
		case "$_t" in
			ftp | sftp | rclone) ;;
			*) continue ;;
		esac
		[ -f "$HESTIA/conf/$_t.backup.conf" ] || continue
		if (
			HOST='' USERNAME='' PASSWORD='' BPATH='' PORT='' PRIVATEKEY=''
			source_conf "$HESTIA/conf/$_t.backup.conf"
			if [ -z "$PORT" ]; then
				if [ "$_t" = 'ftp' ]; then PORT='21'; else PORT='22'; fi
			fi
			remote_file_present "$_t" "$_n"
		); then
			return 0
		fi
	done
	return 1
}

# backup_diff_base BACKUPCONF MAPDIR: the newest usable base: listed, not adopted or protected, present, local
# map readable. A run that finds none writes a full archive, never a diff against nothing.
backup_diff_base() {
	local _conf="$1" _dir="$2" _name
	[ -f "$_conf" ] || return 1
	local _line
	while read -r _name; do
		[ -n "$_name" ] || continue
		# -F: the name holds dots, grep must not read it as a pattern.
		_line=$(grep -F "BACKUP='$_name'" "$_conf" 2> /dev/null | head -1)
		# A protected archive may be deleted on purpose, which would strand every diff built on it.
		case "$_line" in *"ADOPTED='yes'"* | *"PROTECTED='yes'"*) continue ;; esac
		# Only a FULL archive is a base, no chains.
		case "$_line" in *"MODE='diff'"*) continue ;; esac
		# Map first (a local file test), so the remote listing runs only for a real candidate.
		[ -s "$_dir/$_name.map.zst" ] || continue
		backup_base_reachable "$_name" || continue
		echo "$_name"
		return 0
	done < <(sed -n "s/^BACKUP='\([^']*\)'.*/\1/p" "$_conf" | sort -r)
	return 1
}

# Per-member threshold: a diff that saves less than this is not worth the dependency on a base.
BACKUP_DIFF_MEMBER_PCT=50
# Per run: diff members that would still be this share of their full size make the run a new base instead.
BACKUP_DIFF_RUN_PCT=50
# A base older than this many days starts a new one: a risk limit, every diff of the set depends on that one file.
BACKUP_DIFF_MAX_AGE=14

# backup_diff_base_too_old NAME: rc 0 when the base named by its archive timestamp is past BACKUP_DIFF_MAX_AGE. A name
# that does not parse counts as too old, so the doubt ends in a full run.
backup_diff_base_too_old() {
	local _t
	[[ "$1" =~ \.([0-9]{4}-[0-9]{2}-[0-9]{2})_([0-9]{2})-([0-9]{2})-([0-9]{2})\.tar$ ]] || return 0
	_t=$(LC_ALL=C date -d "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}:${BASH_REMATCH[3]}:${BASH_REMATCH[4]}" +%s 2> /dev/null) \
		|| return 0
	[ $(($(date +%s) - _t)) -gt $((BACKUP_DIFF_MAX_AGE * 86400)) ]
}

# backup_diff_build TMPDIR BASEMAP CURMAP BASE: rebuild what is worth rebuilding, record what each member ended up as.
# Rebuilt FROM the full member, never from the live tree. Candidates first, decided per run, then committed: rc 3 when
# the diff members would not save enough, and then every member is still full and nothing names a base.
backup_diff_build() {
	local _tmp="$1" _bm="$2" _cur="$3" _base="$4"
	local _d _pre _arc _opt _list _work _sz_full _sz_diff _basehits _i
	local _run_full=0 _run_kept=0
	local -a _codec _ps _arcs=() _pres=() _kinds=()
	for _d in "$_tmp"/web/*/ "$_tmp"/mail/*/; do
		[ -d "$_d" ] || continue
		case "$_d" in
			*/web/*) _pre="web/$(basename "$_d")" ;;
			*/mail/*) _pre="mail/$(basename "$_d")" ;;
			*) continue ;;
		esac
		_arc=$(ls "$_d"domain_data.tar.* "$_d"accounts.tar.* 2> /dev/null | head -1)
		[ -n "$_arc" ] || continue
		_arcs+=("$_arc")
		_pres+=("$_pre")
		_kinds+=('full')
		_sz_full=$(stat -c %s "$_arc" 2> /dev/null || echo 0)
		_run_full=$((_run_full + _sz_full))

		# A member the base never had: a diff of it is the full member plus a dependency.
		_basehits=$(backup_map_prefix_count "$_bm" "$_pre")
		if [ "$_basehits" -gt 0 ]; then
			_list=$(mktemp)
			backup_map_changed "$_bm" "$_cur" "$_pre" > "$_list"
			_work=$(mktemp -d)
			_opt=$(backup_map_taropt "$_arc")
			# An ARRAY, not a string: a caller's IFS decides how a string splits, and this one has to
			# work whatever it is set to.
			case "$_arc" in
				*.zst) _codec=(pzstd -q "-$BACKUP_GZIP" -) ;;
				*) _codec=(gzip -n "-$BACKUP_GZIP" -) ;;
			esac
			# shellcheck disable=SC2086
			tar $_opt -xpf "$_arc" -C "$_work" --null -T "$_list" > /dev/null 2>&1
			# --no-recursion BEFORE -T (positional!): after -T a changed directory drags its
			# whole unchanged content along.
			tar --sort=name -cpf- -C "$_work" --no-recursion --null -T "$_list" 2> /dev/null \
				| "${_codec[@]}" > "$_arc.diff" 2> /dev/null
			_ps=("${PIPESTATUS[@]}")
			_sz_diff=$(stat -c %s "$_arc.diff" 2> /dev/null || echo 0)
			# A full disk leaves a cut, non-empty file, and a path tar could not read leaves a short one: either keeps
			# the member full. An empty diff is the normal quiet case; only a ZERO-BYTE file means the build failed.
			[ "${_ps[0]}" -le 1 ] && [ "${_ps[1]}" -eq 0 ] || _sz_diff=0
			if [ "$_sz_diff" -gt 0 ] && [ $((_sz_diff * 100)) -lt $((_sz_full * BACKUP_DIFF_MEMBER_PCT)) ]; then
				_kinds[${#_kinds[@]} - 1]='diff'
				_sz_full=$_sz_diff
			else
				rm -f "$_arc.diff"
			fi
			rm -rf "$_work" "$_list"
		fi
		_run_kept=$((_run_kept + _sz_full))
	done
	if [ $((_run_kept * 100)) -ge $((_run_full * BACKUP_DIFF_RUN_PCT)) ]; then
		for _arc in "${_arcs[@]}"; do rm -f "$_arc.diff"; done
		rm -f "$_tmp/$BACKUP_CONTAINER/backup.members" "$_tmp/$BACKUP_CONTAINER/backup.base"
		return 3
	fi
	: > "$_tmp/$BACKUP_CONTAINER/backup.members"
	for _i in "${!_arcs[@]}"; do
		if [ "${_kinds[$_i]}" = 'diff' ]; then
			mv -f "${_arcs[$_i]}.diff" "$(backup_diff_member_name "${_arcs[$_i]}")"
			rm -f "${_arcs[$_i]}"
		fi
		echo "${_pres[$_i]}=${_kinds[$_i]}" >> "$_tmp/$BACKUP_CONTAINER/backup.members"
	done
	# MAPHASH = "the base I was built against"; a same-named archive from elsewhere fails it.
	printf "BASE='%s' MAPHASH='%s'\n" "$_base" "$(sha256sum "$_bm" | cut -d' ' -f1)" \
		> "$_tmp/$BACKUP_CONTAINER/backup.base"
}

# Called right after a run stamps its name. Names have one-second resolution, so two runs for one customer inside a
# second would share one and the second would replace the first; holding here keeps the next stamp different.
backup_stamp_settle() {
	sleep 1
}

# backup_diff_member_name PATH: domain_data.tar.zst -> domain_data.diff.tar.zst. A diff payload
# holds only the changed paths, so it must not answer to the name of a whole one.
backup_diff_member_name() {
	local _b="${1##*/}" _d="${1%/*}"
	[ "$_d" = "$1" ] && _d='.'
	echo "$_d/${_b%%.*}.diff.${_b#*.}"
}

# backup_payload_path DIR BASENAME: the payload as it actually lies. Diff-named first, then the whole name: older
# archives spelled their diffs like whole members and must keep restoring. Prints nothing, rc 1, when neither is there.
backup_payload_path() {
	local _w="$1/$2" _d
	_d=$(backup_diff_member_name "$_w")
	[ -f "$_d" ] && {
		echo "$_d"
		return 0
	}
	[ -f "$_w" ] && {
		echo "$_w"
		return 0
	}
	return 1
}

# backup_map_prefix_count MAPFILE PREFIX: how many entries a member has in a map.
backup_map_prefix_count() {
	awk -v pre="$2|" 'BEGIN { RS = "\0" } (FNR - 1) % 5 == 0 && index($0, pre) == 1 { n++ } END { print n + 0 }' "$1"
}

# A diff archive carries its full outer structure; only diffable member CONTENT is short. Listing, probe, report and
# preflight never need the base: it is fetched for the extraction alone.

# backup_diff_probe ARCHIVE WORKDIR: sets DIFF_BASE when the archive is one. Everything else is
# decided from the files it drops in WORKDIR, so a caller never has to be told what it is holding.
backup_diff_probe() {
	local _arc="$1" _wd="$2"
	DIFF_BASE=''
	mkdir -p "$_wd" || return 1
	# All three unconditionally: without backup.base the members file is what lets the caller
	# refuse instead of unpacking diff members as whole.
	tar -xOf "$_arc" "./$BACKUP_CONTAINER/backup.base" > "$_wd/backup.base" 2> /dev/null || true
	tar -xOf "$_arc" "./$BACKUP_CONTAINER/backup.members" > "$_wd/backup.members" 2> /dev/null || true
	tar -xOf "$_arc" "./$BACKUP_CONTAINER/backup.map" > "$_wd/backup.map" 2> /dev/null || true
	[ -s "$_wd/backup.base" ] || return 0
	DIFF_BASE=$(sed -n "s/.*BASE='\([^']*\)'.*/\1/p" "$_wd/backup.base")
	# The archive's word, handed to the remote clients' command lines as root: one archive name or none, and none with
	# diff members is refused by the caller.
	[[ "$DIFF_BASE" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*\.tar$ ]] || DIFF_BASE=''
}

# backup_member_needs_base MEMBERSFILE PREFIX: anything not explicitly "full" needs the base:
# a diff treated as whole looks complete and is not; the reverse costs one pointless base read.
backup_member_needs_base() {
	grep -qxF "$2=full" "$1" 2> /dev/null && return 1
	return 0
}

# backup_diff_stage_base BASEARCHIVE PREFIX MEMBERNAME WORKDIR: put the base's copy of one member
# next to the diff and print its path.
backup_diff_stage_base() {
	local _base="$1" _pre="$2" _member="$3" _wd="$4"
	mkdir -p "$_wd/base" || return 1
	tar -xf "$_base" -C "$_wd/base" "./$_pre" > /dev/null 2>&1 || return 1
	[ -f "$_wd/base/$_pre/$_member" ] || return 1
	echo "$_wd/base/$_pre/$_member"
}

# backup_diff_keep_list BASEARCHIVE CURMAP PREFIX DIFFMEMBER OUT: what the first pass writes; the
# diff's own paths are subtracted, deleted paths are in neither map and never written.
backup_diff_keep_list() {
	local _base="$1" _cur="$2" _pre="$3" _member="$4" _out="$5" _bm _skip _opt
	_bm=$(mktemp) || return 1
	_skip=$(mktemp) || return 1
	tar -xOf "$_base" "./$BACKUP_CONTAINER/backup.map" > "$_bm" 2> /dev/null
	if [ ! -s "$_bm" ]; then
		rm -f "$_bm" "$_skip"
		return 1
	fi
	_opt=$(backup_map_taropt "$_member")
	# literal quoting: an escaped backslash would never match the NUL-clean maps, double work only.
	# shellcheck disable=SC2086
	tar $_opt -tf "$_member" --quoting-style=literal > "$_skip" 2> /dev/null
	backup_map_keep "$_bm" "$_cur" "$_pre" "$_skip" > "$_out"
	rm -f "$_bm" "$_skip"
}

# backup_protected CONF: the archives the customer protected, one name per line. They hold slots of the package's
# BACKUPS, and every place keeps at least one slot for the automatic run.
backup_protected() {
	[ -s "$1" ] || return 0
	grep -E "(^| )PROTECTED='yes'( |$)" "$1" | sed -n "s/^BACKUP='\([^']*\)'.*/\1/p"
}

# backup_protect_free USERDIR: how many more archives the customer may protect. A restic customer's archives have no
# automatic run to keep a slot for, so there all of BACKUPS count.
backup_protect_free() {
	local _n _mode _p _f
	_n=$(sed -n "s/^BACKUPS='\([0-9]*\)'.*/\1/p" "$1/user.conf" 2> /dev/null | head -1)
	_mode=$(sed -n "s/^BACKUPS_MODE='\([^']*\)'.*/\1/p" "$1/user.conf" 2> /dev/null | head -1)
	_p=$(backup_protected "$1/backup.conf" | grep -c .)
	_f=$((${_n:-0} - _p))
	[ "$_mode" = 'restic' ] || _f=$((_f - 1))
	[ "$_f" -ge 0 ] || _f=0
	echo "$_f"
}

# backup_rotation_keep KEEP CONF: KEEP less the protected slots, never below 1.
backup_rotation_keep() {
	local _p _k
	_p=$(backup_protected "$2" | grep -c .)
	_k=$(($1 - _p))
	[ "$_k" -ge 1 ] || _k=1
	echo "$_k"
}

# backup_drop_exempt CONF: stdin without the protected and adopted archives, which no place may rotate. -x -F: names
# carry dots; an empty name list drops nothing.
backup_drop_exempt() {
	grep -vxF -f <([ -s "$1" ] && grep -E "(^| )(PROTECTED|ADOPTED)='yes'( |$)" "$1" \
		| sed -n "s/^BACKUP='\([^']*\)'.*/\1/p") || true
}

# backup_export_protect_apply: an export written as ADOPTED becomes PROTECTED and holds a slot like the others.
backup_export_protect_apply() {
	local f
	for f in "$CONF_DIR"/users/*/backup.conf; do
		[ -e "$f" ] || continue
		sed -i "/^BACKUP='[^']*' .* MODE='export' /s/ ADOPTED='yes'/ PROTECTED='yes'/" "$f" \
			|| echo "[ ! ] $f: exports not moved to PROTECTED, the next update retries"
	done
	return 0
}

# The unit is the SET: one full plus the diffs naming it. "Taking a full takes its diffs" is the wrong way round.
backup_set_removals() {
	local _conf="$1" _target="$2" _base="${3:-}"
	# TARGET counts SETS. The incoming archive is not in the records yet, so the existing list keeps one set
	# less, or BACKUPS='1' deletes the base its own diff needs. LC_ALL=C: byte order on every awk.
	LC_ALL=C awk -v conf="$_conf" -v target="$_target" -v inbase="$_base" -v q="'" '
		function field(l, k,   i, r) {
			i = index(l, k q)
			if (i == 0) return ""
			r = substr(l, i + length(k) + 1)
			i = index(r, q)
			if (i == 0) return ""
			return substr(r, 1, i - 1)
		}
		BEGIN {
			while ((getline l < conf) > 0) {
				n = field(l, "BACKUP=")
				if (n == "") continue
				b = field(l, "BASE=")
				setid[n] = (b == "" ? n : b)
			}
			close(conf)
			if (inbase == "") target = target - 1
			if (target < 0) target = 0
		}
		NF {
			names[++c] = $0
			id = ($0 in setid) ? setid[$0] : $0
			ids[$0] = id
			if (!(id in seen)) { seen[id] = 1; sets[++s] = id }
		}
		END {
			# newest sets first - the timestamp in the archive name sorts chronologically
			for (i = 1; i <= s; i++)
				for (j = i + 1; j <= s; j++)
					if (sets[j] > sets[i]) { t = sets[i]; sets[i] = sets[j]; sets[j] = t }
			for (i = 1; i <= target && i <= s; i++) keep[sets[i]] = 1
			if (inbase != "") keep[inbase] = 1
			for (i = 1; i <= c; i++)
				if (!(ids[names[i]] in keep)) print names[i]
		}'
}
