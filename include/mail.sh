#!/bin/bash
# Everything that has to agree about sieve: engine and both webmail clients are separate addons,
# installable in any order, so the condition lives here once instead of four times.

RC_CONFIG='/etc/roundcube/config.inc.php'
TX_DOMAIN_DIR='/etc/tachyon/data/_data_/_default_/domains'

# From the file, not from this shell - a caller may have just written it. The record and not the
# package: a webmail must not offer a filter screen for a service this host does not run.
webmail_sieve_on() {
	[ "$(sed -n "s/^SIEVE_SYSTEM='\([^']*\)'.*/\1/p" "$HESTIA/conf/hestia.conf" 2> /dev/null)" = 'yes' ]
}

# One derivation, two writers: h-add-sys-roundcube writes this line, the sieve commands rewrite it.
webmail_roundcube_plugins() {
	local list="'password', 'newmail_notifier', 'zipdownload', 'archive'"
	# roundcube-plugins ships managesieve and its stock config points at localhost:4190 already.
	webmail_sieve_on && list="$list, 'managesieve'"
	echo "$list"
}

webmail_roundcube_sieve_apply() {
	[ -f "$RC_CONFIG" ] || return 0
	sed -i "s|^\$config\['plugins'\] = \[.*|\$config['plugins'] = [$(webmail_roundcube_plugins)];|" "$RC_CONFIG"
}

# Tachyon speaks ManageSieve itself and carries the block already; only 'enabled' is off. One file
# per domain, so the set comes from the directory - default.json included, because Tachyon clones it
# for every domain added later.
webmail_tachyon_sieve_apply() {
	[ -d "$TX_DOMAIN_DIR" ] || return 0
	local want='false' f tmp
	webmail_sieve_on && want='true'
	for f in "$TX_DOMAIN_DIR"/*.json; do
		[ -f "$f" ] || continue
		# Says what happened, not what the file holds - a failing jq would make the content claim
		# just as loudly. jq itself is unguarded: prerequisite and base package, like its other callers.
		if ! jq -e . "$f" > /dev/null 2>&1; then
			echo "Warning!: could not read $f as JSON - left untouched" >&2
			continue
		fi
		# Writing the key into a file without the block would leave host and port unset.
		if ! jq -e 'has("Sieve")' "$f" > /dev/null 2>&1; then
			echo "Warning!: $f has no Sieve block - left untouched" >&2
			continue
		fi
		tmp="$f.hestia.tmp"
		if jq --argjson e "$want" '.Sieve.enabled = $e' "$f" > "$tmp" 2> /dev/null; then
			chown --reference="$f" "$tmp" && chmod --reference="$f" "$tmp" && mv -f "$tmp" "$f"
		else
			rm -f "$tmp"
			echo "Warning!: could not rewrite $f" >&2
		fi
	done
}

# Both clients in line with the record, whichever is installed.
webmail_sieve_apply() {
	webmail_roundcube_sieve_apply
	webmail_tachyon_sieve_apply
}

# --- IMAP-triggered learning -------------------------------------------------------------------

SIEVE_SCRIPT_DIR='/etc/dovecot/sieve'
DOVECOT_MAIL_CONF='/etc/dovecot/conf.d/10-mail.conf'
DOVECOT_IMAP_CONF='/etc/dovecot/conf.d/20-imap.conf'

# The trigger: without imap_sieve the rules in 91-imapsieve.conf are inert. Edited in place because
# a second shipped copy would drift from the list the mail stage owns - cost of that: a mail-stage
# re-run drops the line, and only h-add-sys-sieve puts it back.
sieve_imap_plugin_add() {
	[ -f "$DOVECOT_IMAP_CONF" ] || {
		echo "Warning!: $DOVECOT_IMAP_CONF is not there - IMAP learning stays off" >&2
		return 1
	}
	grep -qE "^[[:space:]]*mail_plugins[[:space:]]*=.*\bimap_sieve\b" "$DOVECOT_IMAP_CONF" && return 0
	sed -i -E "s/^([[:space:]]*mail_plugins[[:space:]]*=.*)$/\1 imap_sieve/" "$DOVECOT_IMAP_CONF"
	# sed exits 0 when its pattern matched nothing. Read back rather than trust that.
	grep -qE "^[[:space:]]*mail_plugins[[:space:]]*=.*\bimap_sieve\b" "$DOVECOT_IMAP_CONF" || {
		echo "Warning!: no active mail_plugins line in $DOVECOT_IMAP_CONF - IMAP learning stays off" >&2
		return 1
	}
}

# ManageSieve serves the webmails on this box only. In place, because 2.3 calls the key address and 2.4 listen.
sieve_managesieve_bind_local() {
	local f="${1:-/etc/dovecot/conf.d/20-managesieve.conf}" key=address val='127.0.0.1, ::1' ver
	[ -f "$f" ] || return 1
	ver=$(dovecot --version 2> /dev/null | cut -d. -f1,2)
	if [ "$(printf '%s\n2.4' "$ver" | sort -V | head -1)" = "2.4" ]; then
		key=listen
		val='127.0.0.1 ::1'
	fi
	# As the installer does for listen: a v6 address is fatal on a kernel without v6.
	[ -e /proc/net/if_inet6 ] || val='127.0.0.1'
	grep -qE "^[[:space:]]*(address|listen)[[:space:]]*=[[:space:]]*127\.0\.0\.1" "$f" && return 0
	sed -i -E "/^[[:space:]]*inet_listener sieve \{/,/^[[:space:]]*\}/ s/^([[:space:]]*)port = 4190$/&\n\1$key = $val/" "$f"
	grep -qE "^[[:space:]]*$key = 127\.0\.0\.1" "$f"
}

sieve_imap_plugin_del() {
	[ -f "$DOVECOT_IMAP_CONF" ] || return 0
	sed -i -E "s/^([[:space:]]*mail_plugins[[:space:]]*=.*)[[:space:]]imap_sieve\b(.*)$/\1\2/" "$DOVECOT_IMAP_CONF"
}

# How the learner reaches the rspamd controller socket. Granted where dovecot already grants groups,
# so no login ever holds it - and a customer cannot use it either, because `pipe` sits in
# sieve_global_extensions, which dovecot offers to global scripts only.
sieve_mail_group_add() {
	[ -f "$DOVECOT_MAIL_CONF" ] || return 0
	getent group _rspamd-ctrl > /dev/null 2>&1 || {
		echo "Warning!: group _rspamd-ctrl is missing - IMAP learning stays off" >&2
		return 0
	}
	grep -qE "^[[:space:]]*mail_access_groups[[:space:]]*=.*\b_rspamd-ctrl\b" "$DOVECOT_MAIL_CONF" && return 0
	sed -i -E "s/^([[:space:]]*mail_access_groups[[:space:]]*=[^#]*[^[:space:]])[[:space:]]*$/\1 _rspamd-ctrl/" \
		"$DOVECOT_MAIL_CONF"
	# Same as above: an empty setting matches nothing and sed still exits 0.
	grep -qE "^[[:space:]]*mail_access_groups[[:space:]]*=.*\b_rspamd-ctrl\b" "$DOVECOT_MAIL_CONF" || {
		echo "Warning!: could not extend mail_access_groups in $DOVECOT_MAIL_CONF - IMAP learning stays off" >&2
		return 1
	}
}

sieve_mail_group_del() {
	[ -f "$DOVECOT_MAIL_CONF" ] || return 0
	sed -i -E "s/^([[:space:]]*mail_access_groups[[:space:]]*=.*)[[:space:]]_rspamd-ctrl\b(.*)$/\1\2/" \
		"$DOVECOT_MAIL_CONF"
}

# The scripts and the pipe program.
sieve_learn_install() {
	local src="$HESTIA/share/dovecot/sieve-learn"
	[ -d "$src" ] || return 0
	mkdir -p "$SIEVE_SCRIPT_DIR"
	cp -f "$src"/*.sieve "$SIEVE_SCRIPT_DIR/"
	cp -f "$src/hestia-rspamd-learn" "$SIEVE_SCRIPT_DIR/"
	chmod 755 "$SIEVE_SCRIPT_DIR/hestia-rspamd-learn"
	chmod 644 "$SIEVE_SCRIPT_DIR"/*.sieve
}

# Compiled because the imap process runs as the customer and cannot write .svbin into a root-owned
# directory. AFTER the dovecot restart because sievec resolves sieve plugins through the RUNNING
# server: before it the same file fails with "unknown Sieve capability 'vnd.dovecot.pipe'", even
# though doveconf already lists the settings.
sieve_learn_compile() {
	local f out rc=0
	for f in "$SIEVE_SCRIPT_DIR"/report-*.sieve; do
		[ -f "$f" ] || continue
		# Not silenced: a warning that hides the compiler's reason is a warning nobody can act on.
		if ! out=$(sievec "$f" 2>&1); then
			echo "Warning!: sievec could not compile $f: ${out:-no output}" >&2
			rc=1
		fi
	done
	return $rc
}

# The panel's autoreply: the vacation rule in the mailbox's active script in its webmail's format
# (include/vacation.php), so panel and webmail edit one entry. exim's autoreply.<account>.msg is only what a restore
# brings and a rebuild moves into Sieve. Record AUTOREPLY and $USER_DATA/mail/<account>@<domain>.msg travel in a backup.
# Needs main.sh.

VACATION_PHP="$HESTIA/include/vacation.php"

vacation_sieve_on() { webmail_sieve_on; }

# The customer can point the dovecot.sieve link anywhere; root reads and rewrites only their own script in the box.
vacation_script() { # USER DOMAIN_IDN ACCOUNT
	local box="$HOMEDIR/$1/mail/$2/$3" f
	[ -e "$box/dovecot.sieve" ] || return 0
	f=$(readlink -f "$box/dovecot.sieve")
	[[ "$f" == "$box/"* ]] && [ -f "$f" ] && [ "$(stat -c %U "$f")" = "$1" ] && echo "$f"
	return 0
}

# Scripts, but none active that root may read: a filter set switched off in the webmail. A script of ours, written
# and activated under the webmail's set name, would replace the customer's rules in it.
vacation_set_off() { # USER DOMAIN_IDN ACCOUNT
	local f
	[ -z "$(vacation_script "$1" "$2" "$3")" ] || return 1
	for f in "$HOMEDIR/$1/mail/$2/$3/sieve"/*.sieve; do
		[ -e "$f" ] || continue
		return 0
	done
	return 1
}

vacation_state() { # USER DOMAIN_IDN ACCOUNT -> JSON
	"$HESTIA_PHP" "$VACATION_PHP" state "$(vacation_script "$1" "$2" "$3")"
}

# A mailbox without a script gets its rule in the format of the webmail its domain uses.
vacation_new_format() { # USER DOMAIN
	local w
	w=$(record_field "$(grep -F "DOMAIN='$2'" "$CONF_DIR/users/$1/mail.conf" 2> /dev/null | head -n1)" WEBMAIL)
	[ "$w" = 'tachyon' ] && echo 'tachyon' || echo 'roundcube'
}

# Through doveadm: it refuses a script that does not compile (65) and writes as the mailbox owner. dovecot reads the
# passwd file again at most once a second, so a mailbox a rebuild has just written back is unknown (67) until then.
vacation_put() { # DOMAIN_IDN ACCOUNT NAME FILE
	local err rc
	err=$(doveadm sieve put -u "$2@$1" -a "$3" < "$4" 2>&1) && return 0
	rc=$?
	if [ "$rc" -eq 67 ]; then
		sleep 2
		doveadm sieve put -u "$2@$1" -a "$3" < "$4"
		return
	fi
	printf '%s\n' "$err" >&2
	return "$rc"
}

vacation_enable() { # USER DOMAIN DOMAIN_IDN ACCOUNT MSGFILE
	local file name fmt out rc
	file=$(vacation_script "$1" "$3" "$4")
	[ -n "$file" ] || ! vacation_set_off "$1" "$3" "$4" || return 3
	fmt=$(vacation_new_format "$1" "$2")
	out=$(mktemp) || return 1
	"$HESTIA_PHP" "$VACATION_PHP" enable "$fmt" "$file" "$5" > "$out"
	rc=$?
	if [ "$rc" -eq 0 ]; then
		if [ -n "$file" ]; then
			name=$(basename "$file" .sieve)
		elif [ "$fmt" = 'tachyon' ]; then
			name='rainloop.user'
		else
			name='managesieve'
		fi
		vacation_put "$3" "$4" "$name" "$out" || rc=$?
	fi
	rm -f "$out"
	return "$rc"
}

vacation_disable() { # USER DOMAIN_IDN ACCOUNT
	local file out rc
	file=$(vacation_script "$1" "$2" "$3")
	[ -n "$file" ] || return 0
	out=$(mktemp) || return 1
	"$HESTIA_PHP" "$VACATION_PHP" disable "$file" > "$out"
	rc=$?
	if [ "$rc" -eq 0 ] && ! cmp -s "$file" "$out"; then
		vacation_put "$2" "$3" "$(basename "$file" .sieve)" "$out" || rc=$?
	fi
	rm -f "$out"
	return "$rc"
}

# HestiaCP's autoreply file, as a backup carries it.
vacation_exim_file() { # USER DOMAIN ACCOUNT
	echo "$HOMEDIR/$1/conf/mail/$2/autoreply.$3.msg"
}

vacation_exim_write() { # USER DOMAIN ACCOUNT MSGFILE
	local f
	f=$(vacation_exim_file "$1" "$2" "$3")
	cp -f "$4" "$f" && chown "${MAIL_USER:-Debian-exim}:mail" "$f" && chmod 640 "$f"
}

# Live answer for the listers: "ACCOUNT yes|no" per line, one php run for all of them.
vacation_live() { # USER DOMAIN_IDN ACCOUNT...
	local user="$1" domain_idn="$2" acc
	shift 2
	local files=()
	for acc in "$@"; do
		files+=("$(vacation_script "$user" "$domain_idn" "$acc")")
	done
	[ "$#" -gt 0 ] || return 0
	paste -d' ' <(printf '%s\n' "$@") <("$HESTIA_PHP" "$VACATION_PHP" enabled "${files[@]}")
}

# Keyed on the exim file, not on the record: the record stays 'yes' when the customer switches the vacation off in
# the webmail, and a later rebuild must not bring it back.
vacation_domain_to_sieve() { # USER DOMAIN
	local user="$1" domain="$2" domain_idn f acc rc=0
	format_domain_idn
	for f in "$HOMEDIR/$user/conf/mail/$domain"/autoreply.*.msg; do
		[ -e "$f" ] || continue
		acc=${f##*/autoreply.}
		acc=${acc%.msg}
		if ! vacation_enable "$user" "$domain" "$domain_idn" "$acc" "$f"; then
			echo "Warning!: autoreply of $acc@$domain not moved to Sieve, h-rebuild-mail-domain retries" >&2
			rc=1
			continue
		fi
		rm -f "$f"
	done
	return "$rc"
}

# Record, panel copy and an exim file in DIR catch up with the script, which the customer may have
# changed in the webmail. Prints each account whose vacation is on.
vacation_domain_sync() { # USER DOMAIN DIR
	local user="$1" domain="$2" dir="$3" domain_idn acc st msg rc=0
	local USER_DATA="$CONF_DIR/users/$1"
	format_domain_idn
	msg=$(mktemp) || return 1
	while read -r acc; do
		[ -n "$acc" ] || continue
		st=$("$HESTIA_PHP" "$VACATION_PHP" message "$(vacation_script "$user" "$domain_idn" "$acc")" "$msg")
		if [ "$st" = 'yes' ]; then
			cp -f "$msg" "$USER_DATA/mail/$acc@$domain.msg" \
				&& chmod 660 "$USER_DATA/mail/$acc@$domain.msg" \
				&& cp -f "$msg" "$dir/autoreply.$acc.msg" \
				&& chown "${MAIL_USER:-Debian-exim}:mail" "$dir/autoreply.$acc.msg" \
				&& chmod 640 "$dir/autoreply.$acc.msg" \
				&& update_object_value "mail/$domain" 'ACCOUNT' "$acc" '$AUTOREPLY' 'yes' \
				&& echo "$acc" || rc=1
		elif [ "$st" = 'no' ]; then
			update_object_value "mail/$domain" 'ACCOUNT' "$acc" '$AUTOREPLY' 'no'
		else
			echo "Warning!: autoreply of $acc@$domain is in a Sieve script the panel does not manage, left there" >&2
			rc=1
		fi
	done < <(sed -n "s/^ACCOUNT='\([^']*\)'.*/\1/p" "$USER_DATA/mail/$domain.conf" 2> /dev/null)
	rm -f "$msg"
	return "$rc"
}

# Every mail domain on the box, when Sieve arrives.
vacation_all() {
	local u d rc=0
	for u in $("$BIN/h-list-users" list); do
		for d in $("$BIN/h-list-mail-domains" "$u" plain | cut -f 1); do
			vacation_domain_to_sieve "$u" "$d" || rc=1
		done
	done
	return "$rc"
}

# The panel's forward: one rule in the mailbox's active Sieve script in its webmail's format (include/forward.php), so
# panel and webmail edit one entry, and a refused forward reports to the mailbox instead of to the sender. exim keeps
# a forward only where Sieve cannot hold it: :blackhole:, an own script, a template from before this. Never both, the
# target would get every mail twice. Record FWD and FWD_ONLY follow the script and travel in a backup.
# Needs main.sh.

FORWARD_PHP="$HESTIA/include/forward.php"
# Half of sieve_max_redirects (share/dovecot/*/sieve/90-sieve.conf): the rest is room for the customer's own.
FORWARD_MAX=4

# FORMAT|RULE|TARGETS|KEEP, TARGETS comma-separated, KEEP yes|no. Not tabs: read collapses empty fields between them.
# A filter set switched off reads as an own script.
forward_read() { # USER DOMAIN_IDN ACCOUNT
	local js
	if vacation_set_off "$1" "$2" "$3"; then
		echo 'custom|none||yes'
		return 0
	fi
	js=$("$HESTIA_PHP" "$FORWARD_PHP" state "$(vacation_script "$1" "$2" "$3")") || return 1
	jq -r '[.format, .rule, (.targets | join(",")), (if .keep then "yes" else "no" end)] | join("|")' <<< "$js"
}

# Before the template knows a forward in Sieve, exim drops every mail of a forward-only account before Sieve sees it,
# so such a box keeps its forwards in exim. Asked of the running config, once per process.
forward_exim_ready() {
	local r
	if [ -z "${FORWARD_EXIM_READY:-}" ]; then
		r=$(exim -bP router localuser_fwd_only 2> /dev/null)
		FORWARD_EXIM_READY=no
		[[ $r == *X-Spam-Status* ]] && FORWARD_EXIM_READY=yes
	fi
	[ "$FORWARD_EXIM_READY" = yes ]
}

# The rule as asked, or without TARGET none, read back from the active script before the caller drops exim's line.
forward_sieve_write() { # USER DOMAIN DOMAIN_IDN ACCOUNT KEEP [TARGET...]
	local user=$1 domain=$2 domain_idn=$3 account=$4 keep=$5 file fmt='' name out rc st want='none||yes'
	shift 5
	file=$(vacation_script "$user" "$domain_idn" "$account")
	[ "$#" -gt 0 ] || [ -n "$file" ] || return 0
	out=$(mktemp) || return 1
	if [ "$#" -gt 0 ]; then
		fmt=$(vacation_new_format "$user" "$domain")
		"$HESTIA_PHP" "$FORWARD_PHP" set "$fmt" "$file" "$keep" "$@" > "$out"
		want="ours|$(IFS=, && echo "$*")|$keep"
	else
		"$HESTIA_PHP" "$FORWARD_PHP" clear "$file" > "$out"
	fi
	rc=$?
	if [ "$rc" -eq 0 ] && { [ -z "$file" ] || ! cmp -s "$file" "$out"; }; then
		if [ -n "$file" ]; then
			name=$(basename "$file" .sieve)
		elif [ "$fmt" = 'tachyon' ]; then
			name='rainloop.user'
		else
			name='managesieve'
		fi
		vacation_put "$domain_idn" "$account" "$name" "$out" || rc=1
	fi
	rm -f "$out"
	[ "$rc" -eq 0 ] || return "$rc"
	st=$(forward_read "$user" "$domain_idn" "$account") || return 1
	[ "${st#*|}" = "$want" ] && return 0
	echo "Warning!: the forward of $account@$domain does not read back from its Sieve script as written" >&2
	return 1
}

forward_has_exim_line() { # USER DOMAIN DOMAIN_IDN ACCOUNT
	awk -v p="$4@$3:" 'index($0, p) == 1 { f = 1 } END { exit !f }' "$HOMEDIR/$1/conf/mail/$2/aliases" 2> /dev/null
}

forward_record() { # DOMAIN ACCOUNT FWD FWD_ONLY
	update_object_value "mail/$1" 'ACCOUNT' "$2" '$FWD' "$3"
	add_object_key "mail/$1" 'ACCOUNT' "$2" 'FWD_ONLY' 'MD5'
	update_object_value "mail/$1" 'ACCOUNT' "$2" '$FWD_ONLY' "$4"
}

# The record after the script, before a command changes the forward: a rule there is the forward. A script without
# one while exim holds none means the customer took it out there, also by switching to an own script, which a rule
# named Forward beyond what the panel writes counts as. Returns 3 for a script the panel does not write.
forward_sync() { # USER DOMAIN DOMAIN_IDN ACCOUNT
	local user=$1 domain=$2 domain_idn=$3 account=$4 st fmt rule targets keep only=''
	st=$(forward_read "$user" "$domain_idn" "$account") || return 1
	IFS='|' read -r fmt rule targets keep <<< "$st"
	[ "$rule" != 'changed' ] || fmt=custom rule=none targets=''
	if [ "$rule" = 'none' ]; then
		if forward_has_exim_line "$user" "$domain" "$domain_idn" "$account"; then
			[ "$fmt" != 'custom' ] || return 3
			return 0
		fi
		[ "$fmt" = 'custom' ] || [ -n "$(vacation_script "$user" "$domain_idn" "$account")" ] || return 0
	fi
	[ -n "$targets" ] && [ "$keep" = 'no' ] && only='yes'
	forward_record "$domain" "$account" "$targets" "$only"
	[ "$fmt" != 'custom' ] || return 3
}

# Before a backup: every record after its script, so a restore elsewhere writes the forward the customer has now.
forward_domain_sync() { # USER DOMAIN
	local user=$1 domain=$2 domain_idn acc
	local USER_DATA="$CONF_DIR/users/$1"
	format_domain_idn
	while read -r acc; do
		[ -n "$acc" ] || continue
		forward_sync "$user" "$domain" "$domain_idn" "$acc"
	done < <(sed -n "s/^ACCOUNT='\([^']*\)'.*/\1/p" "$USER_DATA/mail/$domain.conf" 2> /dev/null)
	return 0
}

# The listers' view, as forward_sync would read it, with nothing written: "ACCOUNT|SOURCE|FWD|FWD_ONLY" per account,
# one php run. SOURCE is the rule's format, exim, custom (what the panel does not write; FWD then is exim's or empty)
# or none (no script, the record stands).
forward_live() { # USER DOMAIN [ACCOUNT...]
	local user=$1 domain=$2 domain_idn acc fwd only fmt rule targets keep src i=0
	local conf="$CONF_DIR/users/$1/mail/$2.conf"
	local -a accs=() files=()
	local -A rfwd=() ronly=() exim=() off=()
	format_domain_idn
	shift 2
	if [ "$#" -gt 0 ]; then
		accs=("$@")
	else
		mapfile -t accs < <(sed -n "s/^ACCOUNT='\([^']*\)'.*/\1/p" "$conf")
	fi
	[ "${#accs[@]}" -gt 0 ] || return 0
	while IFS='|' read -r acc fwd; do
		rfwd[$acc]=$fwd
	done < <(sed -n "s/^ACCOUNT='\([^']*\)'.* FWD='\([^']*\)'.*/\1|\2/p" "$conf")
	while IFS='|' read -r acc only; do
		ronly[$acc]=$only
	done < <(sed -n "s/^ACCOUNT='\([^']*\)'.* FWD_ONLY='\([^']*\)'.*/\1|\2/p" "$conf")
	while read -r acc; do
		exim[$acc]=yes
	done < <(sed -n 's/^\([^@:]*\)@[^:]*:.*/\1/p' "$HOMEDIR/$user/conf/mail/$domain/aliases" 2> /dev/null)
	for acc in "${accs[@]}"; do
		files+=("$(vacation_script "$user" "$domain_idn" "$acc")")
		[ -n "${files[-1]}" ] || ! vacation_set_off "$user" "$domain_idn" "$acc" || off[$acc]=yes
	done
	while IFS='|' read -r fmt rule targets keep; do
		acc=${accs[i]}
		fwd=${rfwd[$acc]-} only=${ronly[$acc]-}
		[ -z "${off[$acc]-}" ] || fmt=custom
		[ "$rule" != 'changed' ] || fmt=custom rule=none
		if [ "$fmt" = 'custom' ]; then
			src=custom
			[ -n "${exim[$acc]-}" ] || fwd='' only=''
		elif [ "$rule" = 'ours' ]; then
			src=$fmt fwd=$targets only=''
			[ -n "$fwd" ] && [ "$keep" = 'no' ] && only='yes'
		elif [ -n "${exim[$acc]-}" ]; then
			src=exim
		elif [ -n "${files[i]}" ]; then
			src=$fmt fwd='' only=''
		else
			src=none
		fi
		echo "$acc|$src|$fwd|$only"
		i=$((i + 1))
	done < <("$HESTIA_PHP" "$FORWARD_PHP" states "${files[@]}")
}

# The commands' answer to what forward_sync or forward_apply returned.
forward_result() { # RC ACCOUNT@DOMAIN MESSAGE
	[ "$1" -ne 3 ] || check_result "$E_FORBIDEN" "$2 has Sieve filters the panel does not manage (an own script, an own rule named Forward or a filter set switched off); once the webmail manages them again, the forward can be changed here"
	[ "$1" -eq 0 ] || check_result "$E_UPDATE" "$3"
}

# Sieve can hold this forward on this box.
forward_sieve_fits() { # FWD
	[ -n "$1" ] && [[ ",$1," != *,:blackhole:,* ]] && vacation_sieve_on && forward_exim_ready
}

# Puts ACCOUNT's forward where it belongs: the rule written and read back, and only then exim's line gone; for exim,
# the rule gone first. FWD empty takes both out. Returns 3 for a script the panel does not write, nothing changed.
forward_apply() { # USER DOMAIN DOMAIN_IDN ACCOUNT FWD FWD_ONLY
	local user=$1 domain=$2 domain_idn=$3 account=$4 fwd=$5 only=$6 keep=yes st fmt rule
	local dir="$HOMEDIR/$1/conf/mail/$2"
	local -a list
	st=$(forward_read "$user" "$domain_idn" "$account") || return 1
	IFS='|' read -r fmt rule _ _ <<< "$st"
	[ "$fmt" != 'custom' ] && [ "$rule" != 'changed' ] || return 3
	[ "$only" = 'yes' ] && keep=no
	IFS=, read -ra list <<< "$fwd"
	if forward_sieve_fits "$fwd"; then
		forward_sieve_write "$user" "$domain" "$domain_idn" "$account" "$keep" "${list[@]}" || return $?
		remove_line_by_prefix "$dir/aliases" "$account@$domain_idn:"
	else
		forward_sieve_write "$user" "$domain" "$domain_idn" "$account" yes || return $?
		remove_line_by_prefix "$dir/aliases" "$account@$domain_idn:"
		[ -z "$fwd" ] || echo "$account@$domain_idn:$fwd" >> "$dir/aliases"
	fi
	remove_exact_line "$dir/fwd_only" "$account"
	[ -z "$fwd" ] || [ "$only" != 'yes' ] || echo "$account" >> "$dir/fwd_only"
}

# The rebuild's half for one account, appended to its fresh aliases and fwd_only files. The script is the truth where
# it holds a rule. Without one the record writes it only where nothing can have been taken out in the webmail: no
# script, or RECORD set because exim held this forward before or the domain arrives by a restore. Else the customer
# took it out there, also by switching to an own script, and the record follows; an own script (also a rule named
# Forward beyond what the panel writes) keeps exim's line only under RECORD. A rule that cannot be written leaves the
# forward in exim, never nowhere.
forward_rebuild() { # USER DOMAIN DOMAIN_IDN ACCOUNT FWD FWD_ONLY RECORD
	local user=$1 domain=$2 domain_idn=$3 account=$4 fwd=$5 only=$6 st fmt='' rule='none' targets keep exim=''
	local dir="$HOMEDIR/$1/conf/mail/$2" w=yes
	local -a list
	st=$(forward_read "$user" "$domain_idn" "$account") && IFS='|' read -r fmt rule targets keep <<< "$st"
	[ "$rule" != 'changed' ] || fmt=custom rule=none
	if [ "$rule" = 'ours' ]; then
		fwd=$targets only=''
		[ -n "$fwd" ] && [ "$keep" = 'no' ] && only='yes'
		forward_record "$domain" "$account" "$fwd" "$only"
	elif [ "$rule" = 'none' ] && [ -n "$fwd" ]; then
		exim=yes
		if [ -z "$fmt" ]; then
			# Unreadable: the record stays, exim keeps only a line it held.
			[ "$7" = 'yes' ] || exim=''
		elif [ "$fmt" = 'custom' ] || forward_sieve_fits "$fwd"; then
			if [ "$7" != 'yes' ] && { [ "$fmt" = 'custom' ] || [ -n "$(vacation_script "$user" "$domain_idn" "$account")" ]; }; then
				fwd='' only='' exim=''
				forward_record "$domain" "$account" '' ''
			elif [ "$fmt" != 'custom' ]; then
				IFS=, read -ra list <<< "$fwd"
				[ "$only" = 'yes' ] && w=no
				if forward_sieve_write "$user" "$domain" "$domain_idn" "$account" "$w" "${list[@]}"; then
					exim=''
				else
					echo "Warning!: the forward of $account@$domain stays in exim, its Sieve rule could not be written" >&2
				fi
			fi
		fi
	fi
	[ -z "$exim" ] || echo "$account@$domain_idn:$fwd" >> "$dir/aliases"
	[ -z "$fwd" ] || [ "$only" != 'yes' ] || echo "$account" >> "$dir/fwd_only"
}
