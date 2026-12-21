#!/usr/bin/env bash

#===========================================================================#
# #
# Hestia Control Panel - Core Function Library #
# #
#===========================================================================#

# A floor, not a ceiling: the panel (sudo) and cron already run under 022, a root shell under 077 built accounts that
# could not be served and restores that lost their data (#1134). A command that writes tighter sets its own after this.
umask 022

# A range like [a-z] follows the collation: under de_DE/en_US.UTF-8 it matches ä in bash regexes, grep and sed, so
# validators let umlauts in from a root shell. C.UTF-8 as in the panel, not C (tar escapes IDN names); cron's C stays.
case "${LC_ALL:-${LC_COLLATE:-$LANG}}" in
	"" | C | POSIX | C.UTF-8 | C.utf8) ;;
	*) export LC_ALL=C.UTF-8 ;;
esac

# First, so a lone --help is answered before anything below runs.
# Command help from the header of the running command ($0): main.sh sources it, the few commands that
# load nothing else source it for --help only. POSIX and dependency-free, because hestia-php-refresh
# is /bin/sh and h-learn-mail-message runs as the customer.

# Every value of "# KEY:" in the header, which ends at the first line that is not a comment.
cmd_header() {
	awk -v k="# $1:" 'NR == 1 { next } !/^#/ { exit }
		index($0, k) == 1 { v = substr($0, length(k) + 1); sub(/^[ \t]+/, "", v); if (v != "") print v }' "$0" 2> /dev/null
}

# FALLBACK is the options text a caller carries itself, for a header that has none.
cmd_usage() {
	_ch_opts=$(cmd_header options | head -n 1)
	[ -n "$_ch_opts" ] || _ch_opts="$1"
	case "$_ch_opts" in NONE | None | none | '(none)' | '[NONE]') _ch_opts='' ;; esac
	echo "Usage: ${0##*/}${_ch_opts:+ $_ch_opts}"
	cmd_header info | head -n 1 | sed 's/^/  /'
	cmd_header example | sed 's/^/  example: /'
	if cmd_header labels | grep -qw internal; then
		_ch_caller=$(cmd_header caller | head -n 1)
		echo "  internal${_ch_caller:+, called by $_ch_caller}: not meant to be run by hand"
	fi
}

# Only a lone -h/--help, and it exits before anything runs. A caller's value handed through as the
# only argument is therefore a no-op, and every check a login rests on takes two arguments or more.
# Only commands: update.sh sourcing main.sh keeps its own arguments.
case "${0##*/}" in
	h-* | hestia-*)
		if [ "$#" -eq 1 ] && { [ "$1" = '--help' ] || [ "$1" = '-h' ]; }; then
			cmd_usage ''
			exit 0
		fi
		;;
esac

# Names a record must never bind: values are validated everywhere, the NAME was not, so a restored
# user.conf with PATH=/tmp/x rebound PATH in the root shell reading it. ROOT_USER, REPO, BACKUP and
# BACKUP_TEMP are absent on purpose; each is a legitimate key somewhere.
SOURCE_CONF_PROTECTED="PATH IFS ENV BASH_ENV BASHOPTS SHELLOPTS CDPATH GLOBIGNORE PROMPT_COMMAND
PS1 PS2 PS3 PS4 LD_PRELOAD LD_LIBRARY_PATH LD_AUDIT HISTFILE BASH_XTRACEFD FUNCNAME
HESTIA HESTIA_PHP BIN SBIN CONF_DIR HOMEDIR USER_DATA SENDMAIL SOURCE_CONF_PROTECTED OBJECT_ROWS
_HESTIA_CONF_PID _HESTIA_CONF_SEEN"

# The second floor: honest keys in a CONFIG, not fields in a RECORD. BACKUP is absent because it is
# one (the archive name). user and crontab: sync_cron_jobs chowns $crontab to $user as root.
RECORD_ONLY_PROTECTED="ROOT_USER REPO BACKUP_TEMP user crontab"

# cron_record_safe skips a stored line that sets any other key. Keep in step with the writers.
CRON_RECORD_SCHEMA="JOB MIN HOUR DAY MONTH WDAY CMD SUSPENDED TIME DATE"

# Storage encoding for record VALUES (record_line_valid refuses ' " ` and \ inside one). One encoder
# and one decoder, or a fifth writer knows half the set.
# Known limit: a value literally containing a placeholder decodes to the character it stands for.
record_value_encode() {
	local _v="$1"
	_v="${_v//\\/%backslash%}"
	_v="${_v//\'/%quote%}"
	_v="${_v//\"/%dquote%}"
	_v="${_v//\`/%backtick%}"
	printf '%s' "$_v"
}

record_value_decode() {
	local _v="$1"
	_v="${_v//%quote%/\'}"
	_v="${_v//%dquote%/\"}"
	_v="${_v//%backtick%/\`}"
	_v="${_v//%backslash%/\\}"
	printf '%s' "$_v"
}

# Record lines are edited AS TEXT, never re-emitted from a key list: an unknown field would be
# dropped, and the field ORDER is load-bearing. A value with a literal ' is not representable.

# Not optional: the line lands in a live *.conf that sed, grep/cut and the JSON emitters read
# directly. $ stays allowed (crypt hashes); banning ' is what lets record_set_field find one.
record_line_valid() {
	local _line="$1" _rest _q="'" _dq='"' _bt='`' _bs='\'
	local -A _seen_key=()
	[ -n "$_line" ] || return 1
	# A newline would make the "one record per line" assumption a lie for every reader below.
	[[ "$_line" == *$'\n'* ]] && return 1
	local _re="^([A-Z][A-Z0-9_]*)=${_q}([^${_q}${_dq}${_bt}${_bs}]*)${_q}( |$)"
	# Trailing blanks are trimmed rather than rejected: some writers emit one and it carries
	# nothing. Everything else has to match the grammar exactly.
	_rest="${_line%"${_line##*[! ]}"}"
	while [ -n "$_rest" ]; do
		[[ "$_rest" =~ $_re ]] || return 1
		# A repeated key is refused: the readers disagree about which wins - eval keeps the last,
		# sed and grep -o the first - so one line would carry two truths, invisibly.
		[ -z "${_seen_key[${BASH_REMATCH[1]}]:-}" ] || return 1
		_seen_key[${BASH_REMATCH[1]}]=1
		_rest="${_rest#"${BASH_REMATCH[0]}"}"
	done
	return 0
}

# One KEY='VALUE' field at the start of what is left of a line. The helpers below walk a record field by field with
# it: a value may end in KEY=, and a search for the text finds that before the real field.
RECORD_FIELD_RE="^([A-Z][A-Z0-9_]*)='([^']*)'( |\$)"

# The keys of a record line, one per line, in the order they appear; rc 1 where the line stops being KEY='VALUE'.
record_keys() {
	local _rest
	_rest="${1%"${1##*[! ]}"}"
	while [ -n "$_rest" ]; do
		[[ "$_rest" =~ $RECORD_FIELD_RE ]] || return 1
		printf '%s\n' "${BASH_REMATCH[1]}"
		_rest="${_rest#"${BASH_REMATCH[0]}"}"
	done
}

# record_field LINE KEY: the value of KEY in a record line; rc 1 when the line has no such field.
record_field() {
	local _rest
	_rest="${1%"${1##*[! ]}"}"
	while [ -n "$_rest" ]; do
		[[ "$_rest" =~ $RECORD_FIELD_RE ]] || return 1
		if [ "${BASH_REMATCH[1]}" = "$2" ]; then
			printf '%s' "${BASH_REMATCH[2]}"
			return 0
		fi
		_rest="${_rest#"${BASH_REMATCH[0]}"}"
	done
	return 1
}

# record_rewrite OUTVAR LINE set KEY VALUE | del KEY | insert KEY BEFORE: LINE with KEY set (appended when it is not
# there), removed, or inserted empty in front of the field BEFORE. OUTVAR is left alone when the rc is not 0: 1 when
# LINE is not KEY='VALUE' fields or names a key twice (which one counts is a guess), 2 when BEFORE is not a field,
# 3 when insert finds KEY already there.
record_rewrite() {
	local -n _rw_out="$1"
	local _rest _new='' _hit='' _k
	local -A _rw_seen=()
	_rest="${2%"${2##*[! ]}"}"
	while [ -n "$_rest" ]; do
		[[ "$_rest" =~ $RECORD_FIELD_RE ]] || return 1
		_k="${BASH_REMATCH[1]}"
		[ -z "${_rw_seen[$_k]:-}" ] || return 1
		_rw_seen[$_k]=1
		[ "$3" != insert ] || [ "$_k" != "$4" ] || return 3
		if [ "$3" = insert ] && [ "$_k" = "$5" ]; then
			_hit=1
			_new="$_new${_new:+ }$4=''"
		fi
		if [ "$3" != insert ] && [ "$_k" = "$4" ]; then
			_hit=1
			[ "$3" = del ] || _new="$_new${_new:+ }$4='$5'"
		else
			_new="$_new${_new:+ }$_k='${BASH_REMATCH[2]}'"
		fi
		_rest="${_rest#"${BASH_REMATCH[0]}"}"
	done
	if [ -z "$_hit" ]; then
		[ "$3" != insert ] || return 2
		[ "$3" != set ] || _new="$_new${_new:+ }$4='$5'"
	fi
	_rw_out="$_new"
}

# record_sum_field FILE KEY: the sum of KEY over the records in FILE. A value that is not a whole number counts 0,
# it would end the caller's arithmetic, and with it the script.
record_sum_field() {
	local _line _v _sum=0
	if [ -f "$1" ]; then
		while IFS= read -r _line || [ -n "$_line" ]; do
			_v=$(record_field "$_line" "$2") || continue
			[[ "$_v" =~ ^[0-9]+$ ]] && _sum=$((_sum + 10#$_v))
		done < "$1"
	fi
	echo "$_sum"
}

# The cron reader's gate, not record_line_valid: a migrated command may hold a ". Keys of either case
# are read, so a lowercase key outside the schema is caught too.
cron_record_safe() {
	local _line="$1" _rest _k
	[ -n "$_line" ] || return 1
	[[ "$_line" == *$'\n'* ]] && return 1
	# A token parse, not a key scan: a KEY=' without its closing quote must fail here, not in the parser.
	local _re="^([A-Za-z_][A-Za-z0-9_]*)='[^']*'( |\$)"
	_rest="${_line%"${_line##*[! ]}"}"
	while [ -n "$_rest" ]; do
		[[ "$_rest" =~ $_re ]] || return 1
		_k="${BASH_REMATCH[1]}"
		case " $CRON_RECORD_SCHEMA " in *" $_k "*) ;; *) return 1 ;; esac
		_rest="${_rest#"${BASH_REMATCH[0]}"}"
	done
	return 0
}

# QF[1..MAX] = cut -d"'" -f 1..MAX of LINE without a fork per field; a line without a quote is every field, as in cut.
quote_fields() { # LINE MAX
	local _i _f=()
	[[ $1 == *\'* ]] && IFS=\' read -r -a _f <<< "$1"
	QF=()
	for ((_i = 1; _i <= $2; _i++)); do
		if [[ $1 == *\'* ]]; then
			QF[_i]=${_f[_i - 1]-}
		else
			QF[_i]=$1
		fi
	done
}

is_protected_key() {
	case " ${SOURCE_CONF_PROTECTED//$'\n'/ } " in *" $1 "*) return 0 ;; esac
	return 1
}

USER_NUMERIC_KEYS="SUSPENDED_USERS SUSPENDED_WEB SUSPENDED_MAIL SUSPENDED_DB SUSPENDED_CRON IP_AVAIL IP_OWNED WEB_DOMAINS
WEB_ALIASES MAIL_DOMAINS MAIL_ACCOUNTS RATE_LIMIT DATABASES CRON_JOBS DISK_QUOTA BANDWIDTH BACKUPS U_USERS U_DISK
U_DISK_DIRS U_DISK_WEB U_DISK_MAIL U_DISK_DB U_BANDWIDTH U_WEB_DOMAINS U_WEB_SSL U_WEB_ALIASES U_MAIL_DKIM U_MAIL_ACCOUNTS
U_MAIL_DOMAINS U_DATABASES U_CRON_JOBS U_BACKUPS"
USER_NUMERIC_KEYS=${USER_NUMERIC_KEYS//$'\n'/ }

# What a package defines and hands to its users; nothing else of a package file reaches a user record.
PACKAGE_KEYS="WEB_TEMPLATE BACKEND_TEMPLATE PROXY_TEMPLATE WEB_DOMAINS WEB_ALIASES MAIL_DOMAINS MAIL_ACCOUNTS RATE_LIMIT
DATABASES CRON_JOBS DISK_QUOTA DOCKER_LIMIT BANDWIDTH SHELL BACKUPS BACKUPS_MODE BACKUPS_STAGE"
PACKAGE_KEYS=${PACKAGE_KEYS//$'\n'/ }

# user_notes_install SRC DIR [ORIGIN]: the admin's notes from SRC as DIR/notes.txt, CR and trailing blank lines dropped;
# empty removes them. rc 2 with the reason on stderr for more than 64 KiB, a control byte but tab and newline, or not
# UTF-8. ORIGIN (a tar archive restored from) is noted in notes-restored.conf until an admin saves them again: a
# customer can edit the notes in an archive they hold.
user_notes_install() {
	local _src="$1" _dir="$2" _origin="${3-}" _tmp
	if [ -d "$_dir/notes.txt" ] && [ ! -L "$_dir/notes.txt" ]; then
		echo "notes.txt is a directory, remove it by hand" >&2
		return 1
	fi
	if [ ! -f "$_src" ] || [ -L "$_src" ] || [ "$(stat -c %s "$_src")" -gt 65536 ]; then
		echo "the notes are not a file of up to 64 KiB" >&2
		return 2
	fi
	_tmp=$(mktemp "$_dir/.notes.XXXXXX") || return 1
	tr -d '\r' < "$_src" | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}' > "$_tmp"
	# Tab and newline stay; every other control byte, NUL included, is refused.
	if ! LC_ALL=C tr -d '\000-\010\013-\037\177' < "$_tmp" | cmp -s - "$_tmp"; then
		rm -f "$_tmp"
		echo "the notes carry a control character" >&2
		return 2
	fi
	if ! iconv -f UTF-8 -t UTF-8 "$_tmp" > /dev/null 2>&1; then
		rm -f "$_tmp"
		echo "the notes are not UTF-8" >&2
		return 2
	fi
	if [ -z "$(tr -d '[:space:]' < "$_tmp")" ]; then
		rm -f "$_tmp"
		rm -f "$_dir/notes.txt" "$_dir/notes-restored.conf"
		return 0
	fi
	chmod 600 "$_tmp"
	# -T: a directory named notes.txt is an error, not a place to move into.
	mv -fT "$_tmp" "$_dir/notes.txt" || {
		rm -f "$_tmp"
		return 1
	}
	if [ -n "$_origin" ]; then
		printf "ARCHIVE='%s'\nDATE='%s'\n" "${_origin//[^A-Za-z0-9._:-]/_}" "$(date +%F)" > "$_dir/notes-restored.conf"
	else
		rm -f "$_dir/notes-restored.conf"
	fi
}

# System key registry readers (share/hestia/sys-keys.json). Loaded here because the panel's config
# emitter and the repair both sit behind main.sh.
# The system key registry (share/hestia/sys-keys.json): readers and the schema guard. jq only, no other
# include, so the readers on a box and the CI guard on a checkout run the same code. A broken registry fails loudly,
# never as an empty set: the login feeds its session from here.

# $HESTIA on a box, the checkout otherwise; SYSREG_FILE overrides.
sysreg_file() {
	echo "${SYSREG_FILE:-${HESTIA:-.}/share/hestia/sys-keys.json}"
}

# Schema: name, class, default per class, token_fn wherever tokens is true, secret boolean, values
# holding its own default. One line per defect, rc 1 on any. Duplicates textually, because a JSON
# parser keeps the last of two silently.
sysreg_check() {
	local f="${1:-$(sysreg_file)}" bad=0 n names dups k class def fn sec tok vals _v _def _has_def _has_empty
	[ -f "$f" ] || {
		echo "sysreg: $f is missing" >&2
		return 1
	}
	command -v jq > /dev/null 2>&1 || {
		echo "sysreg: jq is not installed" >&2
		return 1
	}
	jq -e '.keys | type == "object"' "$f" > /dev/null 2>&1 || {
		echo "sysreg: $f does not parse or has no .keys object" >&2
		return 1
	}
	n=$(jq -r '.keys | length' "$f")
	[ "${n:-0}" -gt 0 ] || {
		echo "sysreg: registry is empty" >&2
		return 1
	}
	names=$(grep -oE '^ *"[A-Z][A-Z0-9_]*": *\{' "$f" | grep -oE '[A-Z][A-Z0-9_]*')
	dups=$(echo "$names" | sort | uniq -d)
	[ -z "$dups" ] || {
		echo "sysreg: duplicate key(s): $(echo "$dups" | tr '\n' ' ')" >&2
		bad=1
	}
	# \x1f, not a tab: read collapses whitespace and an empty default would shift the columns.
	while IFS=$'\x1f' read -r k class def fn sec tok vals; do
		case "$k" in [A-Z]*) ;; *)
			echo "sysreg: $k is not a key name" >&2
			bad=1
			;;
		esac
		case "$class" in
			betreiber) [ "$def" != "__absent__" ] || {
				echo "sysreg: $k is betreiber without a default" >&2
				bad=1
			} ;;
			system) [ "$def" = "__absent__" ] || [ -z "$def" ] || {
				echo "sysreg: $k is system with a default '$def' (the repair never fills system keys)" >&2
				bad=1
			} ;;
			*)
				echo "sysreg: $k has class '$class', expected system or betreiber" >&2
				bad=1
				;;
		esac
		case "$sec" in __absent__ | true | false) ;; *)
			echo "sysreg: $k has secret '$sec', expected true or false" >&2
			bad=1
			;;
		esac
		if [ "$fn" != "__absent__" ]; then
			grep -qE "^${fn}\(\) \{" "${HESTIA:-.}"/include/*.sh 2> /dev/null || {
				echo "sysreg: $k names token_fn '$fn', which no include/*.sh defines" >&2
				bad=1
			}
		fi
		# A token list without its function is a half nothing can use.
		if [ "$tok" = true ] && [ "$fn" = "__absent__" ]; then
			echo "sysreg: $k is tokens:true without a token_fn" >&2
			bad=1
		fi
		# The vocabulary as data. Default must be a member, or the repair writes a value the key may not
		# carry; a system key must list the empty value, since absent == empty there.
		if [ "$vals" != "__absent__" ]; then
			_def="$def"
			[ "$_def" = "__absent__" ] && _def=""
			# An empty array and a set of only the empty value join alike; neither is a vocabulary.
			if [ -z "$vals" ]; then
				echo "sysreg: $k has an empty values set" >&2
				bad=1
			else
				_has_def=no _has_empty=no
				while IFS= read -r _v; do
					[ "$_v" = "$_def" ] && _has_def=yes
					[ -z "$_v" ] && _has_empty=yes
				done < <(printf '%s\n' "$vals" | tr '\036' '\n')
				[ "$_has_def" = yes ] || {
					echo "sysreg: $k has values without its own default '$_def'" >&2
					bad=1
				}
				if [ "$class" = system ] && [ "$_has_empty" != yes ]; then
					echo "sysreg: $k is system and its values omit the empty value (absent == empty)" >&2
					bad=1
				fi
			fi
		fi
	done < <(jq -r '.keys | to_entries[] | [.key, (.value.class // "__absent__"), (.value.default // "__absent__"), (.value.token_fn // "__absent__"), (if .value | has("secret") then (.value.secret | tostring) else "__absent__" end), (if .value.tokens == true then "true" else "false" end), (if .value | has("values") then (.value.values | join("\u001e")) else "__absent__" end)] | join("\u001f")' "$f")
	return $bad
}

# One jq call for missing, unparsable or empty. The full schema stays in sysreg_check: it costs
# several processes and the emitter runs on every login.
_sysreg_ok() {
	local f
	[ -n "${_SYSREG_CHECKED:-}" ] && return 0
	f=$(sysreg_file)
	[ -f "$f" ] || {
		echo "sysreg: $f is missing" >&2
		return 1
	}
	jq -e '.keys | type == "object" and length > 0' "$f" > /dev/null 2>&1 || {
		echo "sysreg: $f does not parse, or holds no keys" >&2
		return 1
	}
	_SYSREG_CHECKED=yes
}

# [betreiber|system]; file order
sysreg_keys() {
	_sysreg_ok || return 1
	if [ -n "${1:-}" ]; then
		jq -r --arg c "$1" '.keys | to_entries[] | select(.value.class == $c) | .key' "$(sysreg_file)"
	else
		jq -r '.keys | keys_unsorted[]' "$(sysreg_file)"
	fi
}

# class / default / tokens (yes|no); unknown key is rc 1
sysreg_class() {
	_sysreg_ok || return 1
	jq -er --arg k "$1" '.keys[$k].class // empty' "$(sysreg_file)"
}
sysreg_default() {
	_sysreg_ok || return 1
	jq -e --arg k "$1" '.keys | has($k)' "$(sysreg_file)" > /dev/null || return 1
	jq -r --arg k "$1" '.keys[$k].default // ""' "$(sysreg_file)"
}
sysreg_tokens() {
	_sysreg_ok || return 1
	jq -e --arg k "$1" '.keys | has($k)' "$(sysreg_file)" > /dev/null || return 1
	jq -r --arg k "$1" 'if .keys[$k].tokens == true then "yes" else "no" end' "$(sysreg_file)"
}

# The keys whose VALUE must not travel. Read once by a caller that walks every key, not per key:
# two jq runs times ninety-odd keys is a login's worth of work for a two-entry answer.
sysreg_secret_keys() {
	_sysreg_ok || return 1
	jq -r '.keys | to_entries[] | select(.value.secret == true) | .key' "$(sysreg_file)"
}

# One per line; an allowed empty value is an empty line, so read with mapfile.
# rc 1 unknown key, rc 2 deliberately open set: a caller that cannot tell them apart reads
# "no contract" as "no such key".
sysreg_values() {
	_sysreg_ok || return 1
	jq -e --arg k "$1" '.keys | has($k)' "$(sysreg_file)" > /dev/null || return 1
	jq -e --arg k "$1" '.keys[$k] | has("values")' "$(sysreg_file)" > /dev/null || return 2
	jq -r --arg k "$1" '.keys[$k].values[]' "$(sysreg_file)"
}

# Silent: a probe that logs writes into every legitimate run. rc 0 allowed or no closed set, rc 1 not
# in it, rc 2 unknown key. jq against the array, never joined text: a value may contain the separators.
sysreg_value_ok() {
	local k="$1" v="$2"
	_sysreg_ok || return 2
	jq -e --arg k "$k" '.keys | has($k)' "$(sysreg_file)" > /dev/null 2>&1 || return 2
	jq -e --arg k "$k" '.keys[$k] | has("values")' "$(sysreg_file)" > /dev/null 2>&1 || return 0
	jq -e --arg k "$k" --arg v "$v" '.keys[$k].values | index($v) != null' "$(sysreg_file)" > /dev/null 2>&1
}

# From the registry, never a table in a caller: a second list goes stale.
sysreg_token_fn() {
	_sysreg_ok || return 1
	jq -er --arg k "$1" '.keys[$k].token_fn // empty' "$(sysreg_file)"
}

source_conf() {
	# A key is followed by "=", never a space alone, or a value holding a line break could bind a key of its own.
	local line lhs rhs key_value='^ *([A-Za-z_][A-Za-z0-9_]*) *= *(.*)$' now
	# main.sh read hestia.conf for ROOT_USER, and the command reads it again at its top: that second parse is skipped,
	# once, only from the command's top level in the same process and on unchanged content. Nothing a command runs
	# before its own read may rebind a key of it; a read from inside a function, a re-read after a write, always runs.
	if [ "${_HESTIA_CONF_PID:-}" = "$BASHPID" ] && [ "$1" = "$HESTIA/conf/hestia.conf" ] && [ "${FUNCNAME[1]:-}" = main ]; then
		_HESTIA_CONF_PID=''
		IFS= read -r -d '' now 2> /dev/null < "$1" || true
		if [ "$now" = "$_HESTIA_CONF_SEEN" ]; then
			unset _HESTIA_CONF_SEEN
			return 0
		fi
	fi
	while IFS= read -r line; do
		if [[ $line =~ $key_value ]]; then
			lhs=${BASH_REMATCH[1]}
			rhs=${BASH_REMATCH[2]}
			# Also held on its own (check-tree): `declare -g $lhs=` evaluates `key[$(...)]` (GHSA-xffx-jj33-p2px).
			[[ $lhs =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
			rhs="${rhs%"${rhs##*[! ]}"}"
			# PATH and BIN pass the identifier check above. Loud, because a record carrying one is an attack.
			if is_protected_key "$lhs"; then
				echo "Warning: $1 tries to bind the protected name $lhs - ignored" >&2
				continue
			fi
			rhs="${rhs%%^\#*}" # Del in line right comments
			rhs="${rhs%%*( )}" # Del trailing spaces
			rhs="${rhs%\'*}"   # Del opening string quotes
			rhs="${rhs#\'*}"   # Del closing string quotes
			declare -g $lhs="$rhs"
		fi
	done < $1
}

# The ACME account file of a user, read by key: it can arrive in an archive, and THUMB lands in vhost configs. A value
# outside the characters these fields use reads as empty.
le_conf_load() {
	local _k _v
	for _k in EXPONENT MODULUS THUMB EMAIL KID; do
		_v=$(sed -n "s/^$_k='\(.*\)'\$/\1/p" "$1" 2> /dev/null | tail -n 1)
		[[ "$_v" =~ ^[A-Za-z0-9_.:/@+=-]*$ ]] || _v=''
		printf -v "$_k" '%s' "$_v"
	done
}

# nginx -t opens every vhost log as the master does, so at a caller's 1024 it fails past ~330 domains. The limit
# keeps in step with share/nginx/systemd-limits.conf.
nginx_test() {
	(
		ulimit -Sn 65535 2> /dev/null
		nginx -t "$@"
	)
}

# The ACME server; staging lets a box test issuing and renewal against the rate limits.
le_api() {
	if [ "$LE_STAGING" = 'yes' ]; then
		echo 'https://acme-staging-v02.api.letsencrypt.org'
	else
		echo 'https://acme-v02.api.letsencrypt.org'
	fi
}

# Read from share/manifest.json; empty on miss. jq is an install.sh prereq, so it is always there.
manifest_get() {
	jq -r "$1" "$HESTIA/share/manifest.json" 2> /dev/null
}

# Two different states, and only one of them means "no user context". UNSET is a command that never
# names a user (the installer, an h-list-sys-*), and that keeps the $ROOT_USER default. SET BUT EMPTY
# is a caller that passed "" where a name belongs, and filling that in made 300+ commands act on
# admin instead of refusing: check_args counts arguments, is_format_valid skips empty values by
# design, so nothing downstream sees it. h-check-user-password then matched the empty name against
# $CONF_DIR/users/admin and accepted admin's password. Refused here rather than in each command,
# because the guard that catches it must not be one a caller can happen to lack.
if [ -z "${user+set}" ]; then
	if [ -z "$ROOT_USER" ]; then
		if [ -z "$HESTIA" ]; then
			# shellcheck source=/etc/hestia/hestia.env
			source /etc/hestia/hestia.env
		fi
		# Kept for source_conf, which skips the command's own read of this file right after, once, if unchanged.
		if [ -f "$HESTIA/conf/hestia.conf" ]; then
			IFS= read -r -d '' _HESTIA_CONF_SEEN < "$HESTIA/conf/hestia.conf" || true
			_HESTIA_CONF_PID=$BASHPID
		fi
		source_conf "$HESTIA/conf/hestia.conf" # load config file
	fi
	user="$ROOT_USER"
elif [ -z "$user" ]; then
	# No argument at all is a bare call, not a caller passing "": it gets the usage, since otherwise
	# every command taking USER first would answer an empty call with this line instead.
	if [ "$#" -eq 0 ]; then
		cmd_usage ''
		exit 1
	fi
	# Literal 2: this runs before E_INVALID is defined further down, and moving the codes up would
	# put them ahead of source_conf, which the branch above needs.
	echo "Error: empty USER argument" >&2
	exit 2
fi

# Internal variables. No operator key belongs here: the registry carries its default and the repair
# writes it, so a copy would be a second home that answers silently. HOMEDIR is the opposite case
# (no registry entry, no writer, refused by source_conf) and sits with the constants.
BACKUP_DISK_LIMIT=95
RRD_STEP=300
HOMEDIR='/home'
BIN=$HESTIA/bin
# sbin holds what the sudo wildcard on bin/* must NOT reach. Its own anchor, or a caller keeps
# pointing at bin/ unnoticed.
SBIN=$HESTIA/sbin
# instance config root; fallback covers installs whose hestia.env predates the var
CONF_DIR="${CONF_DIR:-/etc/hestia}"
# The MariaDB client finds /root/.my.cnf only through $HOME. A start without one (systemd unit, cron,
# plain su) connects without a password and is refused three stages into an install.
if [ -z "${HOME:-}" ]; then
	HOME=$(getent passwd "$(id -u)" 2> /dev/null | cut -d: -f6)
	export HOME
fi
# Panel certificate, outside the install root (h-update-hestia replaces that wholesale) and outside
# CONF_DIR (0700, while caddy, exim and proftpd read this as non-root).
HESTIA_SSL="/etc/ssl/hestia"
# Exim interpolates the SNI name into a path, so the filenames ARE the SNI names. Flat and exact,
# never stripping a "mail." prefix: mail.kunde.de would strip to another customer's domain.
MAIL_SNI_DIR="/etc/exim4/ssl"
# CLI helpers run through the hestia-php wrapper (panel PHP version indirection)
HESTIA_PHP="$SBIN/hestia-php"
USER_DATA=$CONF_DIR/users/$user
# Templates: shipped under TPL_SHIP, the operator's copies, own ones and overrides under TPL_OWN, by the same directory
# names (nginx, proxy, php, email; apache and docker are shipped only). An update never writes TPL_OWN, except a PHP
# profile still byte-equal to a shipped state a security fix replaces (0.41). SHARETPL holds what is rendered or copied
# but never chosen (suspend, skel, awstats, proxy_ip); the webmail vhosts live per app under
# $HESTIA/share/$WEB_SYSTEM/webmail/.
TPL_OWN=$CONF_DIR/templates
TPL_SHIP=$HESTIA/share/templates
SHARETPL=$HESTIA/share/web
RRD=$HESTIA/web/rrd
SENDMAIL="$HESTIA/web/inc/mail-wrapper.php"
HESTIA_GIT_REPO="https://raw.githubusercontent.com/hestiacp/hestiacp"
HESTIA_THEMES="$HESTIA/web/css/src/themes"
HESTIA_THEMES_CUSTOM="$HESTIA/web/css/src/themes/custom"
SCRIPT="${0##*/}"
CHECK_RESULT_CALLBACK=""

# Return codes
OK=0
E_ARGS=1
E_INVALID=2
E_NOTEXIST=3
E_EXISTS=4
E_SUSPENDED=5
E_UNSUSPENDED=6
E_INUSE=7
E_LIMIT=8
E_PASSWORD=9
E_FORBIDEN=10
E_DISABLED=11
E_PARSING=12
E_DISK=13
E_LA=14
E_CONNECT=15
E_FTP=16
E_DB=17
E_RRD=18
E_UPDATE=19
E_RESTART=20
E_BACKUP=22

# Generate time stamp
new_timestamp() {
	time_n_date=$(date +'%T %F')
	time=$(echo "$time_n_date" | cut -f 1 -d \ )
	date=$(echo "$time_n_date" | cut -f 2 -d \ )
}

# Event string for logger
ARGS=("$@")
for ((I = 1; I <= $#; I++)); do
	if [[ "$HIDE" != "$I" ]]; then
		ARGUMENTS="$ARGUMENTS '${ARGS[${I} - 1]}'"
	else
		ARGUMENTS="$ARGUMENTS '******'"
	fi
done

# Log event function
log_event() {
	if [ -z "$time" ]; then
		LOG_TIME="$(date +'%F %T') $(basename $0)"
	else
		LOG_TIME="$date $time $(basename $0)"
	fi
	if [ "$1" -eq 0 ]; then
		echo "$LOG_TIME $2" >> $HESTIA/log/system.log
	else
		echo "$LOG_TIME $2 [Error $1]" >> $HESTIA/log/error.log
	fi
}

# Result checker
check_result() {
	# An unusable code silently disarms the check below.
	case "${1:-}" in
		'' | *[!0-9]*)
			echo "Error: $(basename "$0") called check_result with an unusable exit code" \
				"'${1:-}'${2:+ while reporting: $2}" >&2
			echo "$(date +'%F %T') $(basename "$0") unusable check_result code '${1:-}': ${2:-}" \
				>> "$HESTIA/log/error.log" 2> /dev/null
			exit "$E_INVALID"
			;;
	esac
	if [ $1 -ne 0 ]; then
		local err_code="${3:-$1}"
		if [[ -n "$CHECK_RESULT_CALLBACK" && "$(type -t "$CHECK_RESULT_CALLBACK")" == 'function' ]]; then
			$CHECK_RESULT_CALLBACK "$err_code" "$2"
		else
			echo "Error: $2"
			log_event "$err_code" "$ARGUMENTS"
		fi

		exit $err_code
	fi
}

# For a delete: once its records and files are gone the deletion stands, so a service that will not restart (a vhost
# on a vanished address, say) is a warning, never a failed delete that every retry repeats. The restart mails the admin.
restart_after_delete() {
	local out
	out="$("$BIN/$1" "${@:2}" 2>&1)" && return 0
	out="$(head -n1 <<< "${out:-$1 failed}")"
	out="${out##*[Ee][Rr][Rr][Oo][Rr]: }"
	out="${out%.}"
	echo "Warning: $out; the deletion stands, the service needs attention"
	"$BIN/h-log-action" "system" "Warning" "System" "Restart failed after a deletion ($(basename "$0")): $out." > /dev/null 2>&1
	return 0
}

# Argument list checker
check_args() {
	if [ "$1" -gt "$2" ]; then
		cmd_usage "$3"
		check_result "$E_ARGS" "not enough arguments" > /dev/null
	fi
}

# Define version check function
version_ge() { test "$(printf '%s\n' "$@" | sort -V | head -n 1)" != "$1" -o -n "$1" -a "$1" = "$2"; }

# Subsystem checker
is_system_enabled() {
	if [ -z "$1" ] || [ "$1" = no ]; then
		check_result "$E_DISABLED" "$2 is not enabled"
	fi
}

# Customer web and the webmail front are separate concepts. On a mailfront box WEB_SYSTEM is empty
# (customer web absent, and every web command's is_system_enabled guard keys on that) while nginx
# still fronts the webmail vhosts via WEBMAIL_FRONT. On every other model the two are identical.
webmail_front() { echo "${WEBMAIL_FRONT:-$WEB_SYSTEM}"; }

# phpMyAdmin's proxy include for a customer web server whose tree exists. Ports are placeholders, so a moved panel
# port reaches the file too. Writers: h-change-sys-db-alias and the web-model switch.
pma_proxy_include_write() { # nginx|apache2
	local src
	[ -d "/etc/$1/conf.d" ] && [ -n "$DB_PMA_ALIAS" ] && [ -n "$BACKEND_PORT" ] || return 0
	case "$1" in
		nginx) src="$HESTIA/share/nginx/apps/phpmyadmin.inc" ;;
		apache2) src="$HESTIA/share/apache2/apps/phpmyadmin.conf" ;;
		*) return 1 ;;
	esac
	sed -e "s|%pma_alias%|$DB_PMA_ALIAS|g" -e "s|%panel_port%|$BACKEND_PORT|g" "$src" > "/etc/$1/conf.d/phpmyadmin.inc"
}

# What this customer's package file says for KEY, or nothing. Same file h-add-user seeds a new
# user.conf from, so it is not a second opinion. KEY reaches a sed pattern: registry only, never input.
package_key_value() {
	local _pkg
	[ -f "$USER_DATA/user.conf" ] || return 1
	_pkg=$(sed -n "s/^PACKAGE='\(.*\)'$/\1/p" "$USER_DATA/user.conf" | head -n1)
	[ -n "$_pkg" ] || return 1
	[ -f "$CONF_DIR/packages/$_pkg.pkg" ] || return 1
	case " $PACKAGE_KEYS " in *" $1 "*) ;; *) return 1 ;; esac
	sed -n "s/^$1='\(.*\)'$/\1/p" "$CONF_DIR/packages/$_pkg.pkg" | head -n1
}

is_package_full() {
	case "$1" in
		WEB_DOMAINS) used=$(wc -l $USER_DATA/web.conf) ;;
		WEB_ALIASES) used=$(echo "$aliases" | tr ',' '\n' | grep -c .) ;;
		MAIL_DOMAINS) used=$(wc -l $USER_DATA/mail.conf) ;;
		MAIL_ACCOUNTS) used=$(wc -l $USER_DATA/mail/$domain.conf) ;;
		DATABASES) used=$(wc -l $USER_DATA/db.conf) ;;
		CRON_JOBS) used=$(wc -l $USER_DATA/cron.conf) ;;
	esac
	used=$(echo "$used" | cut -f 1 -d \ )
	limit=$(grep "^$1=" $USER_DATA/user.conf | cut -f 2 -d \')
	# An absent limit is a broken record, not a limit of zero, but [[ n -ge "" ]] reads it as one and
	# refuses every request blaming the customer's package. Ask the package file, where the value came from.
	case "$limit" in
		'unlimited') ;;
		'' | *[!0-9]*)
			limit=$(package_key_value "$1")
			case "$limit" in
				'unlimited') return 0 ;;
				'' | *[!0-9]*)
					# Not enforcing is safe for the customer and invisible for the operator: one typo
					# in a package unlimits everyone on it. So it is said.
					echo "Warning!: neither user.conf nor the package gives a usable $1 limit - not enforcing one"
					return 0
					;;
			esac
			;;
	esac
	if [ "$1" = WEB_ALIASES ]; then
		# Used is always calculated with the new alias added
		if [ "$limit" != 'unlimited' ] && [[ "$used" -gt "$limit" ]]; then
			check_result "$E_LIMIT" "$1 limit is reached :: upgrade user package"
		fi
	else
		if [ "$limit" != 'unlimited' ] && [[ "$used" -ge "$limit" ]]; then
			check_result "$E_LIMIT" "$1 limit is reached :: upgrade user package"
		fi
	fi
}

# User owner for reseller plugin
get_user_owner() {
	if [ -z "$RESELLER_KEY" ]; then
		owner="$ROOT_USER"
	else
		owner=$(grep "^OWNER" $USER_DATA/user.conf | cut -f 2 -d \')
		if [ -z "$owner" ]; then
			owner="$ROOT_USER"
		fi
	fi
}

# github.com has no AAAA, so on a v6-only box the two upstream repos below are reachable only
# through the mirror (assets under /wp-cli and /tachyon). Twin literal in install.sh, which runs
# before this tree exists. Every caller verifies the payload against a manifest pin, which is what
# makes a second host acceptable at all.
HESTIA_RELEASE_MIRROR="https://hestiare.com"

# Bounded fetch, mirror as the second try. $1 = route below the mirror, $2 = github.com release URL,
# $3 = destination. Bounded because wget defaults to 20 tries at a 900s read timeout, so a host that
# drops SYNs costs ~45 minutes before the first error. wget -O leaves a 0-byte file on failure, which
# a plain [ -f ] accepts.
fetch_release_asset() {
	local route="$1" url="$2" dest="$3" rest
	if wget "$url" --timeout=30 --tries=3 --retry-connrefused --quiet -O "$dest" && [ -s "$dest" ]; then
		return 0
	fi
	rest="${url#*/releases/download/}"
	{ [ -n "$HESTIA_RELEASE_MIRROR" ] && [ "$rest" != "$url" ]; } || return 1
	wget "$HESTIA_RELEASE_MIRROR/$route/$rest" --timeout=30 --tries=3 --retry-connrefused --quiet -O "$dest" || return 1
	[ -s "$dest" ]
}

# The wp-cli phar pinned in share/manifest.json (version + sha256). It runs as every customer, so
# never a moving or unverified source. No partial file on failure; chown stays with the caller.
fetch_wp_cli_phar() {
	local dest="$1" ver sum tmp
	ver=$(manifest_get '.software_versions.wp_cli.version')
	sum=$(manifest_get '.software_versions.wp_cli.sha256')
	{ [ -n "$ver" ] && [ "$ver" != "null" ] && [ -n "$sum" ] && [ "$sum" != "null" ]; } || return 1
	tmp=$(mktemp -t wp-cli.XXXXXX.phar) || return 1
	if ! fetch_release_asset wp-cli \
		"https://github.com/wp-cli/wp-cli/releases/download/v${ver}/wp-cli-${ver}.phar" "$tmp" \
		|| ! echo "$sum  $tmp" | sha256sum -c --quiet - 2> /dev/null; then
		rm -f "$tmp"
		return 1
	fi
	mv -f "$tmp" "$dest" || {
		rm -f "$tmp"
		return 1
	}
	chmod 755 "$dest"
}

# The webmail sqlite backend needs its driver in the PANEL pool. Heals the one known ordering gap
# (package landed after hestia-php-confd built the conf.d); a missing package stays a hard failure.
ensure_panel_sqlite_driver() {
	ls /etc/php/hestia/fpm/conf.d/*-pdo_sqlite.ini > /dev/null 2>&1 && return 0
	"$HESTIA/sbin/hestia-php-confd" > /dev/null 2>&1
	systemctl reload hestia-php 2> /dev/null || systemctl restart hestia-php 2> /dev/null || true
	ls /etc/php/hestia/fpm/conf.d/*-pdo_sqlite.ini > /dev/null 2>&1
}

# The webmail clients this codebase ships, in ONE list: the write path reads it and the CI tree check
# (.gitea/tools/check-tree.sh) asserts every shipped template appears here. A client added by template alone would otherwise have
# its records normalized to 'disabled' while everything else works.
WEBMAIL_KNOWN_CLIENTS='roundcube tachyon'

# The default matrix (A-Za-z0-9) is sed-replacement-safe (no /, &, \) and callers rely on that when
# substituting into configs, so a custom matrix must keep the property. Draws are checked per class:
# 16 characters out of A-Za-z0-9 carry no digit in about 6 % of draws, which a database password
# policy then rejects. The filter can also return fewer characters than asked for.
generate_password() {
	local matrix="${1:-A-Za-z0-9}" length="${2:-16}" attempt=0 pass='' classes=0
	[[ "$matrix" == *A-Z* ]] && classes=$((classes + 1))
	[[ "$matrix" == *a-z* ]] && classes=$((classes + 1))
	[[ "$matrix" == *0-9* ]] && classes=$((classes + 1))
	# The one unmeetable request, knowable before the first draw, so the loop below cannot run out.
	if [ "$length" -lt "$classes" ]; then
		check_result "$E_INVALID" "cannot fit $classes character classes into $length characters"
	fi
	while [ "$attempt" -lt 100 ]; do
		attempt=$((attempt + 1))
		pass=$(head -c 4096 /dev/urandom | tr -dc "$matrix" | head -c "$length")
		[ "${#pass}" -eq "$length" ] || continue
		[[ "$matrix" == *A-Z* && ! "$pass" =~ [[:upper:]] ]] && continue
		[[ "$matrix" == *a-z* && ! "$pass" =~ [[:lower:]] ]] && continue
		[[ "$matrix" == *0-9* && ! "$pass" =~ [[:digit:]] ]] && continue
		printf "%s" "$pass"
		return 0
	done
	# Unreachable after the check above. Printing the last candidate beats printing nothing: an empty
	# password passed on creates an account without one.
	echo "Warning: no password matching '$matrix' in $length characters after $attempt tries" >&2
	printf "%s" "$pass"
	return 1
}

# Package existence; an empty name would address $CONF_DIR/packages/.pkg, a package no listing shows.
is_package_valid() {
	local p=${1:-$package}
	[ -n "$p" ] || check_result "$E_INVALID" "no package given"
	[ -e "$CONF_DIR/packages/$p.pkg" ] || check_result "$E_NOTEXIST" "package $p doesn't exist"
}

is_package_new() {
	[ -n "$1" ] || check_result "$E_INVALID" "no package given"
	if [ -e "$CONF_DIR/packages/$1.pkg" ]; then
		echo "Error: package $1 already exists."
		log_event "$E_EXISTS" "$ARGUMENTS"
		exit "$E_EXISTS"
	fi
}

# The packages h-add-user and the installer rely on.
is_package_builtin() {
	case "$1" in
		default | system) check_result "$E_FORBIDEN" "package $1 is built in and cannot be $2" ;;
	esac
}

# package_users PACKAGE: the users on exactly this package, one per line.
package_users() {
	local uconf
	for uconf in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$uconf" ] || continue
		[ "$(grep -m1 "^PACKAGE=" "$uconf" | cut -d "'" -f 2)" = "$1" ] || continue
		basename "$(dirname "$uconf")"
	done
}

# Validate system type
is_type_valid() {
	if [ -z "$(echo $1 | grep -w $2)" ]; then
		check_result "$E_INVALID" "$2 type is invalid"
	fi
}

# Check user backup settings
is_backup_enabled() {
	BACKUPS=$(grep "^BACKUPS=" $USER_DATA/user.conf | cut -f2 -d \')
	if [ -z "$BACKUPS" ] || [[ "$BACKUPS" -le '0' ]]; then
		check_result "$E_DISABLED" "user backup is disabled"
	fi
}

# The normalised repository base, rc=1 when unset. Pure, so the smoke guard can ask too.
restic_repo_base() {
	local _repo
	[ -f "$HESTIA/conf/restic.conf" ] || return 1
	_repo=$(sed -n "s/^REPO='\([^']*\)'.*/\1/p" "$HESTIA/conf/restic.conf" | head -1)
	[ -n "$_repo" ] || return 1
	case "$_repo" in */ | *:) ;; *) _repo="$_repo/" ;; esac
	echo "$_repo"
}

is_restic_repo_configured() {
	REPO=$(restic_repo_base) \
		|| check_result "$E_NOTEXIST" "no restic repository configured - run h-add-backup-host-restic"
}

is_backup_mode_restic() {
	local _mode
	_mode=$(sed -n "s/^.*BACKUPS_MODE='\([^']*\)'.*/\1/p" "$USER_DATA/user.conf" | head -1)
	if [ "${_mode:-full}" != 'restic' ]; then
		check_result "$E_DISABLED" "$user is not in restic backup mode (BACKUPS_MODE='${_mode:-full}')"
	fi
}

# A queued job of the user, as text and in both forms the schedulers write: a restore line carries the user quoted.
is_backup_scheduled() {
	if [ -e "$CONF_DIR/queue/backup.pipe" ]; then
		check_q=$(grep -F -e " $user " -e " '$user' " "$CONF_DIR/queue/backup.pipe" | grep -F -- "$1")
		if [ -n "$check_q" ]; then
			check_result "$E_EXISTS" "$1 is already scheduled"
		fi
	fi
}

# resolve an object's.conf path: absolute (global objects) as-is, else under $USER_DATA
_object_conf() {
	case "$1" in
		/*) printf '%s' "$1.conf" ;;
		*) printf '%s' "$USER_DATA/$1.conf" ;;
	esac
}

# Numbered record lines holding the field KEY='value' in $2, compared literally, so a dot matches only a dot. By
# field, not by text: a key ending in the one asked for (X_DOMAIN for DOMAIN) never answers. A comment line is never
# a record, and a shipped slot like #FAMILY='custom1' would otherwise answer for one. ENVIRON, not -v: awk -v would
# unescape a backslash. LC_ALL=C: the match is bytewise anyway, and GNU awk is much slower in a UTF-8 locale.
_object_match() { # NUMBERED OBJECT FIELD
	F="$3" N="$1" LC_ALL=C awk '!/^[[:space:]]*#/ && index(" " $0, " " ENVIRON["F"]) {
		print (ENVIRON["N"] ? NR ":" : "") $0 }' "$(_object_conf "$2")"
}
_object_rows() { _object_match 1 "$@"; }
_object_lines() { _object_match '' "$@"; }

# record_sed SCRIPT FILE: sed -i on a record. A record that is there but cannot be written (read-only /etc under a
# sandboxed unit, a full disk) ends the command: going on would leave service files changed, the record not, rc 0.
# A missing file stays the silent no-op it always was, so a half-built box at install time sees no change.
record_sed() {
	local rc
	sed -i "$1" "$2" && return 0
	rc=$?
	[ -e "$2" ] || return "$rc"
	# sed's own message above says why: no write access, a full disk, or a value that broke the script.
	check_result "$E_UPDATE" "record $2 not updated (sed rc $rc)"
}

# Check if object is new
is_object_new() {
	if [ $2 = 'USER' ]; then
		if [ -d "$USER_DATA" ]; then
			object="OK"
		fi
	else
		object=$(_object_lines "$1" "$2='$3'")
	fi
	if [ -n "$object" ]; then
		check_result "$E_EXISTS" "$2=$3 already exists"
	fi
}

# Check if object is valid
is_object_valid() {
	if [ $2 = 'USER' ]; then
		tstpath="$(readlink -f "$CONF_DIR/users/$3")"
		if [ "$(dirname "$tstpath")" != "$(readlink -f "$CONF_DIR/users")" ] || [ ! -d "$CONF_DIR/users/$3" ]; then
			check_result "$E_NOTEXIST" "$1 $3 doesn't exist"
		fi
	else
		object=$(_object_lines "$1" "$2='$3'")
		if [ -z "$object" ]; then
			arg1=$(basename $1)
			arg2=$(echo $2 | tr '[:upper:]' '[:lower:]')
			check_result "$E_NOTEXIST" "$arg1 $arg2 $3 doesn't exist"
		fi
	fi
}

# Check if a object string with key values pairs has the correct format and load it afterwards
parse_object_kv_list_non_eval() {
	local str objkv obj_key obj_val out rc
	local -a pairs=()

	str=${*//$'\n'/ }

	# mapfile, not `for x in $(...)`: word splitting globs, so a value holding a * comes back as a
	# filename. Captured first and the status checked, because a process substitution hides its own.
	out=$(printf '%s\n' "$str" | perl -n -e "while(/\b([a-zA-Z]+[\w]*)='(.*?)'(\s|\$)/g) {print \$1.'='.\$2 . \"\n\" }")
	rc=$?
	if [ "$rc" -ne 0 ]; then
		check_result "$E_PARSING" "record could not be tokenised [$str]"
	fi
	mapfile -t pairs <<< "$out"

	for objkv in "${pairs[@]}"; do
		[ -n "$objkv" ] || continue

		if ! [[ "$objkv" =~ ^([[:alnum:]][_[:alnum:]]{0,64}[[:alnum:]])=(\'?[^\']+?\'?)?$ ]]; then
			check_result "$E_INVALID" "Invalid key value format [$objkv]"
		fi

		obj_key=${objkv%%=*} # strip everything after first  '=' char
		obj_val=${objkv#*=}  # strip everything before first '=' char
		declare -g $obj_key="$obj_val"

	done
}

# A record as our writers leave it, loaded without the PHP start a rebuild pays hundreds of times: ASCII, fields as
# RECORD_FIELD_RE reads them, no key twice, none protected. Anything else returns 1 for object-parser.php, which has
# the error messages. Split once at the quotes, so the time is linear in the record; and no regex: a caller's
# BASH_REMATCH survives the parse, and bash 5.2 cannot make it local.
_parse_object_kv_plain() {
	local _p _i _k _n _f=() _seen=' ' _keys=() _vals=()
	[[ $1 != *[![:ascii:]]* && $1 != *$'\n'* ]] || return 1
	[ -n "$1" ] || return 0
	_p=" ${SOURCE_CONF_PROTECTED//$'\n'/ } $RECORD_ONLY_PROTECTED "
	[ -n "${_p//[[:space:]]/}" ] || return 1
	# Parts alternate KEY= and value; a single trailing blank is a last part of its own.
	IFS=\' read -r -a _f <<< "$1"
	_n=${#_f[@]}
	if [[ $1 == *\' ]]; then
		((_n % 2 == 0)) || return 1
	elif ((_n % 2 == 1)) && [ "${_f[_n - 1]}" = ' ' ]; then
		((_n--))
	else
		return 1
	fi
	for ((_i = 0; _i < _n; _i += 2)); do
		_k=${_f[_i]}
		if ((_i > 0)); then
			[[ $_k == ' '* ]] || return 1
			_k=${_k# }
		fi
		[[ $_k == *= ]] || return 1
		_k=${_k%=}
		[[ $_k == [[:upper:]]* && $_k != *[![:upper:][:digit:]_]* ]] || return 1
		case "$_p$_seen" in *" $_k "*) return 1 ;; esac
		_seen+="$_k "
		_keys+=("$_k")
		_vals+=("${_f[_i + 1]}")
	done
	for _i in "${!_keys[@]}"; do
		printf -v "${_keys[_i]}" '%s' "${_vals[_i]}" 2> /dev/null || return 1
	done
}

# Check if a object string with key values pairs has the correct format and load it afterwards
_parse_object_kv_list() {
	local str check_status validated_output
	local IFS=$'\n'

	str=${@//$'\n'/ }
	_parse_object_kv_plain "$str" && return 0
	validated_output=$(SOURCE_CONF_PROTECTED="$SOURCE_CONF_PROTECTED $RECORD_ONLY_PROTECTED" \
		"$HESTIA_PHP" "$HESTIA/include/object-parser.php" row "$str")
	check_status=$?
	check_result "$check_status" "Invalid object format: ${str}" "$E_INVALID"
	eval "$validated_output"
}

# The records on stdin, validated in one PHP start instead of one per record; object_row_load N then loads
# row N as parse_object_kv_list would. All or nothing: a bad record aborts before the caller printed a line.
# One global array: nothing inside a loop over OBJECT_ROWS may call parse_object_kv_rows again.
parse_object_kv_rows() {
	local input out check_status
	OBJECT_ROWS=()
	input=$(cat)
	[ -n "$input" ] || return 0
	out=$(SOURCE_CONF_PROTECTED="$SOURCE_CONF_PROTECTED $RECORD_ONLY_PROTECTED" \
		"$HESTIA_PHP" "$HESTIA/include/object-parser.php" rows <<< "$input")
	check_status=$?
	if [ "$check_status" -ne 0 ]; then
		if [[ "$out" =~ ^[0-9]+$ ]]; then
			out=$(sed -n "${out}p" <<< "$input")
		else
			out=''
		fi
		check_result "$check_status" "Invalid object format: ${out}" "$E_INVALID"
	fi
	mapfile -t OBJECT_ROWS <<< "$out"
	OBJECT_ROWS=("${OBJECT_ROWS[@]#:}")
}

object_row_load() {
	eval "${OBJECT_ROWS[$1]}"
}

# QUOTE THE ARGUMENT. Both parsers are safe on what they receive, but an unquoted `$(grep...)` is
# split and GLOBBED before either sees a character: a record holding MIN='*' picks up any file named
# MIN='...' in the working directory, reachable wherever a customer chooses the directory a h-* runs
# in. Unquoted also collapses whitespace inside a value.
parse_object_kv_list() {
	_parse_object_kv_list "$@"
}

# Check if object is suspended
is_object_suspended() {
	if [ "$2" = 'USER' ]; then
		spnd=$(grep "^SUSPENDED='yes'" "$(_object_conf "$1")")
	else
		spnd=$(_object_lines "$1" "$2='$3'" | grep -E "(^| )SUSPENDED='yes'")
	fi
	if [ -z "$spnd" ]; then
		check_result "$E_UNSUSPENDED" "$(basename $1) $3 is not suspended"
	fi
}

# Check if object is unsuspended
is_object_unsuspended() {
	if [ $2 = 'USER' ]; then
		spnd=$(grep "^SUSPENDED='yes'" "$(_object_conf "$1")")
	else
		spnd=$(_object_lines "$1" "$2='$3'" | grep -E "(^| )SUSPENDED='yes'")
	fi
	if [ -n "$spnd" ]; then
		check_result "$E_SUSPENDED" "$(basename $1) $3 is suspended"
	fi
}

# Check if object value is empty
is_object_value_empty() {
	local varname="${4#\$}"
	_record_key_clear "$varname"
	str=$(_object_lines "$1" "$2='$3'")
	parse_object_kv_list "$str"
	value="${!varname}"
	if [ -n "$value" ] && [ "$value" != 'no' ]; then
		check_result "$E_EXISTS" "${4//$/}=$value already exists"
	fi
}

# Check if object value is empty
is_object_value_exist() {
	local varname="${4#\$}"
	_record_key_clear "$varname"
	str=$(_object_lines "$1" "$2='$3'")
	parse_object_kv_list "$str"
	value="${!varname}"
	if [ -z "$value" ] || [ "$value" = 'no' ]; then
		check_result "$E_NOTEXIST" "${4//$/}=$value doesn't exist"
	fi
}

# Panel convention: a secret arrives as the PATH of a /tmp file so it never enters argv. Value and
# path space overlap, so a password shaped like an existing /tmp path is read as that file. Only a
# plain file root or the sudo caller wrote is read, anything else there is refused rather than taken
# as the secret itself: /tmp is everyone's, and the first line of another's file is not a password.
# Directly in /tmp only: a directory on the way could be anyone's link, and the checks see the last part.
secret_file_read() {
	local -n _secret=$1
	[[ "$_secret" == /tmp/* ]] || return 0
	[ -e "$_secret" ] || [ -L "$_secret" ] || return 0
	if [[ "${_secret#/tmp/}" == */* ]] || [ -L "$_secret" ] || [ ! -f "$_secret" ] \
		|| ! [[ "$(stat -c %u -- "$_secret")" =~ ^(0|${SUDO_UID:--1})$ ]]; then
		check_result "$E_INVALID" "invalid $1 file :: not a plain file of root or the caller"
	fi
	_secret=$(head -n1 -- "$_secret")
}

is_password_valid() {
	secret_file_read password
	# chpasswd reads one account per line: a line break would set a second account's password.
	if [[ "$password" == *$'\n'* ]]; then
		check_result "$E_INVALID" "invalid password format :: it contains a line break"
	fi
}

is_hash_valid() {
	secret_file_read hash
}

# Check if directory is a symlink
is_dir_symlink() {
	if [[ -L "$1" ]]; then
		check_result "$E_FORBIDEN" "$1 directory is a symlink"
	fi
}

# The certificate's common name, from one place. Read out of `-text` it depends on how openssl spells
# a DN, and 3.5 dropped the spaces around the `=` (deb13 and ub26 broke, deb12 and ub24 did not).
# `-nameopt multiline` prints one attribute per line. Empty means no CN, which is a real state.
cert_common_name() {
	openssl x509 -noout -nameopt multiline -subject -in "$1" 2> /dev/null | sed -n 's/^ *commonName *= //p'
}

# Escape named variables IN PLACE for a JSON string literal, by name to avoid a subshell per field
# (a 300-domain listing would fork twelve thousand times). Emitters only and only last, since it
# destroys the raw value; emit with printf %s, or the shell splits and globs the escaped value.
json_escape() {
	local _n _v _c _out
	for _n in "$@"; do
		_v="${!_n}"
		_v="${_v//\\/\\\\}"
		_v="${_v//\"/\\\"}"
		_v="${_v//$'\t'/\\t}"
		_v="${_v//$'\r'/\\r}"
		_v="${_v//$'\n'/\\n}"
		# JSON forbids every raw control character, not just the three with a short form. Rare enough
		# to pay for a per-character loop only when one is present.
		if [[ "$_v" == *[$'\x01'-$'\x1f']* ]]; then
			_out=''
			while IFS= read -r -n1 -d '' _c; do
				if [[ "$_c" == [$'\x01'-$'\x1f'] ]]; then
					printf -v _c '\\u%04x' "'$_c"
				fi
				_out+="$_c"
			done < <(printf '%s' "$_v")
			_v="$_out"
		fi
		printf -v "$_n" '%s' "$_v"
	done
}

# _record_key_clear NAME: empty NAME before a single-key read, so a record without the key answers empty instead of
# with what the caller held. A protected name stays: no record can set it, and the caller still needs its PATH.
_record_key_clear() {
	[[ "$1" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || return 0
	case " ${SOURCE_CONF_PROTECTED//$'\n'/ } $RECORD_ONLY_PROTECTED " in *" $1 "*) return 0 ;; esac
	printf -v "$1" '%s' ''
}

# Get object value
get_object_value() {
	local varname="${4#\$}"
	_record_key_clear "$varname"
	object=$(_object_lines "$1" "$2='$3'")
	parse_object_kv_list "$object"
	value="${!varname}"
	echo "$value"
}

get_object_values() {
	parse_object_kv_list "$(_object_lines "$1" "$2='$3'")"
}

# record_load REG LINE: parse LINE after emptying the keys the record before it under REG set, so a loop that loads
# record after record never keeps a key one of them lacks at the previous one's value. What the command set itself
# before the first load stays. Name REG with a leading underscore: no record key can, so no record can rewrite it.
record_load() {
	local -n _rl_reg="$1"
	local _rl_k IFS=$' \t\n'
	for _rl_k in $_rl_reg; do printf -v "$_rl_k" '%s' ''; done
	_rl_reg=''
	parse_object_kv_list "$2"
	_rl_reg=$(record_keys "$2")
}

# Update object value
update_object_value() {
	# all helpers local: the escaped $old must never leak into a caller's $old
	local row lnr object varname old new
	row=$(_object_rows "$1" "$2='$3'")
	row=${row%%$'\n'*}
	lnr=${row%%:*}
	# sed without an address edits every line: with a value of the key still in scope, every record would take it.
	[[ "$lnr" =~ ^[0-9]+$ ]] || return 1
	object=${row#*:}
	parse_object_kv_list "$object"
	varname="${4#\$}"
	old="${!varname}"
	# The old value becomes a sed BRE pattern, so every metacharacter must be escaped or '[SPAM]'
	# silently never matches.
	old=$(echo "$old" | sed -e 's/\\/\\\\/g' -e 's/&/\\&/g' -e 's/\//\\\//g' \
		-e 's/\[/\\[/g' -e 's/\]/\\]/g' -e 's/\./\\./g' -e 's/\^/\\^/g' -e 's/\$/\\$/g')
	new=$(echo "$5" | sed -e 's/\\/\\\\/g' -e 's/&/\\&/g' -e 's/\//\\\//g')
	record_sed "$lnr s/${4//$/}='${old//\*/\\*}'/${4//$/}='${new//\*/\\*}'/g" "$(_object_conf "$1")"
}

# Add object key
add_object_key() {
	local row lnr object new
	row=$(_object_rows "$1" "$2='$3'")
	lnr=$(echo "$row" | cut -f 1 -d ':')
	object=$(echo "$row" | sed "s/^$lnr://")
	# sed without an address edits EVERY line, so a lookup that found nothing would inject the key
	# into every record in the file.
	if [[ -z "$lnr" || -z "$5" ]]; then
		return 1
	fi
	# By field, not by text: a key that is a SUFFIX of one present (LIST and DIR_LIST) or a value ending in KEY=
	# would otherwise count as present, or take the new field. Present already, or no BEFORE: nothing to do.
	record_rewrite new "$object" insert "$4" "$5"
	case $? in
		1) return 1 ;;
		2 | 3) return 0 ;;
	esac
	new=$(echo "$new" | sed -e 's/\\/\\\\/g' -e 's/&/\\&/g' -e 's/\//\\\//g')
	record_sed "$lnr s/.*/$new/" "$(_object_conf "$1")"
}

# Literal match on the full keys_zone prefix: a dot in the domain is a regex wildcard, so a.b.com
# would take aXb.com's zone, and a vhost still referencing it breaks nginx -t box-wide.
remove_pool_zone() {
	local conf="$1" domain="$2"
	[ -e "$conf" ] || return 0
	grep -vF "keys_zone=${domain}:" "$conf" > "$conf.tmp" || true
	mv -f "$conf.tmp" "$conf"
}

# Literal line removal for the account-keyed mail files; widening the localpart charset would
# silently under-escape a sed pattern. Owner and mode are copied onto the rewrite, or a root:root
# passwd (dovecot:mail) cuts dovecot off from auth.
remove_line_by_prefix() {
	local file="$1" prefix="$2"
	[ -e "$file" ] || return 0
	awk -v p="$prefix" 'index($0, p) != 1' "$file" > "$file.tmp"
	chown --reference="$file" "$file.tmp" 2> /dev/null
	chmod --reference="$file" "$file.tmp" 2> /dev/null
	mv -f "$file.tmp" "$file"
}

# Same, keyed by the whole line: fwd_only holds one bare account per line, so a prefix match on
# john.doe would also take john.doex.
remove_exact_line() {
	local file="$1" line="$2"
	[ -e "$file" ] || return 0
	awk -v p="$line" '$0 != p' "$file" > "$file.tmp"
	chown --reference="$file" "$file.tmp" 2> /dev/null
	chmod --reference="$file" "$file.tmp" 2> /dev/null
	mv -f "$file.tmp" "$file"
}

# Drops every queue job whose last word is the user, compared as text: a name is no pattern.
remove_user_queue_jobs() {
	local file="$1" user="$2"
	[ -e "$file" ] || return 0
	awk -v u="$user" '$NF != u' "$file" > "$file.tmp"
	chown --reference="$file" "$file.tmp" 2> /dev/null
	chmod --reference="$file" "$file.tmp" 2> /dev/null
	mv -f "$file.tmp" "$file"
}

# Search values are flags, and "*" means "any": the field is there, whatever it holds. Literal like every other
# accessor; a name is refused all the same, since one record is get_object_value's job.
search_objects() {
	local pat="$2='$3'"
	case "$3" in
		'*') pat="$2='" ;;
		*.*) check_result "$E_INVALID" "search_objects takes flag values, not names (got '$3')" ;;
	esac
	OLD_IFS="$IFS"
	IFS=$'\n'
	if [ -f "$(_object_conf "$1")" ]; then
		for line in $(_object_lines "$1" "$pat"); do
			_record_key_clear "$4"
			parse_object_kv_list "$line"
			echo "${!4}"
		done
	fi
	IFS="$OLD_IFS"
}

# Get user value
# The user's ftp sub-accounts: listed in a web record and sharing the user's uid. A name prefix would
# also match a customer called <user>_x, and a restored record can name any account.
user_ftp_accounts() {
	local line n uid ftp_names
	uid=$(id -u "$user" 2> /dev/null) || return 0
	[ -e "$USER_DATA/web.conf" ] || return 0
	while IFS= read -r line; do
		[[ "$line" =~ (^|\ )FTP_USER=\'([^\']*)\' ]] || continue
		IFS=: read -ra ftp_names <<< "${BASH_REMATCH[2]}"
		for n in "${ftp_names[@]}"; do
			[ -n "$n" ] && [ "$(id -u "$n" 2> /dev/null)" = "$uid" ] && echo "$n"
		done
	done < "$USER_DATA/web.conf"
	return 0
}

# The secondary user (h-add-user-alias) lives in alias.conf, one line of KEY='VALUE' fields.
user_alias_value() { # KEY
	local f="$USER_DATA/alias.conf" line
	[ -f "$f" ] && [ ! -L "$f" ] || return 0
	read -r line < "$f"
	[[ "$line" =~ (^|\ )$1=\'([^\']*)\' ]] && echo "${BASH_REMATCH[2]}"
	return 0
}

# VALUE is a name, a crypt hash or a date: none carries a quote.
user_alias_set() { # KEY VALUE
	local f="$USER_DATA/alias.conf" line='' tmp
	[[ "$2" != *"'"* ]] || return 1
	[ ! -L "$f" ] || return 1
	[ -f "$f" ] && read -r line < "$f"
	if [[ "$line" =~ (^|\ )$1=\'[^\']*\' ]]; then
		line=${line/"${BASH_REMATCH[0]}"/"${BASH_REMATCH[1]}$1='$2'"}
	else
		line="${line:+$line }$1='$2'"
	fi
	tmp=$(mktemp "$USER_DATA/.alias.XXXXXX") || return 1
	printf '%s\n' "$line" > "$tmp" && chmod 660 "$tmp" && mv -f "$tmp" "$f" || {
		rm -f "$tmp"
		return 1
	}
}

# The secondary account, only with the user's prefix, uid and home: a restored record can name any account, and the
# uid alone also fits the user and its FTP accounts (their homes lie deeper).
user_alias_account() {
	local name uid
	name=$(user_alias_value NAME)
	[[ "$name" == "${user}_"?* ]] || return 0
	uid=$(id -u "$user" 2> /dev/null) || return 0
	[ "$(id -u "$name" 2> /dev/null)" = "$uid" ] || return 0
	[ "$(getent passwd "$name" | cut -d : -f 6)" = "$HOMEDIR/$user" ] && echo "$name"
	return 0
}

# A second name on the user's uid and home, nologin like an FTP account. No subordinate range, as in h-add-user.
user_alias_account_add() { # NAME
	/usr/sbin/useradd "$1" -K SUB_UID_COUNT=0 -K SUB_GID_COUNT=0 -s "$(which nologin)" -o \
		-u "$(id -u "$user")" -g "$(id -g "$user")" -G hestia-users,hestia-alias -M -d "$HOMEDIR/$user" > /dev/null 2>&1
}

# The group and the sshd block that keep a secondary user to its own key file; a box updated from before has neither
# until its first secondary user.
user_alias_sshd_ensure() {
	getent group hestia-alias > /dev/null 2>&1 || groupadd hestia-alias || return 1
	grep -qx '# Hestia secondary user keys' /etc/ssh/sshd_config 2> /dev/null && [ -d "$USER_ALIAS_KEYS" ] && return 0
	"$BIN/h-add-sys-sftp-jail" > /dev/null 2>&1
}

# The user whose secondary user NAME is, nothing for none. By the records and the uid, never by the name's prefix: an
# FTP account is called <user>_<name> as well.
user_alias_owner() { # NAME
	local f u
	[ -n "$1" ] || return 0
	for f in "$CONF_DIR"/users/*/alias.conf; do
		[ -e "$f" ] || continue
		u=${f%/alias.conf}
		u=${u##*/}
		[ "$(user=$u USER_DATA=$CONF_DIR/users/$u user_alias_account)" = "$1" ] && echo "$u" && return 0
	done
	return 0
}

# Every second name on the user's uid: the FTP accounts and the secondary user.
user_second_accounts() {
	user_ftp_accounts
	user_alias_account
}

get_user_value() {
	grep "^${1//$/}=" $USER_DATA/user.conf | head -1 | awk -F "'" '{print $2}'
}

# Update user value in user.conf
update_user_value() {
	key="${2//$/}"
	# A line break ends the text of sed's c and runs the rest as sed commands, e among them; the others break the record.
	case "$3" in
		*\'* | *\"* | *\\* | *\`* | *$'\n'*)
			check_result "$E_INVALID" "invalid value for $key: a quote, backslash, backtick or line break cannot be stored"
			return "$E_INVALID"
			;;
	esac
	lnr=$(grep -m 1 -n "^$key='" $CONF_DIR/users/$1/user.conf | cut -f 1 -d ':')
	if [ -n "$lnr" ]; then
		# 'c' rewrites any line, the last included, and unlike 's' has no delimiter a value could
		# contain. A delete+insert loses the last line: the file is then $lnr-1 long, so inserting
		# before $lnr addresses past EOF and writes nothing.
		record_sed "${lnr}c\\$key='${3}'" "$CONF_DIR/users/$1/user.conf"
	else
		# The key is not in the record: nothing was written, and the caller has to say so.
		return 1
	fi
}

# Is a locale generated? locale -a spells the codeset "utf8", a name like en_US.UTF-8 does not.
locale_present() {
	local want
	want=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/utf-8$/utf8/')
	[ -n "$want" ] || return 1
	locale -a 2> /dev/null | tr '[:upper:]' '[:lower:]' | grep -qxF "$want"
}

# Ubuntu's images ship without it: no locale.gen, no locale-gen, no update-locale (#1157).
locales_install() {
	[ -f /etc/locale.gen ] && command -v update-locale > /dev/null && return 0
	dpkg --configure -a > /dev/null 2>&1
	DEBIAN_FRONTEND=noninteractive apt-get -y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::="--force-confold" \
		install locales > /dev/null 2>&1
}

# A UTF-8 locale by name. Only /etc/locale.gen counts: Debian's locale-gen ignores a name argument and returns 0.
locale_generate() {
	local name=$1 re
	locale_present "$name" && return 0
	locales_install || return 1
	re=${name//./\\.}
	if grep -qE "^#[[:space:]]*${re} UTF-8[[:space:]]*\$" /etc/locale.gen; then
		sed -i -E "s/^#[[:space:]]*(${re} UTF-8)[[:space:]]*\$/\1/" /etc/locale.gen || return 1
	elif ! grep -qE "^${re} UTF-8" /etc/locale.gen; then
		echo "$name UTF-8" >> /etc/locale.gen || return 1
	fi
	locale-gen > /dev/null 2>&1
	locale_present "$name"
}
# rc 0 offered, 1 not, 2 the list is unusable: an empty reference set must not turn every account to en.
# Asked of languages.json, not of the catalog directories: an update reads it after the overlay while
# the catalogs of a dropped language are still on disk (#1160).
language_offered() {
	local list="$HESTIA/web/locale/languages.json"
	[ "$1" = en ] && return 0
	jq -e 'type == "object" and length > 0' "$list" > /dev/null 2>&1 || return 2
	[[ "$1" == *_locale ]] && return 1
	jq -e --arg l "$1" 'has($l)' "$list" > /dev/null 2>&1
}

# Every non-empty LANGUAGE the panel does not offer, as "<user> <lang>", "-" for the box default.
# An empty value is left alone: the panel reads it as en already.
languages_unlisted() {
	local conf lang
	language_offered ""
	[ $? -eq 2 ] && return 2
	lang=$(grep -m1 "^LANGUAGE=" "$HESTIA/conf/hestia.conf" 2> /dev/null | cut -d "'" -f 2)
	[ -n "$lang" ] && ! language_offered "$lang" && echo "- $lang"
	for conf in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$conf" ] || continue
		lang=$(grep -m1 "^LANGUAGE=" "$conf" | cut -d "'" -f 2)
		[ -n "$lang" ] && ! language_offered "$lang" && echo "$(basename "$(dirname "$conf")") $lang"
	done
	return 0
}

# Update building block (#1160): moves every account and the box default off a dropped language.
language_fallback_apply() {
	local who lang out rc=0
	out=$(languages_unlisted) || return 1
	while read -r who lang; do
		[ -n "$who" ] || continue
		if [ "$who" = - ]; then
			$BIN/h-change-sys-language en > /dev/null 2>&1 || rc=1
		else
			$BIN/h-change-user-language "$who" en > /dev/null 2>&1 || rc=1
		fi
	done <<< "$out"
	return $rc
}

# Increase user counter
increase_user_value() {
	key="${2//$/}"
	factor="${3-1}"
	conf="$CONF_DIR/users/$1/user.conf"
	old=$(grep -m 1 "^$key='" "$conf" | cut -f 2 -d \')
	# Arithmetic evaluates a value such as a[$(cmd)]; a counter is digits or nothing.
	[[ "$old" =~ ^[0-9]*$ ]] || return 1
	new=$((${old:-0} + factor))
	record_sed "s/^$key='$old'/$key='$new'/" "$conf"
}

# Decrease user counter
decrease_user_value() {
	key="${2//$/}"
	factor="${3-1}"
	conf="$CONF_DIR/users/$1/user.conf"
	old=$(grep -m 1 "^$key='" "$conf" | cut -f 2 -d \')
	[[ "$old" =~ ^[0-9]*$ ]] || return 1
	new=$((${old:-0} - factor))
	[ "$new" -ge 0 ] || new=0
	record_sed "s/^$key='$old'/$key='$new'/" "$conf"
}

# Notify user
send_notice() {
	topic=$1
	notice=$2

	if [ "$notify" = 'yes' ]; then
		# Second writer of notifications.conf, so NOTICE (rendered via x-html) is sanitized here too
		# or it is an XSS bypass. %quote% keeps the record intact.
		topic=$(record_value_encode "$topic")
		notice=$(record_value_encode "$("$HESTIA_PHP" "$HESTIA/include/sanitize_html.php" "$notice")")

		touch $USER_DATA/notifications.conf
		chmod 660 $USER_DATA/notifications.conf

		time_n_date=$(date +'%T %F')
		time=$(echo "$time_n_date" | cut -f 1 -d \ )
		date=$(echo "$time_n_date" | cut -f 2 -d \ )

		nid=$(grep "NID=" $USER_DATA/notifications.conf | cut -f 2 -d \')
		nid=$(echo "$nid" | sort -n | tail -n1)
		if [ -n "$nid" ]; then
			nid="$((nid + 1))"
		else
			nid=1
		fi

		str="NID='$nid' TOPIC='$topic' NOTICE='$notice' TYPE='$type'"
		str="$str ACK='no' TIME='$time' DATE='$date'"

		echo "$str" >> $USER_DATA/notifications.conf

		if [ -z "$(grep NOTIFICATIONS $USER_DATA/user.conf)" ]; then
			sed -i "s/^TIME/NOTIFICATIONS='yes'\nTIME/g" $USER_DATA/user.conf
		else
			update_user_value "$user" '$NOTIFICATIONS' "yes"
		fi
	fi
}

# Recalculate U_DISK value
recalc_user_disk_usage() {
	u_usage=0
	if [ -f "$USER_DATA/web.conf" ]; then
		usage=$(record_sum_field "$USER_DATA/web.conf" U_DISK)
		d=$(grep "U_DISK_WEB='" $USER_DATA/user.conf | cut -f 2 -d \')
		sed -i "s/U_DISK_WEB='$d'/U_DISK_WEB='$usage'/g" $USER_DATA/user.conf
		u_usage=$((u_usage + usage))
	fi

	if [ -f "$USER_DATA/mail.conf" ]; then
		usage=$(record_sum_field "$USER_DATA/mail.conf" U_DISK)
		d=$(grep "U_DISK_MAIL='" $USER_DATA/user.conf | cut -f 2 -d \')
		sed -i "s/U_DISK_MAIL='$d'/U_DISK_MAIL='$usage'/g" $USER_DATA/user.conf
		u_usage=$((u_usage + usage))
	fi

	if [ -f "$USER_DATA/db.conf" ]; then
		usage=$(record_sum_field "$USER_DATA/db.conf" U_DISK)
		d=$(grep "U_DISK_DB='" $USER_DATA/user.conf | cut -f 2 -d \')
		sed -i "s/U_DISK_DB='$d'/U_DISK_DB='$usage'/g" $USER_DATA/user.conf
		u_usage=$((u_usage + usage))
	fi
	usage=$(grep -m 1 'U_DISK_DIRS=' $USER_DATA/user.conf | cut -f 2 -d "'")
	u_usage=$((u_usage + usage))
	old=$(grep "U_DISK='" $USER_DATA/user.conf | cut -f 2 -d \')
	sed -i "s/U_DISK='$old'/U_DISK='$u_usage'/g" $USER_DATA/user.conf
}

# Recalculate U_BANDWIDTH value
recalc_user_bandwidth_usage() {
	usage=$(record_sum_field "$USER_DATA/web.conf" U_BANDWIDTH)
	old=$(grep "U_BANDWIDTH='" $USER_DATA/user.conf | cut -f 2 -d \')
	sed -i "s/U_BANDWIDTH='$old'/U_BANDWIDTH='$usage'/g" $USER_DATA/user.conf
}

# Sort cron jobs by id
sort_cron_jobs() {
	sort -n -k 2 -t \' $USER_DATA/cron.conf > $USER_DATA/cron.tmp
	mv -f $USER_DATA/cron.tmp $USER_DATA/cron.conf
}

# Sync cronjobs with system cron
sync_cron_jobs() {
	# Captured before any record is read: the parser sets globals, and these steer root's chown.
	local _user="$user" crontab line
	source_conf "$USER_DATA/user.conf"
	if [ -e "/var/spool/cron/crontabs" ]; then
		crontab="/var/spool/cron/crontabs/$_user"
	else
		crontab="/var/spool/cron/$_user"
	fi

	if [ -e "$crontab" ]; then
		rm -f "$crontab"
	fi

	touch "$crontab"

	if [ "$CRON_REPORTS" = 'yes' ]; then
		echo "MAILTO=$CONTACT" > "$crontab"
		echo 'CONTENT_TYPE="text/plain; charset=utf-8"' >> "$crontab"
	else
		echo 'MAILTO=""' > "$crontab"
	fi

	# read -r, or a backslash in a stored command is eaten as an escape.
	while read -r line; do
		# Clear the record fields first: a skipped or half line would otherwise inherit the one before.
		JOB='' MIN='' HOUR='' DAY='' MONTH='' WDAY='' CMD='' SUSPENDED='' TIME='' DATE=''
		[ -n "$line" ] || continue
		# Skipped, never parsed: the parser would abort the run, or a foreign key would set root's target.
		if ! cron_record_safe "$line"; then
			echo "Warning: $_user cron.conf has a line the reader cannot trust, skipped" >&2
			continue
		fi
		parse_object_kv_list "$line"
		if [ "$SUSPENDED" = 'no' ]; then
			# Decode the command alone: decoding the whole line rewrites text that was never encoded.
			printf '%s %s %s %s %s %s\n' "$MIN" "$HOUR" "$DAY" "$MONTH" "$WDAY" \
				"$(record_value_decode "$CMD")" >> "$crontab"
		fi
	done < "$USER_DATA/cron.conf"
	chown "$_user:$_user" "$crontab"
	chmod 600 "$crontab"
}

# The one hestia crontab, rendered here so a second copy cannot drift from it. The renewal time is
# drawn per write, which happens only where there is no file to preserve it from.
system_crontab_write() {
	local _dst='/var/spool/cron/crontabs/hestia' _tmp _min _hour
	# Arithmetic, not a pipeline into `head`: the old form could only produce a minute of 00-55.
	_min=$((RANDOM % 60))
	_hour=$((RANDOM % 7 + 1))
	mkdir -p /var/spool/cron/crontabs || return 1
	# A killed run leaves its temp; cron ignores it, but it would pile up unseen.
	rm -f /var/spool/cron/crontabs/.hestia.* 2> /dev/null || true
	_tmp="/var/spool/cron/crontabs/.hestia.$$"
	{
		# One language for every job below: a word match against a program's output must not
		# depend on the box.
		echo "LC_ALL=C"
		echo "MAILTO=\"\""
		echo "CONTENT_TYPE=\"text/plain; charset=utf-8\""
		echo "*/2 * * * * sudo $HESTIA/bin/h-update-sys-queue restart"
		echo "10 00 * * * sudo $HESTIA/bin/h-update-sys-queue daily"
		echo "15 02 * * * sudo $HESTIA/bin/h-update-sys-queue disk"
		echo "10 00 * * * sudo $HESTIA/bin/h-update-sys-queue traffic"
		echo "30 03 * * * sudo $HESTIA/bin/h-update-sys-queue webstats"
		echo "*/5 * * * * sudo $HESTIA/bin/h-update-sys-queue backup"
		echo "10 05 * * * sudo $HESTIA/bin/h-backup-users"
		echo "20 00 * * * sudo $HESTIA/bin/h-update-user-stats"
		echo "*/5 * * * * sudo $HESTIA/bin/h-update-sys-rrd"
		echo "$_min $_hour * * * sudo $HESTIA/bin/h-update-letsencrypt-ssl"
		# Sets UPDATE_AVAILABLE for the panel once a day; downloads nothing. Through bin/, because
		# the sudo grant ends there and a line pointing at update.sh itself is refused (#1091).
		echo "$_min 04 * * * sudo $HESTIA/bin/h-check-sys-update"
		echo "45 03 * * * sudo $HESTIA/bin/h-delete-mail-forward-bounces"
		# Keep in step with ptr_check_cron_apply in include/helper.sh, which adds it on an update.
		echo "50 03 * * * sudo $HESTIA/bin/h-check-sys-ip-ptr"
	} > "$_tmp" || return 1
	chmod 600 "$_tmp" && chown hestia:hestia "$_tmp" || {
		rm -f "$_tmp"
		return 1
	}
	# Rename, never truncate: with fs.protected_regular=2 and the sticky, group-writable crontabs
	# directory, opening the file for writing is EACCES even for root. rename is not subject to that.
	mv -f "$_tmp" "$_dst"
}

# The periodic repair, in /etc/cron.d and NOT in the hestia crontab: a deleted crontab would take the
# line that restores it along with it. Daily at 04:40, where nothing else runs, because a week
# without a crontab is a week without queue processing. Root directly; not reachable from the panel.
system_repair_cron_write() {
	local _dst='/etc/cron.d/hestia-repair' _tmp
	_tmp=$(mktemp "/etc/cron.d/.hestia-repair.XXXXXX") || return 1
	# Same language pin as the hestia crontab, so the pair carries one policy and not half of one.
	{
		echo "LC_ALL=C"
		echo "40 04 * * * root $HESTIA/bin/h-repair-sys-config repair"
		# After the PBS backups: a suspend-mode snapshot costs the guest a few seconds every night.
		echo "00 07 * * * root /usr/sbin/ntpdate -s pool.ntp.org"
	} > "$_tmp" || {
		rm -f "$_tmp"
		return 1
	}
	# cron REFUSES a group- or world-writable file in /etc/cron.d and says so only in its log
	# ("INSECURE MODE"), which is how the hestia-ssl fallback once ran nowhere.
	chmod 644 "$_tmp" && chown root:root "$_tmp" || {
		rm -f "$_tmp"
		return 1
	}
	mv -f "$_tmp" "$_dst"
}

# Validates Local part email and mail alias
is_localpart_format_valid() {
	if [ ${#1} -eq 1 ]; then
		if ! [[ "$1" =~ ^[[:alnum:]]$ ]]; then
			check_result "$E_INVALID" "invalid $2 format :: $1"
		fi
	else
		if [ -n "$3" ]; then
			maxlenght=$(($3 - 2))
			# Allow leading and trailing special characters by adjusting the regex
			if ! [[ "$1" =~ ^[[:alnum:]_.-][[:alnum:]_.-]{0,$maxlenght}[[:alnum:]_.-]$ ]]; then
				check_result "$E_INVALID" "invalid $2 format :: $1"
			fi
		else
			# Allow leading and trailing special characters by adjusting the regex
			if ! [[ "$1" =~ ^[[:alnum:]_.-][[:alnum:]_.-]{0,28}[[:alnum:]_.-]$ ]]; then
				check_result "$E_INVALID" "invalid $2 format :: $1"
			fi
		fi
	fi
	# The name is a directory under the customer's mail dir (`..` is its parent) and an argument to grep and rm.
	if [[ "$1" == [.-]* ]] || [[ "$1" == *. ]] || [[ "$1" == *..* ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
	if [ "$1" != "${1//[^[:ascii:]]/}" ]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# Username / ftp username format validator
is_user_format_valid() {
	if [ ${#1} -eq 1 ]; then
		if ! [[ "$1" =~ ^^[[:alnum:]]$ ]]; then
			check_result "$E_INVALID" "invalid $2 format :: $1"
		fi
	else
		if [ -n "$3" ]; then
			maxlenght=$(($3 - 2))
			if ! [[ "$1" =~ ^[[:alnum:]][-._[:alnum:]]{0,$maxlenght}[[:alnum:]]$ ]]; then
				check_result "$E_INVALID" "invalid $2 format :: $1"
			fi
		else
			if ! [[ "$1" =~ ^[[:alnum:]][-._[:alnum:]]{0,28}[[:alnum:]]$ ]]; then
				check_result "$E_INVALID" "invalid $2 format :: $1"
			fi
		fi
	fi
	if [ "$1" != "${1//[^[:ascii:]]/}" ]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi

	local why
	if [[ "$FROM_V_ADD_USER" == "true" ]]; then
		name_rules_load
		if why=$(new_user_name_refusal "$1"); then
			check_result "$E_INVALID" "$2 name '$1' $why"
		fi
	fi
}

# The name rules sit in helper.sh, which the install wizard loads before main.sh can run. Missing, a refusal would
# read as no refusal, so this stops instead.
name_rules_load() {
	declare -F new_user_name_refusal login_name_reserved_reason > /dev/null && return 0
	# shellcheck source=/usr/local/hestia/include/helper.sh
	source "$HESTIA/include/helper.sh"
	declare -F new_user_name_refusal login_name_reserved_reason > /dev/null \
		|| check_result "$E_NOTEXIST" "include/helper.sh carries no login name rules"
}

# The list is in include/helper.sh; callers still check passwd/group themselves.
is_login_name_reserved() {
	local why
	name_rules_load
	if why=$(login_name_reserved_reason "$1"); then
		check_result "$E_INVALID" "${2:-user} name '$1' $why"
	fi
	return 0
}

# Domain format validator
is_domain_format_valid() {
	object_name=${2-domain}
	# ~ starts an nginx server_name regex, : is no part of a host name.
	exclude='[][!@#$^&*()+={},<>?_/\\"|'\''`;%~:[:space:]]'
	if [[ $1 =~ $exclude ]] \
		|| [[ $1 =~ ^[0-9]+$ ]] \
		|| [[ $1 =~ \.\. ]] \
		|| [[ $1 =~ ^- ]] \
		|| [[ $1 =~ -$ ]] \
		|| [[ $1 =~ ^\. ]] \
		|| [[ $1 =~ \.$ ]] \
		|| [[ $1 =~ \.- ]] \
		|| [[ $1 =~ -\. ]] \
		|| [[ "$1" = "www" ]]; then
		check_result "$E_INVALID" "invalid $object_name format :: $1"
	fi
	is_no_new_line_format "$1"
}

# A spam list sender pattern: user@dom, *@dom, dom or *.dom, where dom has a dot. The list holds lsearch keys, so ':'
# is out as well.
spam_sender_pattern_ok() { # PATTERN
	local lpart='*' dpart=${1#\*.} exclude='[][!@#$^&*()+={},<>?_/\\"|'\''`;%:[:space:]]'
	if [[ "$1" == *@* ]]; then
		lpart=${1%%@*}
		dpart=${1#*@}
	fi
	[ "$lpart" = '*' ] || [[ "$lpart" =~ ^[a-z0-9._+-]+$ ]] || return 1
	[[ "$dpart" == ?*.?* ]] || return 1
	! [[ "$dpart" =~ $exclude || "$dpart" =~ \.\.|^[.-]|[.-]$|\.-|-\. ]]
}

# The file exim reads for a spam list: the record's entries that pass as patterns, and a planted link is replaced, not
# followed.
spam_list_write() { # FILE COMMA_LIST
	local entry out='' entries
	rm -f "$1"
	IFS=, read -r -a entries <<< "$2"
	for entry in "${entries[@]}"; do
		spam_sender_pattern_ok "$entry" && out+="$entry"$'\n'
	done
	[ -n "$out" ] || return 0
	printf '%s' "$out" > "$1"
	chown -h "${MAIL_USER:-Debian-exim}:mail" "$1"
	chmod 660 "$1"
}

# Alias forman validator
is_alias_format_valid() {
	local object _list
	IFS=, read -ra _list <<< "$1"
	for object in "${_list[@]}"; do
		exclude='[][!@#$^&()+={},<>?_/\\"|'\''`;%~:[:space:]]'
		if [[ $object =~ $exclude ]] \
			|| [[ $object =~ \.\. ]] \
			|| [[ $object =~ ^- ]] \
			|| [[ $object =~ -$ ]] \
			|| [[ $object =~ ^\. ]] \
			|| [[ $object =~ \.$ ]] \
			|| [[ $object =~ \.- ]] \
			|| [[ $object =~ -\. ]]; then
			check_result "$E_INVALID" "invalid alias format :: $object"
		fi
		if [[ "$object" =~ [*] ]] && ! [[ "$object" =~ ^[*]\..* ]]; then
			check_result "$E_INVALID" "invalid alias format :: $object"
		fi
	done
}

# Address family by CONTENT, never by path or field, so a rename cannot change the answer. Echoes
# 4, 6, or nothing, and callers treat empty as "skip". Here rather than in ip.sh because the
# web-model consumers need it without sourcing ip.sh.
ip_family() {
	case "$1" in
		*:*) echo 6 ;;
		*) [[ "$1" =~ ^((25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)(\.|$)){4}$ ]] && echo 4 ;;
	esac
	return 0
}

is_ip_format_valid() {
	object_name=${2-ip}
	valid=$($HESTIA_PHP -r '$ip=$argv[1]; echo (filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_IPV4) ? 0 : 1);' "$1")
	if [ "$valid" -ne 0 ]; then
		check_result "$E_INVALID" "invalid $object_name :: $1"
	fi
}

# IPv6 format validator
is_ipv6_format_valid() {
	object_name=${2-ipv6}
	valid=$($HESTIA_PHP -r '$ip=$argv[1]; echo (filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_IPV6) ? 0 : 1);' "$1")
	if [ "$valid" -ne 0 ]; then
		check_result "$E_INVALID" "invalid $object_name :: $1"
	fi
}

# Silent predicate, exit status only. The validator below refuses AND logs, so probing with it wrote
# an [Error 2] line on every successful domain add. Named unlike it on purpose: one asks, one refuses.
looks_like_ip46() {
	[ "$($HESTIA_PHP -r '$ip=$argv[1]; echo (filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_IPV4 | FILTER_FLAG_IPV6) ? 0 : 1);' "$1")" = 0 ]
}

# The box's IPv4 as the outside sees it, for traffic from source address $1 when given; nothing and rc 1 when
# the responder fails or answers anything but a public address. Keep tools/ip-responder on docs in step.
public_ipv4() {
	local a src=()
	[ -n "${1-}" ] && src=(--interface "$1")
	a=$(curl -fsLm5 --retry 2 --retry-max-time 15 --retry-all-errors --ipv4 "${src[@]}" https://ip.hestiare.com/ 2> /dev/null) || return 1
	[ "$($HESTIA_PHP -r 'echo filter_var($argv[1], FILTER_VALIDATE_IP,
		FILTER_FLAG_IPV4 | FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE) ? 0 : 1;' -- "$a")" = 0 ] || return 1
	printf '%s\n' "$a"
}

# Field $2 (prefsrc|dev) of the route the kernel picks towards the internet for family $1 (4|6): the address the
# box speaks from and its NIC, so what a new object defaults to. Empty without such a route.
sys_main_route() {
	local dst=8.8.8.8
	[ "$1" = 6 ] && dst=2606:4700:4700::1111
	ip -"$1" -j route get "$dst" 2> /dev/null | jq -r --arg f "$2" '.[0][$f] // empty' 2> /dev/null || true
}

# NAT of IP record $1 to $2 (empty clears), only when it differs: the change command rewrites the records naming it.
nat_set() {
	local cur
	cur=$(sed -n "s/^NAT='\([^']*\)'.*/\1/p" "$CONF_DIR/ips/$1" | head -n1)
	[ "$cur" = "$2" ] || "$BIN/h-change-sys-ip-nat" "$1" "$2" > /dev/null 2>&1
}

is_ip46_format_valid() {
	if ! looks_like_ip46 "$1"; then
		check_result "$E_INVALID" "invalid IP format :: $1"
	fi
}

# One parser for all three families, because three copies drifted: only the v4 one got the mask
# hardened, and that is the one nothing calls. A mask is an unsigned integer in its family's range,
# so ctype_digit does both bounds at once; "x/" carries no mask but is not the same as "x". No leading zero: nft reads
# /08 as octal and refuses it, and takes /064 silently as /52.
# filter_var alone decides the address; an extra pattern rejects nothing it accepts.
# A guard accepts only the literal 0, so an error text from php refuses; a filter drops only on the literal 1.
_is_cidr_valid() {
	$HESTIA_PHP -r '$p = explode("/", $argv[1]);
		if (count($p) > 2) { echo 1; exit; }
		$v4 = (bool) filter_var($p[0], FILTER_VALIDATE_IP, FILTER_FLAG_IPV4);
		$v6 = (bool) filter_var($p[0], FILTER_VALIDATE_IP, FILTER_FLAG_IPV6);
		$fam = $argv[2];
		if (!($fam === "46" ? ($v4 || $v6) : ($fam === "4" ? $v4 : $v6))) { echo 1; exit; }
		if (count($p) === 1) { echo 0; exit; }
		$m = $p[1];
		echo (ctype_digit($m) && ($m === "0" || $m[0] !== "0") && (int) $m <= ($v4 ? 32 : 128)) ? 0 : 1;' -- "$1" "$2"
}

is_ipv4_cidr_format_valid() {
	object_name=${2-ip}
	if [ "$(_is_cidr_valid "$1" 4)" != 0 ]; then
		check_result "$E_INVALID" "invalid $object_name :: $1"
	fi
}

# Either family. Bans accept both since the firewall carries a v6 set per jail; the single-family
# validators stay for the places that genuinely mean one family (an IP object, a NAT address).
is_ip_cidr_format_valid() {
	object_name=${2-ip}
	if [ "$(_is_cidr_valid "$1" 46)" != 0 ]; then
		check_result "$E_INVALID" "invalid $object_name :: $1"
	fi
}

is_ipv6_cidr_format_valid() {
	object_name=${2-ipv6}
	if [ "$(_is_cidr_valid "$1" 6)" != 0 ]; then
		check_result "$E_INVALID" "invalid $object_name :: $1"
	fi
}

is_netmask_format_valid() {
	object_name=${2-netmask}
	valid=$($HESTIA_PHP -r '$netmask=$argv[1]; echo (preg_match("/^(128|192|224|240|248|252|254|255)\.(0|128|192|224|240|248|252|254|255)\.(0|128|192|224|240|248|252|254|255)\.(0|128|192|224|240|248|252|254|255)/", $netmask) ? 0 : 1);' "$1")
	if [ "$valid" -ne 0 ]; then
		check_result "$E_INVALID" "invalid $object_name :: $1"
	fi
}

# Proxy extension list: joined into the regex of an nginx location, so plain names only.
is_extention_format_valid() {
	local ext_list='^[A-Za-z0-9_-]+(,[A-Za-z0-9_-]+)*$'
	if ! [[ "$1" =~ $ext_list ]] || [ ${#1} -ge 400 ]; then
		check_result "$E_INVALID" "invalid proxy extension list :: $1"
	fi
}

# Number format validator
is_number_format_valid() {
	object_name=${2-number}
	if ! [[ "$1" =~ ^[0-9]+$ ]]; then
		check_result "$E_INVALID" "invalid $object_name format :: $1"
	fi
}

# Cache lifetime, verbatim into an nginx fragment: nginx refuses a time beyond its range, so the bound is a year.
is_cache_duration_format_valid() {
	local n=${1%[smd]}
	if ! [[ "$1" =~ ^[1-9][0-9]{0,7}[smd]$ ]]; then
		check_result "$E_INVALID" "invalid duration format :: $1"
	fi
	case $1 in
		*m) n=$((n * 60)) ;;
		*d) n=$((n * 86400)) ;;
	esac
	[ "$n" -le 31536000 ] || check_result "$E_INVALID" "duration $1 exceeds a year"
}

# Autoreply format validator
is_autoreply_format_valid() {
	if [ 10240 -le ${#1} ]; then
		check_result "$E_INVALID" "invalid autoreply format :: $1"
	fi
}

# Boolean format validator
is_boolean_format_valid() {
	if [ "$1" != 'yes' ] && [ "$1" != 'no' ]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# Refresh IPset format validator
is_refresh_ipset_format_valid() {
	if [ "$1" != 'load' ] && [ "$1" != 'yes' ] && [ "$1" != 'no' ]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# Addresses and networks, both families: the common deny list rejects colon and slash, so nothing v6
# could ever be stored. An empty list is legal, since switching the feature off writes one.
is_ip_list_format_valid() {
	local list="$1" name="${2-ip list}" entry
	local -a entries
	is_no_new_line_format "$list"
	[ ${#list} -lt 400 ] || check_result "$E_INVALID" "invalid $name format :: $list"
	IFS=',' read -ra entries <<< "$list"
	for entry in "${entries[@]}"; do
		# OUTER whitespace only, like the panel: stripping inner spaces would store "192.168.1. 0/24",
		# which the matcher can never hit
		entry="${entry#"${entry%%[![:space:]]*}"}"
		entry="${entry%"${entry##*[![:space:]]}"}"
		[ -z "$entry" ] && continue
		is_ip_cidr_format_valid "$entry" "$name"
	done
}

# The rules both validators share; SPACES yes lets single inner spaces through. First and last character by class,
# so a name may start or end in a letter like é under C.UTF-8, never in a symbol, an emoji or a control character.
_common_format_ok() { # VALUE SPACES
	local v="$1"
	local exclude="[!|#|$|^|&|(|)|+|=|{|}|:|<|>|?|/|\|\"|'|;|%|\`]"
	[[ "$v" =~ $exclude ]] && return 1
	[ "${#v}" -lt 400 ] || return 1
	[[ "$v" == *@* && "${#v}" -gt 1 ]] && return 1
	[[ "$v" == *'*'* && "$v" != *'*.'* && "$v" != '*' ]] && return 1
	case "$v" in *..* | *--* | *__*) return 1 ;; esac
	if [ "$2" = yes ]; then
		[[ "$v" == *[$'\t\n\r\v\f']* || "$v" == ' '* || "$v" == *' ' || "$v" == *'  '* ]] && return 1
		[ -z "$v" ] || [[ "${v:0:1}" == [[:alnum:]] && "${v: -1}" == [[:alnum:]] ]]
	else
		[[ "$v" == *' '* ]] && return 1
		[ -z "$v" ] || [[ "${v:0:1}" == [[:alnum:]_*@] && "${v: -1}" == [[:alnum:]_*@.] ]]
	fi
}

is_common_format_valid() {
	_common_format_ok "$1" no || check_result "$E_INVALID" "invalid $2 format :: $1"
	is_no_new_line_format "$1"
}

# For fields that need spaces: a name, a comment.
is_common_format_spaces_valid() {
	_common_format_ok "$1" yes || check_result "$E_INVALID" "invalid $2 format :: $1"
}

is_no_new_line_format() {
	if [[ "$1" == *$'\n'* ]]; then
		check_result "$E_INVALID" "invalid value :: contains a line break"
	fi
}

# A restore selector: empty, '*', 'no'/'yes', or a comma list of object names. CLOSED character set,
# never a deny list, because the value is spliced into a queue line bash runs as root. Space is in
# (a home entry can be "my documents"), TAB is not: tar prints it escaped in the listing the restore
# matches against, so such a selector would silently select nothing.
is_selector_format_valid() {
	# In a variable: an unquoted space inside [[ =~ ]] would split the pattern into two words.
	local _re='^[-._,* [:alnum:]]+$'
	if [ -n "$1" ] && ! [[ "$1" =~ $_re ]]; then
		check_result "$E_INVALID" "invalid $2 format :: only letters, digits, spaces and - . _ , * are allowed"
	fi
}

is_string_format_valid() {
	# Deny list: the `|` are literal members, not separators. Dropping them drops | too.
	exclude="[!|#|$|^|&|(|)|+|=|{|}|:|<|>|?|/|\|\"|'|;|%|\`]"
	if [[ "$1" =~ $exclude ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
	is_no_new_line_format "$1"
}

# TOPIC is one field in the single-line notifications.conf record: reject CR/LF, cap length.
is_notification_topic_valid() {
	if [[ "$1" == *$'\n'* ]] || [[ "$1" == *$'\r'* ]]; then
		check_result "$E_INVALID" "invalid topic format :: line breaks are not allowed"
	fi
	if [ ${#1} -gt 255 ]; then
		check_result "$E_INVALID" "invalid topic format :: too long"
	fi
}

# NOTICE is HTML-sanitized elsewhere; here just guard the single-line conf format (CR/LF, length).
is_notification_notice_valid() {
	if [[ "$1" == *$'\n'* ]] || [[ "$1" == *$'\r'* ]]; then
		check_result "$E_INVALID" "invalid notice format :: line breaks are not allowed"
	fi
	if [ ${#1} -gt 4000 ]; then
		check_result "$E_INVALID" "invalid notice format :: too long"
	fi
}
is_cron_command_valid_format() {
	if [[ ! "$1" =~ ^[^\`]*?$ ]]; then
		check_result "$E_INVALID" "Invalid cron command format"
	fi
	# A crontab CMD field is a single line, so an embedded newline would inject an extra entry
	# (GHSA-5fpv). Semicolons stay legal; they are ordinary in cron commands.
	is_no_new_line_format "$1"
}
# Database format validator
is_database_format_valid() {
	# Deny list: the `|` are literal members, not separators. Dropping them drops | too.
	exclude="[!|@|#|$|^|&|*|(|)|+|=|{|}|:|,|<|>|?|/|\|\"|'|;|%|\`| ]"
	# Whitespace and control characters too: pgsql takes the name unquoted.
	if [[ "$1" =~ $exclude ]] || [[ "$1" =~ [[:space:][:cntrl:]] ]] || [ 64 -le ${#1} ]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
	is_no_new_line_format "$1"
}

# Date format validator
is_date_format_valid() {
	if ! [[ "$1" =~ ^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$ ]]; then
		check_result "$E_INVALID" "invalid date format :: $1"
	fi
}

# is_record_path_valid PATH BASE NAME: PATH is BASE or below it, and what it adds comes from a closed set. Records and
# server configs take the path as it is, and the customer names the directories. BASE is built from checked names only.
is_record_path_valid() {
	record_path_ok "$1" "$2" \
		|| check_result "$E_INVALID" "invalid $3 :: below $2 only letters, digits and ._/+@~- are allowed"
}

record_path_ok() {
	local _tail
	[ "$1" != "$2" ] || return 0
	_tail="${1#"$2"/}"
	[ "$_tail" != "$1" ] && [[ "$_tail" =~ ^[[:alnum:]._/+@~-]+$ ]] && [ "$_tail" = "${_tail//[^[:ascii:]]/}" ]
}

# A backup host's remote path, relative or absolute: it lands in the BPATH record field and, unquoted, in the remote
# ftp, sftp and rclone commands. Non-ASCII letters pass, they always worked there; a blank never did.
is_backup_path_format_valid() {
	local a="${1//[^[:ascii:]]/}"
	[ -n "$1" ] && [[ "$a" =~ ^[[:alnum:]._/+@~-]*$ ]] \
		|| check_result "$E_INVALID" "invalid path :: only letters, digits and ._/+@~- are allowed"
}

# A name in a record's comma list (UDIR): the same set without the slash.
is_record_list_item() {
	[[ "$1" =~ ^[[:alnum:]._+@~-]+$ ]] && [ "$1" = "${1//[^[:ascii:]]/}" ]
}

# Database user validator
is_dbuser_format_valid() {
	# Deny list: the `|` are literal members, not separators. Dropping them drops | too.
	exclude="[!|@|#|$|^|&|*|(|)|+|=|{|}|:|,|<|>|?|/|\|\"|'|;|%|\`| ]"
	if [ 33 -le ${#1} ]; then
		check_result "$E_INVALID" "mysql username can be up to 32 characters long"
	fi
	if [[ "$1" =~ $exclude ]] || [[ "$1" =~ [[:space:][:cntrl:]] ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
	is_no_new_line_format "$1"
}

# DNS record type validator
is_dns_type_format_valid() {
	is_valid=$(
		$HESTIA_PHP -- "$1" << 'EOPHP'
	<?php
	$type = $argv[1];
	$known_types = array("A","AAAA","NS","CNAME","MX","TXT","SRV","DNSKEY",
	"KEY","IPSECKEY","PTR","SPF","TLSA","CAA","DS");
	echo in_array($type, $known_types, true) ? "0" : "1";
EOPHP
	)
	if [ "$is_valid" -ne 0 ]; then
		check_result "$E_INVALID" "invalid dns record type format :: $1"
	fi
}

# Email format validator
is_email_format_valid() {
	if [[ ! "$1" =~ ^[A-Za-z0-9._%+-]+@[[:alnum:].-]+\.[A-Za-z]{2,63}$ ]]; then
		if [[ ! "$1" =~ ^[A-Za-z0-9._%+-]+@[[:alnum:].-]+\.(xn--)[[:alnum:]]{2,63}$ ]]; then
			check_result "$E_INVALID" "invalid email format :: $1"
		fi
	fi
}

# Firewall action validator
is_fw_action_format_valid() {
	if [ "$1" != "ACCEPT" ] && [ "$1" != 'DROP' ]; then
		check_result "$E_INVALID" "invalid action format :: $1"
	fi
}

# Firewall protocol validator
is_fw_protocol_format_valid() {
	if [ "$1" != "ICMP" ] && [ "$1" != 'UDP' ] && [ "$1" != 'TCP' ]; then
		check_result "$E_INVALID" "invalid protocol format :: $1"
	fi
}

# Firewall port validator. By value, not by character: nft rejects 70000 or 1-2-3, and one such record
# makes every later render fail.
is_fw_port_format_valid() {
	local -a parts
	local p lo hi
	[ "$1" = '0' ] && return 0
	if [ "${#1}" -gt 78 ]; then
		check_result "$E_INVALID" "invalid port format and/or more than 78 chars used :: $1"
	fi
	IFS=, read -r -a parts <<< "$1"
	[[ "$1" =~ (^,|,$|,,) ]] || [ "${#parts[@]}" -eq 0 ] && check_result "$E_INVALID" "invalid port format :: $1"
	for p in "${parts[@]}"; do
		if ! [[ "$p" =~ ^([1-9][0-9]{0,4})([-:]([1-9][0-9]{0,4}))?$ ]]; then
			check_result "$E_INVALID" "invalid port format :: $1"
		fi
		lo="${BASH_REMATCH[1]}"
		hi="${BASH_REMATCH[3]:-$lo}"
		if [ "$lo" -gt 65535 ] || [ "$hi" -gt 65535 ] || [ "$lo" -gt "$hi" ]; then
			check_result "$E_INVALID" "invalid port format :: $1"
		fi
	done
}

# DNS record id validator
is_id_format_valid() {
	if ! echo "$1" | grep -qE '^[1-9][0-9]{0,}$'; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# Integer validator
is_int_format_valid() {
	if ! [[ "$1" =~ ^[0-9]+$ ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# Interface validator
is_interface_format_valid() {
	nic_names="$(ip -d -j link show | jq -r '.[] | if .link_type == "loopback" then empty else .ifname, if .altnames then .altnames[] else empty end end')"
	# An empty value would match the one empty line of a box without a non-loopback interface.
	if [ -z "$1" ] || ! grep -qxF -- "$1" <<< "$nic_names"; then
		check_result "$E_INVALID" "invalid interface format :: $1"
	fi
}

# IP status validator
is_ip_status_format_valid() {
	case "$1" in
		shared | dedicated) ;;
		*) check_result "$E_INVALID" "invalid status format :: $1" ;;
	esac
}

# Comment validator
is_comment_format_valid() {
	# A space, not [[:space:]]: a line break or a tab would end up in the record line.
	if ! [[ "$1" =~ ^[[:alnum:]][[:alnum:]\ ._-]{0,64}[[:alnum:]]$ ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# Cron validator
# Cron tokens only, so a quote, a space or a key= never matches. Names only in wday and month, as
# vixie cron has them; the arithmetic after the regex checks bounds and order of the numeric parts.
cron_field_valid() {
	local value="$1" field="$2" floor=0 limit=59 names='' part a b parts=()
	case "$field" in
		hour) limit=23 ;;
		day) floor=1 limit=31 ;;
		month) floor=1 limit=12 names='jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec' ;;
		wday) limit=7 names='sun|mon|tue|wed|thu|fri|sat' ;;
	esac
	# A lowercased copy, not nocasematch: that shopt is global and an abort would not restore it.
	local lc="${value,,}"
	local atom="[0-9]{1,2}"
	[ -n "$names" ] && atom="($atom|$names)"
	local elem="($atom(-$atom)?|\\*)"
	local term="$elem(/[1-9][0-9]?)?" # step >=1; /0 never matches
	[[ $lc =~ ^$term(,$term)*$ ]] || return 1
	# read, not `for part in $lc`: an unquoted * would glob to filenames.
	IFS=',' read -ra parts <<< "$lc"
	for part in "${parts[@]}"; do
		part="${part%%/*}"
		[ "$part" = '*' ] && continue
		if [[ $part =~ ^([0-9]{1,2})-([0-9]{1,2})$ ]]; then
			a=$((10#${BASH_REMATCH[1]})) b=$((10#${BASH_REMATCH[2]}))
			[ "$a" -ge "$floor" ] && [ "$b" -le "$limit" ] && [ "$a" -le "$b" ] || return 1
		elif [[ $part =~ ^([0-9]{1,2})$ ]]; then
			a=$((10#${BASH_REMATCH[1]}))
			[ "$a" -ge "$floor" ] && [ "$a" -le "$limit" ] || return 1
		fi
	done
	return 0
}

is_cron_format_valid() {
	cron_field_valid "$1" "$2" || check_result "$E_INVALID" "invalid $2 format :: $1"
}

is_object_name_format_valid() {
	if ! [[ "$1" =~ ^[-\ ._[:alnum:]]{0,50}$ ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}
# Name validator
is_name_format_valid() {
	# Deny list: the `|` are literal members, not separators. Dropping them drops | too.
	exclude="['|\"|<|>]"
	if [[ "$1" =~ $exclude ]]; then
		check_result "$E_INVALID" "Invalid $2 contains qoutes (\" or ') :: $1"
	fi
	is_no_new_line_format "$1"
}

# Object validator
is_object_format_valid() {
	if ! [[ "$1" =~ ^[[:alnum:]][-._[:alnum:]]{0,64}[[:alnum:]]$ ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# For a new chain only: fw_set_id turns a dash into _ in some of the places that spell its sets, so nft refuses every
# render, and the add commands grep the name as a regex. Check and delete keep the wider check, so an old one can go.
is_chain_format_valid() {
	if ! [[ "$1" =~ ^[A-Za-z0-9_]{1,64}$ ]]; then
		check_result "$E_INVALID" "invalid chain format :: $1 (letters, digits and _ only)"
	fi
}

# A remote host: a name OR a bare address, the name form has no colon.
is_host46_format_valid() {
	case "$1" in
		*:*) is_ipv6_format_valid "$1" "${2-host}" ;;
		*) is_object_format_valid "$1" "${2-host}" ;;
	esac
}

# A host for a URL or an ssh-style host:path: a v6 literal needs brackets, or its colons read as the
# port separator. NOT for expect (Tcl) or the ftp client; see include/backup.sh.
url_host() {
	case "$1" in
		*:*) echo "[$1]" ;;
		*) echo "$1" ;;
	esac
}

# Role validator
is_role_valid() {
	if ! [[ "$1" =~ ^admin$|^user$ ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

# Password validator
is_password_format_valid() {
	if [ "${#1}" -lt '6' ]; then
		check_result "$E_INVALID" "invalid password format :: shorter than 6 characters"
	fi
}
# Curated login-shell allowlist, one source for the panel and the validator. rssh is gone from
# Debian since bullseye and would select a missing binary that silently acts like nologin;
# screen, tmux, dash and rbash are out too. Existing off-list shells are kept, not offered.
HESTIA_SHELL_ALLOWLIST="nologin jailbash bash sh"

# The effective shells: allowlist as intersected with /etc/shells, one basename per line, ladder
# order. nologin is emitted unconditionally, being every new user's default shell, so it stays
# assignable even before /etc/shells is seeded.
list_allowed_shells() {
	local allow
	for allow in $HESTIA_SHELL_ALLOWLIST; do
		if [ "$allow" = 'nologin' ]; then
			echo 'nologin'
		elif grep -qE "/${allow}\$" /etc/shells 2> /dev/null; then
			echo "$allow"
		fi
	done
}

# A shell name from a package or a record to its /etc/shells path. Off the allowlist, or not in
# /etc/shells, it becomes nologin; the answer starts with / so the banner of /etc/shells never is it.
resolve_login_shell() {
	local name="$1" path c
	# A here-string, not a pipe: grep -q leaves early, and under FPM (SIGPIPE ignored) the next echo logged a write error.
	grep -qxF -- "$name" <<< "$(list_allowed_shells)" || name='nologin'
	path=$(grep -w -- "$name" /etc/shells | grep -m1 '^/')
	# Picked by existence, not spelling: usrmerge decides which of the two paths is real.
	if [ -z "$path" ]; then
		for c in /usr/sbin/nologin /sbin/nologin; do
			[ -x "$c" ] && path="$c" && break
		done
	fi
	echo "$path"
}

# shell must be one of the curated, /etc/shells-backed login shells
is_format_valid_shell() {
	local shell
	shell=$(basename -- "$1")
	if ! grep -qxF -- "$shell" <<< "$(list_allowed_shells)"; then
		echo "Error: shell $1 is not valid"
		log_event "$E_INVALID" "$EVENT"
		exit $E_INVALID
	fi
}

# A DNS label, lowercase as HestiaCP writes it. A test without side effects, for the rebuild that must not abort.
dkim_selector_ok() {
	[[ "$1" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]
}

# Service name validator
is_service_format_valid() {
	if ! [[ "$1" =~ ^[[:alnum:]][-._[:alnum:]]{0,64}$ ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

is_hash_format_valid() {
	if ! [[ "$1" =~ ^[[:alnum:]|\:|\=|_|-]{1,80}$ ]]; then
		check_result "$E_INVALID" "invalid $2 format :: $1"
	fi
}

is_key_algo_format_valid() {
	[[ "$1" =~ ^(rsa|ecdsa-256|ecdsa-384)$ ]] || check_result "$E_INVALID" "invalid key_algo format :: $1"
}

# Validates by VARIABLE NAME: the name is both the type and the variable read via ${!name}, so a
# rename changes which check runs and the name is part of the interface. An UNSET variable is a hard
# error, or a typo silently disables a check; a declared-but-empty one stays a legitimate skip.
is_format_valid() {
	for arg_name in "$@"; do
		if ! declare -p "$arg_name" > /dev/null 2>&1; then
			check_result "$E_INVALID" "internal: is_format_valid '$arg_name' names no variable - check for a rename or typo"
		fi
		arg="${!arg_name}"
		if [ -n "$arg" ]; then
			case $arg_name in
				account) is_localpart_format_valid "$arg" "$arg_name" '64' ;;
				action) is_fw_action_format_valid "$arg" ;;
				active) is_boolean_format_valid "$arg" 'active' ;;
				aliases) is_alias_format_valid "$arg" ;;
				alias) is_alias_format_valid "$arg" ;;
				antispam) is_boolean_format_valid "$arg" 'antispam' ;;
				antivirus) is_boolean_format_valid "$arg" 'antivirus' ;;
				autoreply) is_autoreply_format_valid "$arg" ;;
				backup) is_object_format_valid "$arg" 'backup' ;;
				backups) is_boolean_format_valid "$arg" 'backups' ;;
				charset) is_object_format_valid "$arg" "$arg_name" ;;
				charsets) is_common_format_valid "$arg" 'charsets' ;;
				chain) is_object_format_valid "$arg" 'chain' ;;
				comment) is_comment_format_valid "$arg" 'comment' ;;
				cron_command) is_cron_command_valid_format "$arg" ;;
				database) is_database_format_valid "$arg" 'database' ;;
				day) is_cron_format_valid "$arg" $arg_name ;;
				delay) is_int_format_valid "$arg" 'delay' ;;
				dbpass) is_password_format_valid "$arg" ;;
				dbuser) is_dbuser_format_valid "$arg" 'dbuser' ;;
				dkim) is_boolean_format_valid "$arg" 'dkim' ;;
				dkim_size) [[ "$arg" =~ ^(1024|2048|4096)$ ]] || check_result "$E_INVALID" "invalid dkim_size :: $arg (1024, 2048 or 4096)" ;;
				dkim_selector) dkim_selector_ok "$arg" || check_result "$E_INVALID" "invalid dkim_selector :: $arg (a-z, 0-9 and inner hyphens, up to 63)" ;;
				domain) is_domain_format_valid "$arg" ;;
				dom_alias) is_alias_format_valid "$arg" ;;
				email) is_email_format_valid "$arg" ;;
				email_forward) is_email_format_valid "$arg" ;;
				exp) is_date_format_valid "$arg" ;;
				extentions) is_extention_format_valid "$arg" ;;
				format) is_type_valid 'plain json shell' "$arg" ;;
				ftp_password) is_password_format_valid "$arg" ;;
				ftp_user) is_user_format_valid "$arg" "$arg_name" ;;
				hash) is_hash_format_valid "$arg" "$arg_name" ;;
				host) is_object_format_valid "$arg" "$arg_name" ;;
				host46) is_host46_format_valid "$arg" "$arg_name" ;;
				hour) is_cron_format_valid "$arg" $arg_name ;;
				id) is_id_format_valid "$arg" 'id' ;;
				iface) is_interface_format_valid "$arg" ;;
				ip) is_ip_format_valid "$arg" ;;
				ipv6) is_ipv6_format_valid "$arg" ;;
				ip46) is_ip46_format_valid "$arg" ;;
				ip_cidr) is_ip_cidr_format_valid "$arg" ;;
				ipv4_cidr) is_ipv4_cidr_format_valid "$arg" ;;
				ipv6_cidr) is_ipv6_cidr_format_valid "$arg" ;;
				ip_name) is_domain_format_valid "$arg" 'IP name' ;;
				ip_status) is_ip_status_format_valid "$arg" ;;
				job) is_int_format_valid "$arg" 'job' ;;
				key) is_common_format_valid "$arg" "$arg_name" ;;
				key_algo) is_key_algo_format_valid "$arg" ;;
				malias) is_localpart_format_valid "$arg" "$arg_name" '64' ;;
				max_db) is_int_format_valid "$arg" 'max db' ;;
				min) is_cron_format_valid "$arg" $arg_name ;;
				month) is_cron_format_valid "$arg" $arg_name ;;
				name) is_name_format_valid "$arg" "name" ;;
				nat_ip) is_ip_format_valid "$arg" ;;
				netmask) is_netmask_format_valid "$arg" 'netmask' ;;
				newid) is_int_format_valid "$arg" 'id' ;;
				notice) is_notification_notice_valid "$arg" ;;
				ns1) is_domain_format_valid "$arg" 'ns1' ;;
				ns2) is_domain_format_valid "$arg" 'ns2' ;;
				ns3) is_domain_format_valid "$arg" 'ns3' ;;
				ns4) is_domain_format_valid "$arg" 'ns4' ;;
				ns5) is_domain_format_valid "$arg" 'ns5' ;;
				ns6) is_domain_format_valid "$arg" 'ns6' ;;
				ns7) is_domain_format_valid "$arg" 'ns7' ;;
				ns8) is_domain_format_valid "$arg" 'ns8' ;;
				object) is_object_name_format_valid "$arg" 'object' ;;
				package) is_object_format_valid "$arg" "$arg_name" ;;
				password) is_password_format_valid "$arg" ;;
				bpath) is_backup_path_format_valid "$arg" ;;
				priority) is_int_format_valid $arg ;;
				port) is_int_format_valid "$arg" 'port' ;;
				port_ext) is_fw_port_format_valid "$arg" ;;
				protocol) is_fw_protocol_format_valid "$arg" ;;
				proxy_ext) is_extention_format_valid "$arg" ;;
				quota) is_int_format_valid "$arg" 'quota' ;;
				rate) is_int_format_valid "$arg" 'rate' ;;
				record) is_common_format_valid "$arg" 'record' ;;
				reject) is_boolean_format_valid "$arg" 'reject' ;;
				restart) is_restart_format_valid "$arg" 'restart' ;;
				role) is_role_valid "$arg" 'role' ;;
				rtype) is_dns_type_format_valid "$arg" ;;
				rule) is_int_format_valid "$arg" "rule id" ;;
				service) is_service_format_valid "$arg" "$arg_name" ;;
				soa) is_domain_format_valid "$arg" 'SOA' ;;
				#missing command: is_format_valid_shell
				shell) is_format_valid_shell "$arg" ;;
				ssl_dir) is_folder_exists "$arg" "$arg_name" ;;
				stats_pass) is_password_format_valid "$arg" ;;
				stats_user) is_user_format_valid "$arg" "$arg_name" ;;
				template) is_object_format_valid "$arg" "$arg_name" ;;
				theme) is_common_format_valid "$arg" "$arg_name" ;;
				topic) is_notification_topic_valid "$arg" ;;
				ttl) is_int_format_valid "$arg" 'ttl' ;;
				user) is_user_format_valid "$arg" $arg_name ;;
				wday) is_cron_format_valid "$arg" $arg_name ;;
				value) is_common_format_valid "$arg" $arg_name ;;
			esac
		fi
	done
}

is_folder_exists() {
	if [ ! -d "$1" ]; then
		check_result "$E_NOTEXIST" "folder $1 does not exist"
	fi
}

# Domain argument formatting
format_domain() {
	if [[ "$domain" = *[![:ascii:]]* ]]; then
		if [[ "$domain" =~ [[:upper:]] ]]; then
			domain=$(echo "$domain" | sed 's/[[:upper:]].*/\L&/')
		fi
	else
		if [[ "$domain" =~ [[:upper:]] ]]; then
			domain=$(echo "$domain" | tr '[:upper:]' '[:lower:]')
		fi
	fi
	if [[ "$domain" =~ ^www\..* ]]; then
		domain=$(echo "$domain" | sed -e "s/^www.//")
	fi
	if [[ "$domain" =~ .*\.$ ]]; then
		domain=$(echo "$domain" | sed -e "s/[.]*$//g")
	fi
	if [[ "$domain" =~ ^\. ]]; then
		domain=$(echo "$domain" | sed -e "s/^[.]*//")
	fi
	# Remove white spaces
	domain=$(echo "$domain" | sed 's/^[ \t]*//;s/[ \t]*$//')
}

# Always the twin of $domain as format_domain left it. Seeded unconditionally: a surviving raw
# argument like `www.other.com` makes every duplicate guard check a name no record carries, while
# record and vhost are created under the stripped name, another customer's.
format_domain_idn() {
	domain_idn=$domain
	if [[ "$domain_idn" = *[![:ascii:]]* ]]; then
		domain_idn=$(idn2 --quiet $domain_idn)
		# Empty, every path built from it names the parent directory instead.
		[ -n "$domain_idn" ] || check_result "$E_INVALID" "$domain cannot be converted to punycode"
	fi
}

# Records are UTF-8 whatever locale the caller brings; under C idn2 cannot read them and prints nothing.
idn2() { LC_ALL=C.UTF-8 command idn2 "$@"; }

# public_resolvers: the servers to ask when the answer must be public DNS. systemd-resolved answers some names itself
# (a name in /etc/hosts, the own hostname, an own address without a PTR), so behind its stub only its uplinks count.
# Empty when none is known; callers then fall back to the system resolver or ask nothing.
public_resolvers() {
	local f=/etc/resolv.conf
	grep -qE '^nameserver[[:space:]]+127\.0\.0\.5[34]([[:space:]]|$)' "$f" 2> /dev/null \
		&& f=/run/systemd/resolve/resolv.conf
	awk '$1 == "nameserver" && $2 !~ /^127\.0\.0\.5[34]$/ { print $2 }' "$f" 2> /dev/null
}

# public_dig ARGS: dig as public DNS answers, through public_resolvers in turn until one answers (rc 0, and NOERROR or
# NXDOMAIN where the output carries a status); the system resolver when none is known. The last output either way.
public_dig() {
	local s out='' rc=1
	local -a servers
	mapfile -t servers < <(public_resolvers)
	[ "${#servers[@]}" -gt 0 ] || servers=('')
	for s in "${servers[@]}"; do
		out=$(timeout 5 dig ${s:+"@$s"} "$@" 2> /dev/null)
		rc=$?
		[ "$rc" = 0 ] || continue
		[[ "$out" != *"status: "* || "$out" == *"status: NOERROR"* || "$out" == *"status: NXDOMAIN"* ]] && break
		rc=1
	done
	[ -z "$out" ] || printf '%s\n' "$out"
	return "$rc"
}

# Punycode for an IDN name, an ASCII name as it is.
name_idn() { # NAME
	if [[ "$1" = *[![:ascii:]]* ]]; then
		idn2 --quiet "$1"
	else
		printf '%s\n' "$1"
	fi
}

format_aliases() {
	if [ -n "$aliases" ] && [ "$aliases" != 'none' ]; then
		# Whitespace runs as one blank and none at the ends, what an unquoted echo gave, without its glob.
		aliases=$(printf '%s' "$aliases" | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//' \
			| tr '[:upper:]' '[:lower:]' | tr ',' '\n')
		aliases=$(echo "$aliases" | sed -e "s/\.$//" | sort -u)
		aliases=$(echo "$aliases" | tr -s '.')
		aliases=$(echo "$aliases" | sed -e "s/[.]*$//g")
		aliases=$(echo "$aliases" | sed -e "s/^[.]*//")
		aliases=$(echo "$aliases" | sed -e "/^$/d")
		aliases=$(echo "$aliases" | tr '\n' ',' | sed -e "s/,$//")
	fi
}

is_restart_format_valid() {
	# 'now' is the restart.pipe's own grammar: every h-restart-* queues itself as "$SCRIPT now" under
	# SCHEDULED_RESTART, and the queue swallows errors, so rejecting it kills every queued restart
	# silently. It means run immediately and do not requeue.
	if [ -n "$1" ]; then
		if [ "$1" != 'yes' ] && [ "$1" != 'no' ] && [ "$1" != 'ssl' ] && [ "$1" != 'reload' ] && [ "$1" != 'updatessl' ] && [ "$1" != "scheduled" ] && [ "$1" != 'now' ]; then
			check_result "$E_INVALID" "invalid $2 format :: $1"
		fi
	fi
}

check_backup_conditions() {
	# Checking load average
	local cores
	cores=$(grep -c '^processor' /proc/cpuinfo)
	la=$(awk -F'[. ]' '{print $1}' /proc/loadavg)
	# i=0
	while [ "$la" -ge "$cores" ]; do
		echo -e "$(date "+%F %T") Load Average $la"
		sleep 60
		la=$(awk -F'[. ]' '{print $1}' /proc/loadavg)
	done
}

multiphp_count() {
	$BIN/h-list-sys-php plain | wc -l
}

multiphp_versions() {
	local -a php_versions_list
	local php_ver
	if [ "$(multiphp_count)" -gt 0 ]; then
		for php_ver in $($BIN/h-list-sys-php plain); do
			[ ! -d "/etc/php/$php_ver/fpm/pool.d/" ] && continue
			php_versions_list+=($php_ver)
		done
		echo "${php_versions_list[@]}"
	fi
}

multiphp_default_version() {
	local sys_phpversion bin
	# The default update-alternatives set, read off the link rather than by starting PHP to ask.
	bin=$(readlink -f "$(command -v php)")
	if [[ ${bin##*/} =~ ^php([0-9]+\.[0-9]+)$ ]]; then
		sys_phpversion=${BASH_REMATCH[1]}
	else
		sys_phpversion=$(php -r "echo substr(phpversion(),0,3);")
	fi

	# Fall back to the newest php that actually has fpm installed.
	if [ ! -d "/etc/php/$sys_phpversion/fpm/pool.d/" ]; then
		local all_versions="$(multiphp_versions)"
		if [ -n "$all_versions" ]; then
			sys_phpversion="${all_versions##*\ }"
		fi
	fi

	echo "$sys_phpversion"
}

# php_ini_path [VERSION]: the ONE php.ini the panel edits, the fpm one of a customer version (default: the
# system default); rc 1 and no output for anything else. A find over /etc/php took cli, cgi and the panel's
# own pool as well, and a save copied one file over all of them (#1144).
php_ini_path() {
	local v="${1:-$(multiphp_default_version)}"
	printf '%s\n' "${SYS_CONFIG_PHP:-$("$BIN/h-list-sys-php" plain)}" | grep -qxF -- "$v" || return 1
	[ -f "/etc/php/$v/fpm/php.ini" ] || return 1
	echo "/etc/php/$v/fpm/php.ini"
}

php_ini_version() { # PATH from php_ini_path
	local v="${1#/etc/php/}"
	echo "${v%%/*}"
}

# sys_config_path KEY: the one file the server config editor offers under KEY, for h-open-fs-config and
# h-change-sys-service-config alike. rc 1: KEY is not offered. rc 2: its component yields no single existing file.
sys_config_path() {
	local p
	case "$1" in
		apache2) p=/etc/apache2/apache2.conf ;;
		cron) p=/etc/crontab ;;
		exim4) p=/etc/exim4/exim4.conf.template ;;
		fail2ban)
			# The admin's own file, never rendered by us: absent until the first save creates it.
			[ -d /etc/fail2ban/jail.d ] || return 2
			echo /etc/fail2ban/jail.local
			return 0
			;;
		hestia) p=/var/spool/cron/crontabs/hestia ;;
		ssh) p=/etc/ssh/sshd_config ;;
		nginx | proftpd | clamd) p=$(sys_config_lister "$1" config_path) ;;
		mysql | mariadb) p=$(sys_config_lister mysql config_path) ;;
		postgresql) p=$(sys_config_lister pgsql config_path) ;;
		postgresql-hba) p=$(sys_config_lister pgsql pg_hba_path) ;;
		dovecot) p=$(sys_config_lister dovecot config_path) ;;
		dovecot-[1-8]) p=$(sys_config_lister dovecot "config_path${1#dovecot-}") ;;
		php) p=$(php_ini_path) || return 2 ;;
		php-?*) p=$(php_ini_path "${1#php-}") || return 2 ;;
		*) return 1 ;;
	esac
	# A lister answering with nothing, two lines or a relative path contributes nothing.
	case "$p" in /*) ;; *) return 2 ;; esac
	[ "$(printf '%s\n' "$p" | wc -l)" -eq 1 ] && [ -f "$p" ] || return 2
	echo "$p"
}

sys_config_lister() {
	declare -gA SYS_CONFIG_FIELD
	[ -n "${SYS_CONFIG_FIELD["$1"]-}" ] || sys_config_fill "$1"
	echo "${SYS_CONFIG_FIELD["$1/$2"]-}"
}

# One lister run and one jq per lister, jq alone costs 30 ms a start. A value travels as JSON text, so one that
# holds a newline stays a single line and fails the file test instead of splitting into two paths.
sys_config_fill() {
	local k v
	declare -gA SYS_CONFIG_FIELD
	SYS_CONFIG_FIELD["$1"]='read'
	while IFS=$'\t' read -r k v; do
		[ -n "$k" ] || continue
		v=${v#\"}
		SYS_CONFIG_FIELD["$1/$k"]=${v%\"}
	done < <("$BIN/h-list-sys-$1-config" json 2> /dev/null | jq -r '.CONFIG // {} | to_entries[] | "\(.key)\t\(.value | tojson)"' 2> /dev/null)
}

# For whoever asks every key: the listers once here, not once per subshell.
sys_config_preload() {
	local l
	for l in nginx proftpd clamd mysql pgsql dovecot; do sys_config_fill "$l"; done
	SYS_CONFIG_PHP=$("$BIN/h-list-sys-php" plain 2> /dev/null)
}

# sys_config_offered PATH: the offered file PATH is, compared as the whole canonical string; rc 1 when none is.
sys_config_offered() {
	local want key p
	want=$(readlink -f -- "$1") && [ -n "$want" ] || return 1
	for key in $(sys_config_keys); do
		p=$(sys_config_path "$key") || continue
		[ "$(readlink -f -- "$p")" != "$want" ] || {
			echo "$p"
			return 0
		}
	done
	return 1
}

# Every key sys_config_path answers, a php-X.Y per installed version, whether or not its file exists here.
sys_config_keys() {
	local v
	echo apache2 cron exim4 fail2ban hestia ssh nginx proftpd clamd mysql mariadb postgresql postgresql-hba
	echo dovecot dovecot-1 dovecot-2 dovecot-3 dovecot-4 dovecot-5 dovecot-6 dovecot-7 dovecot-8 php
	for v in ${SYS_CONFIG_PHP:-$("$BIN/h-list-sys-php" plain 2> /dev/null)}; do echo "php-$v"; done
}

# run a command as $user with dropped privileges
user_exec() {
	is_object_valid 'user' 'USER' "$user"

	local user_groups=$(id -G "$user")
	user_groups=${user_groups//\ /,}

	setpriv --groups "$user_groups" --reuid "$user" --regid "$user" -- "${@}"
}

# A customer's docker address as h-add-user-docker hands it out. A restored record is the only other
# writer, and its value lands in nft rules, vhosts and daemon.json.
docker_ip_valid() {
	[[ "$1" =~ ^127\.20\.(0|[1-9][0-9]{0,2})\.1$ ]] && [ "${BASH_REMATCH[1]}" -le 254 ]
}

# home_cd USER REL [root]: enter ~USER/REL as root without following a link the customer planted on the way. A swap
# during the walk shows in the physical cwd. With root the directory must be root's and closed to g/o writes, so a name
# in it stays what it was; in a directory of the customer's act on `.` only. It moves the caller: call it in a subshell.
home_cd() {
	local want part m
	local -a parts
	[[ "$2" != *$'\n'* ]] || return 1
	[ -n "$1" ] && [ ! -L "$HOMEDIR/$1" ] && cd -P -- "$HOMEDIR/$1" 2> /dev/null || return 1
	want=$(readlink /proc/self/cwd)
	IFS=/ read -ra parts <<< "$2"
	for part in "${parts[@]}"; do
		case "$part" in '' | .) continue ;; ..) return 1 ;; esac
		# ./ keeps CDPATH out
		[ ! -L "$part" ] && cd -P -- "./$part" 2> /dev/null || return 1
		want="$want/$part"
	done
	# Not pwd -P: bash resolves $PWD as text, which a swap can win; the kernel's cwd is the directory we are in.
	[ "$(readlink /proc/self/cwd)" = "$want" ] || return 1
	[ "${3-}" = root ] || return 0
	m=$(stat -c '%u %a' .) || return 1
	[ "${m% *}" = 0 ] && (((8#${m#* } & 8#022) == 0))
}

# home_run USER REL [root] -- CMD...: CMD in a subshell inside ~USER/REL as home_cd entered it, with relative paths.
home_run() {
	local u=$1 rel=$2 root=
	shift 2
	if [ "$1" = root ]; then
		root=root
		shift
	fi
	[ "$1" != -- ] || shift
	(home_cd "$u" "$rel" "$root" && "$@")
}

# home_dir_root USER REL MODE: a directory root trusts by what is in it (~/conf): made when missing, never taken over.
# One that is not root's is refused; a wrong mode is set right.
home_dir_root() {
	local parent=. name=$2 proot=''
	if [[ "$2" == */* ]]; then
		parent=${2%/*}
		name=${2##*/}
		proot=root
	fi
	if ! (home_cd "$1" "$parent" "$proot" && { [ -L "$name" ] || [ -d "$name" ] || mkdir -m "$3" -- "$name"; } \
		&& home_cd "$1" "$2" && [ "$(stat -c %u .)" = 0 ] && chmod -- "$3" .); then
		echo "Error: $HOMEDIR/$1/$2 is a link, not a directory, or not root's" >&2
		return 1
	fi
}

# home_move OLD NEW SUB NAME: move ~OLD/SUB/NAME to ~NEW/SUB/NAME, refused when it is there already. Both SUBs have
# to be root's, and the target is reached through a held descriptor, so neither end can be swapped.
home_move() {
	(home_cd "$2" "$3" root && exec 3< . && home_cd "$1" "$3" root \
		&& [ ! -e "/proc/self/fd/3/$4" ] && [ ! -L "/proc/self/fd/3/$4" ] && mv -T -- "$4" "/proc/self/fd/3/$4")
}

# home_dir_own USER REL OWNER MODE: root creates or claims the directory ~USER/REL. chown and chmod act on the entered
# directory, never on a name the customer can swap.
home_dir_own() {
	local parent=. name=$2
	if [[ "$2" == */* ]]; then
		parent=${2%/*}
		name=${2##*/}
	fi
	if ! (home_cd "$1" "$parent" && { [ -L "$name" ] || [ -d "$name" ] || mkdir -- "$name"; } \
		&& home_cd "$1" "$2" && chown -h -- "$3" . && chmod -- "$4" .); then
		echo "Error: $HOMEDIR/$1/$2 is a link or not a directory" >&2
		return 1
	fi
}

# path_within PATH BASE...: PATH, resolved, is one of the BASEs or lies below one. A prefix match would let
# /home/fsa admit /home/fsab. Second line only: the fs commands act through user_exec, the UID is the boundary.
path_within() {
	local p b
	p=$(readlink -f -- "$1") && [ -n "$p" ] || return 1
	shift
	for b in "$@"; do
		[ -n "$b" ] || continue
		b=$(readlink -f -- "$b") && [ -n "$b" ] || continue
		case "$p" in "$b" | "$b"/*) return 0 ;; esac
	done
	return 1
}

# The customer's authorized_keys, read and replaced as the customer: root follows no link planted in ~/.ssh. With
# AUTHKEY_ALIAS set, the secondary user's key file instead, root's alone, as the Match block of h-add-sys-sftp-jail names it.
USER_ALIAS_KEYS=/etc/ssh/hestia-alias-keys
authkeys_base() { if [ -n "${AUTHKEY_ALIAS-}" ]; then echo "$USER_ALIAS_KEYS"; else echo "$HOMEDIR/$user/.ssh"; fi; }
authkeys_file() { echo "$(authkeys_base)/${AUTHKEY_ALIAS:-authorized_keys}"; }
authkeys_read() {
	if [ -n "${AUTHKEY_ALIAS-}" ]; then
		cat -- "$(authkeys_file)" 2> /dev/null
	else
		user_exec cat -- "$(authkeys_file)" 2> /dev/null
	fi
}
authkeys_write() {
	local file tmp
	file=$(authkeys_file)
	if [ -n "${AUTHKEY_ALIAS-}" ]; then
		{ [ -d "${file%/*}" ] || mkdir -m 755 -- "${file%/*}"; } && tmp=$(mktemp -- "$file.XXXXXX") || return 1
		if ! cat > "$tmp" || ! chmod 644 "$tmp" || ! mv -f -- "$tmp" "$file"; then
			rm -f -- "$tmp"
			return 1
		fi
		return 0
	fi
	user_exec mkdir -p -m 700 -- "${file%/*}" || return 1
	tmp=$(user_exec mktemp -- "$file.XXXXXX") || return 1
	if ! user_exec tee -- "$tmp" > /dev/null || ! user_exec mv -f -- "$tmp" "$file"; then
		user_exec rm -f -- "$tmp"
		return 1
	fi
}

# user_alias_target [alias]: with alias, the name of the user's secondary user into ALIAS_NAME, refused without one.
user_alias_target() {
	ALIAS_NAME=''
	[ -n "$1" ] || return 0
	[ "$1" = alias ] || check_result "$E_INVALID" "invalid target :: $1 (alias or nothing)"
	ALIAS_NAME=$(user_alias_account)
	[ -n "$ALIAS_NAME" ] || check_result "$E_NOTEXIST" "$user has no secondary user"
}

# authkeys_target [alias]: the keys of the user's secondary user instead of the user's own, into AUTHKEY_ALIAS.
authkeys_target() {
	user_alias_target "$1"
	AUTHKEY_ALIAS=$ALIAS_NAME
}

# authkey_ids LINE: "FINGERPRINT ID" of a key line, ID being the last word of its comment as the key list shows it.
authkey_ids() {
	local out
	[[ -n "$1" && "$1" != \#* ]] || return 1
	out=$(ssh-keygen -l -f - <<< "$1" 2> /dev/null) || return 1
	awk '{print $2, $(NF-1)}' <<< "$out"
}

format_no_quotes() {
	# Deny list: the `|` are literal members, not separators. Dropping them drops | too.
	exclude="['|\"]"
	if [[ "$1" =~ $exclude ]]; then
		# No value in the message: the panel keeps it in the session file, and $1 is often a password.
		check_result "$E_INVALID" "Invalid $2: contains a quote (\" or ') or |"
	fi
	is_no_new_line_format "$1"
}

is_username_format_valid() {
	if [[ ! "$1" =~ ^[A-Za-z0-9._%+-]+@[[:alnum:].-]+\.[A-Za-z]{2,63}$ ]] \
		&& [[ ! "$1" =~ ^[A-Za-z0-9._%+-]+(/|\\)[A-Za-z0-9._%+-]+$ ]]; then
		is_string_format_valid "$1" "$2"
	fi
}

# The line is built and checked BEFORE the file is touched, then written whole through a temp file
# and rename: a sed expands & and \ inside the value, so "Foo & Bar" glued the old value into the
# new one and left the quotes unbalanced. A value that cannot form KEY='VALUE' is refused, not
# written. Every matching line is replaced; the duplicate collapse stays with syshealth.
change_sys_value() {
	local _key="$1" _value="$2" _conf="$HESTIA/conf/hestia.conf" _tmp _prev_trap
	# check_result exits; the returns behind it keep the write unreachable even where it does not
	# The record grammar (record_line_valid), so the smoke cannot go red on a value written here (#1143).
	case "$_value" in
		*\'* | *\"* | *\\* | *\`* | *$'\n'*)
			check_result "$E_INVALID" "invalid value for $_key: a quote, backslash, backtick or line break cannot be stored"
			return "$E_INVALID"
			;;
	esac
	# SIGKILL never runs the trap, so a killed run leaves its temp behind. Older than five minutes
	# only, or a concurrent writer loses its own. -H because $HESTIA/conf is a symlink.
	find -H "$(dirname "$_conf")" -maxdepth 1 -name "$(basename "$_conf").??????" -mmin +5 -delete 2> /dev/null
	_tmp=$(mktemp "$_conf.XXXXXX") || {
		check_result "$E_UPDATE" "hestia.conf: cannot create a temp file next to it"
		return "$E_UPDATE"
	}
	# the temp file has one owner, this trap, until the rename; the caller's EXIT trap is kept and put back
	_prev_trap=$(trap -p EXIT)
	# shellcheck disable=SC2064 # expand now on purpose: _tmp is local and gone when the trap fires
	trap "rm -f '$_tmp'" EXIT
	# One subshell behind one redirect, so a full disk is rc 1 here and not a truncated file later.
	# Mode and owner from the file, never the umask: the seed sets 660.
	if (
		found=no
		while IFS= read -r line || [ -n "$line" ]; do
			if [[ $line == "$_key="* ]]; then
				printf "%s='%s'\n" "$_key" "$_value" || exit 1
				found=yes
			else
				printf '%s\n' "$line" || exit 1
			fi
		done < "$_conf"
		[ "$found" = yes ] || printf "%s='%s'\n" "$_key" "$_value"
	) > "$_tmp" \
		&& chmod --reference="$_conf" "$_tmp" \
		&& { [ "$(stat -c %u:%g "$_conf")" = "$(stat -c %u:%g "$_tmp")" ] || chown --reference="$_conf" "$_tmp"; } \
		&& mv -f "$_tmp" "$_conf"; then
		eval "${_prev_trap:-trap - EXIT}"
	else
		rm -f "$_tmp"
		eval "${_prev_trap:-trap - EXIT}"
		check_result "$E_UPDATE" "hestia.conf was not written: $_key"
		return "$E_UPDATE"
	fi
}

# Delete the line entirely, where change_sys_value would set it empty. The web-model switch needs it
# so a target model ends up byte-identical to a fresh install of that model.
clear_sys_value() {
	sed -i "/^$1=/d" "$HESTIA/conf/hestia.conf"
}

# One token in a comma-separated hestia.conf key, order kept, never doubled. Named as token_fn in the
# registry, never a bare sed: an unanchored one rewrote DB_MARIADB_SYSTEM. On a success path the
# caller fails the command with the rc; on an exit path it is dropped, so a write problem does not
# turn "not installed" into a different error.
sys_key_token_set() {
	local key="$1" op="$2" tok="$3" cur out=() t
	[ -n "$key" ] && [ -n "$tok" ] || return 1
	cur=$(grep -m1 "^$key=" "$HESTIA/conf/hestia.conf" 2> /dev/null)
	cur=${cur#*=}
	cur=${cur#[\"\']}
	cur=${cur%[\"\']}
	IFS=',' read -r -a out <<< "$cur"
	case "$op" in
		add)
			for t in "${out[@]}"; do [ "$t" = "$tok" ] && {
				printf '%s\n' "$cur"
				return 0
			}; done
			out+=("$tok")
			;;
		remove)
			local keep=()
			for t in "${out[@]}"; do [ "$t" = "$tok" ] || [ -z "$t" ] || keep+=("$t"); done
			out=("${keep[@]}")
			;;
		*) return 1 ;;
	esac
	cur=$(
		IFS=','
		echo "${out[*]}"
	)
	cur=${cur#,}
	change_sys_value "$key" "$cur" && printf '%s\n' "$cur"
}

# From the installed package, never an argument: version from dpkg, source off the version string and
# named in the recipe's own words so recipe and status agree. Not apt-cache policy, which describes
# the repo configured NOW while the string travels with the package.
mariadb_status_record() {
	local v src
	v=$(dpkg-query -W -f='${Version}' mariadb-server 2> /dev/null) || v=''
	if [ -z "$v" ]; then
		change_sys_value "DB_MARIADB_SYSTEM" ""
		change_sys_value "DB_MARIADB_VERSION" ""
		return 0
	fi
	case "$v" in *maria*) src="mariadb_repo" ;; *) src="os_default" ;; esac
	v=${v#*:}
	v=$(printf '%s' "$v" | grep -oE '^[0-9]+\.[0-9]+')
	change_sys_value "DB_MARIADB_SYSTEM" "$src" && change_sys_value "DB_MARIADB_VERSION" "$v"
}

# The channel from the box: the upstream phar in /usr/local/bin shadows the OS package on PATH, so it
# decides when both exist. In the recipe's own words (source_default: os_package | upstream_installer),
# because that field IS the channel; same rule as DB_MARIADB_SYSTEM, opposite of PHP_SOURCE. The
# vocabulary is contract from 1d on.
composer_status_record() {
	local src=''
	if [ -x /usr/local/bin/composer ]; then
		src='upstream_installer'
	elif dpkg -s composer > /dev/null 2>&1; then
		src='os_package'
	fi
	change_sys_value "COMPOSER_SYSTEM" "$src"
}

# As the installed phar reports it, not the manifest pin: the pin is intent, the key is status.
# wp-cli refuses root without --allow-root; no phar or no answer is an empty key.
wpcli_status_record() {
	local v=''
	[ -x /usr/local/bin/wp ] && v=$(timeout 30 /usr/local/bin/wp cli version --allow-root 2> /dev/null | awk '{print $2}')
	change_sys_value "WPCLI_SYSTEM" "$v"
}

# ── Web-model maintenance freeze ──────────────────────────────────────
# A live web-model switch holds an exclusive lock for the whole operation. Domain-config mutators
# acquire it with a bounded wait so nothing changes web/mail state mid-flip; reload chokepoints
# (h-restart-web/-proxy/-service, apache logrotate, LE renewal) defer while it is held.
WEB_MODEL_LOCK="/run/hestia/web-model.lock"

# True (0) while a switch holds the freeze, for reload chokepoints to defer. The owner and its
# subprocesses carry HESTIA_WEB_LOCK_HELD and are never frozen by their own lock.
web_freeze_held() {
	[ "${HESTIA_WEB_LOCK_HELD:-}" = "1" ] && return 1
	[ -e "$WEB_MODEL_LOCK" ] || return 1
	# On a descriptor, so the lock alone decides: the -c form ran $SHELL, and a user record carries SHELL='nologin',
	# which then read as "held" and silently skipped every restart after it (#1172).
	if flock -n -x 9 2> /dev/null 9< "$WEB_MODEL_LOCK"; then
		return 1 # acquired freely -> nobody holds it
	fi
	return 0 # busy -> a switch holds it
}

# Reentrant (the owner and its children skip re-acquiring) and bounded, or a hung switch freezes
# every domain op and cron forever. Held via WEB_LOCK_FD until the process exits or web_lock_release
# runs; non-zero on timeout.
web_lock_acquire() {
	[ "${HESTIA_WEB_LOCK_HELD:-}" = "1" ] && return 0
	local timeout="${1:-300}"
	mkdir -p /run/hestia
	exec {WEB_LOCK_FD}>> "$WEB_MODEL_LOCK"
	if ! flock -x -w "$timeout" "$WEB_LOCK_FD"; then
		exec {WEB_LOCK_FD}>&-
		echo "Error: a web-model switch is in progress; timed out after ${timeout}s waiting for the lock." >&2
		return 1
	fi
	export HESTIA_WEB_LOCK_HELD=1
	# Who owns it, so the release can check rather than rely on what happens not to be exported.
	export HESTIA_WEB_LOCK_PID=$$
	return 0
}

# Release early; otherwise it drops on process exit. Only the acquiring process may, because a child
# inherits the lock as held and would unlock the parent mid-operation.
web_lock_release() {
	[ "${HESTIA_WEB_LOCK_PID:-}" = "$$" ] || return 0
	[ -n "${WEB_LOCK_FD:-}" ] || return 0
	flock -u "$WEB_LOCK_FD" 2> /dev/null
	exec {WEB_LOCK_FD}>&- 2> /dev/null
	unset WEB_LOCK_FD HESTIA_WEB_LOCK_HELD HESTIA_WEB_LOCK_PID
}

# The sftp-jailed group is the sshd chroot selector and the pam_namespace scope; the jail itself is
# built per session.
add_chroot_jail() {
	local user=$1
	getent group sftp-jailed > /dev/null 2>&1 || groupadd sftp-jailed
	usermod -aG sftp-jailed "$user" > /dev/null 2>&1
}

delete_chroot_jail() {
	gpasswd -d "$1" sftp-jailed > /dev/null 2>&1 || true
}

# The one sshd "Subsystem sftp" line, on the sftp-server binary so a jailbash user's sftp runs in
# bwrap. /usr/lib/sftp-server is the compat symlink shipped on all four targets, and jailbash binds
# /usr read-only, so it resolves inside the jail too. Prints "changed" so the caller restarts;
# validating stays with the caller.
jail_sshd_subsystem_apply() {
	local config='/etc/ssh/sshd_config' want='/usr/lib/sftp-server' _tmp _prev_trap
	# Checked before anything is written: rebuilding a correct file moves the distro line to the
	# bottom every run and costs an sshd restart each time.
	awk -v w="Subsystem sftp $want" '
		/^Match[[:space:]]/ || /^# Hestia SFTP Chroot$/ { exit (ok ? 0 : 1) }
		$0 == w { ok = 1 }
		END { exit (ok ? 0 : 1) }
	' "$config" && return 0
	# Temp file NEXT TO the target so the rename is atomic, mode and owner from the target because
	# sshd refuses a config with wrong permissions and a truncated sshd_config is a box nobody logs
	# into. A killed run leaves its temp behind, which sshd ignores but nobody would notice piling up.
	# Our own prefix: a bare six-character suffix also matched an admin's sshd_config.backup.
	rm -f "$config".hst-?????? 2> /dev/null || true
	_tmp=$(mktemp "$config.hst-XXXXXX") || return 1
	_prev_trap=$(trap -p EXIT)
	# shellcheck disable=SC2064 # expand now on purpose: _tmp is local and gone when the trap fires
	trap "rm -f '$_tmp'" EXIT
	# The line must stand in the GLOBAL section: everything after the first Match belongs to that
	# block, where sshd ignores a Subsystem and `sshd -t` stays quiet about it. So drop every such
	# line and write one before the first Match, or before the marker comment, which belongs to the
	# block it introduces.
	awk -v line="Subsystem sftp $want" '
		/^Subsystem[[:space:]]+sftp[[:space:]]/ { next }
		!placed && (/^Match[[:space:]]/ || /^# Hestia SFTP Chroot$/) { print line; placed = 1 }
		{ print }
		END { if (!placed) print line }
	' "$config" > "$_tmp" || {
		rm -f "$_tmp"
		eval "${_prev_trap:-trap - EXIT}"
		return 1
	}
	if cmp -s "$_tmp" "$config"; then
		rm -f "$_tmp"
		eval "${_prev_trap:-trap - EXIT}"
		return 0
	fi
	if chmod --reference="$config" "$_tmp" \
		&& { [ "$(stat -c %u:%g "$config")" = "$(stat -c %u:%g "$_tmp")" ] || chown --reference="$config" "$_tmp"; } \
		&& mv -f "$_tmp" "$config"; then
		eval "${_prev_trap:-trap - EXIT}"
	else
		rm -f "$_tmp"
		eval "${_prev_trap:-trap - EXIT}"
		return 1
	fi
	echo changed
}

# Co-maintain the SSH AllowUsers allowlist. Opt-in: acts only if a line exists, the installer seeds
# one commented. Touches only the $user token (base before @), so operator entries and the
# commented/active state survive. sshd -t rollback, reload only when active, and it re-comments
# rather than leave an active line empty.
manage_sshd_allowusers() {
	local action=$1 user=$2
	local config='/etc/ssh/sshd_config'
	[ -f "$config" ] || return 0

	# First managed AllowUsers line, commented or active; none means nothing to maintain. The '#'
	# must sit DIRECTLY on the keyword, sshd's own commented-directive form. A prose line
	# ("# AllowUsers is a login allowlist...") must not match, or the sentence gets tokenised and
	# the user appended to it while the real directive stays untouched.
	local lineno
	lineno=$(grep -niE '^[[:space:]]*#?AllowUsers([[:space:]]|$)' "$config" \
		| head -n1 | cut -d: -f1)
	[ -n "$lineno" ] || return 0

	local line
	line=$(sed -n "${lineno}p" "$config")

	# commented if the first non-space char is '#'
	local prefix=''
	[[ "$line" =~ ^[[:space:]]*# ]] && prefix='#'

	# tokens after the keyword (may be empty); drop $user's, re-add on 'add'
	local rest
	rest=$(echo "$line" | sed -E 's/^[[:space:]]*#?AllowUsers[[:space:]]*//')
	local -a tokens=() kept=()
	read -r -a tokens <<< "$rest"
	local t present=0
	for t in "${tokens[@]}"; do
		[ "${t%%@*}" = "$user" ] && present=1
	done
	# add of an already-listed user is a true no-op (keep order, skip rewrite/reload)
	[ "$action" = 'add' ] && [ "$present" = 1 ] && return 0
	for t in "${tokens[@]}"; do
		[ "${t%%@*}" = "$user" ] || kept+=("$t")
	done
	[ "$action" = 'add' ] && kept+=("$user")

	# lockout guard: never leave an ACTIVE AllowUsers with zero tokens
	if [ -z "$prefix" ] && [ "${#kept[@]}" -eq 0 ]; then
		prefix='#'
		echo "WARNING: AllowUsers would be empty and active - re-commented to avoid lockout."
	fi

	local newline="${prefix}AllowUsers"
	[ "${#kept[@]}" -gt 0 ] && newline="$newline ${kept[*]}"
	[ "$newline" = "$line" ] && return 0

	# Swap the line on a temp copy, keep it only if sshd accepts the whole config. ENVIRON, not -v,
	# or awk reinterprets backslashes in the value.
	local tmp
	tmp=$(mktemp) || return 0
	newline_env="$newline" awk -v n="$lineno" \
		'NR==n{print ENVIRON["newline_env"]; next} {print}' "$config" > "$tmp"
	if ! /usr/sbin/sshd -t -f "$tmp" > /dev/null 2>&1; then
		echo "WARNING: sshd rejected the AllowUsers update - left unchanged."
		rm -f "$tmp"
		return 0
	fi
	cat "$tmp" > "$config"
	rm -f "$tmp"

	# reload only when the line is active (commented = inert, no reload needed)
	[ -z "$prefix" ] && systemctl reload ssh > /dev/null 2>&1
	return 0
}

# tpl_path DIR FILE: the operator's file under TPL_OWN when there is one, else the shipped one.
tpl_path() {
	if [ -f "$TPL_OWN/$1/$2" ]; then
		echo "$TPL_OWN/$1/$2"
	else
		echo "$TPL_SHIP/$1/$2"
	fi
}

# tpl_names DIR...: the names of the templates (*.tpl) in the directories, once each, sorted.
tpl_names() {
	local d f
	for d in "$@"; do
		for f in "$d"/*.tpl; do
			[ -e "$f" ] || continue
			f=${f##*/}
			echo "${f%.tpl}"
		done
	done | sort -uV
}

# tpl_seed: the shipped ready-made templates the operator does not have yet, each copied in and named on stdout. A file
# that exists is the operator's and stays as it is; default and panel stay shipped and are only overridden.
tpl_seed() {
	local d f rel
	for d in nginx proxy php email; do
		mkdir -p "$TPL_OWN/$d" || return 1
	done
	while IFS= read -r f; do
		[ -n "$f" ] || continue
		rel=${f#"$TPL_SHIP"/}
		case ${rel##*/} in default.tpl | panel.tpl) continue ;; esac
		[ -e "$TPL_OWN/$rel" ] || [ -L "$TPL_OWN/$rel" ] && continue
		mkdir -p "$TPL_OWN/${rel%/*}" && cp -p "$f" "$TPL_OWN/$rel" || return 1
		echo "$rel"
	done <<< "$(find "$TPL_SHIP/nginx" "$TPL_SHIP/php" "$TPL_SHIP/email" -type f 2> /dev/null | sort)"
}

#===========================================================================#
#                                                                           #
# HestiaRE - Panel user identity allocation                                 #
#                                                                           #
# Allocation, not derivation: the username hash only picks where to start   #
# looking, and the first free slot is that user's uid from then on.         #
#                                                                           #
# Backups carry no authoritative identity; restores allocate fresh. What    #
# makes that work is tar resolving ownership by NAME on extract - create    #
# the account first, unpack second, and files land on the new uid by        #
# themselves (measured: uid 5001 -> 5099 once the name maps there).         #
#                                                                           #
# Therefore: h-backup-user must NEVER gain --numeric-owner, which pins the  #
# archived numbers and kills this. A restore under a different username has #
# no local name to resolve to and is the one case still needing a chown.    #
#                                                                           #
# Layout: customers in the odd thousands (11000-41999), each companion in   #
# the block below (10000-40999). Subordinate ranges are disjoint by         #
# construction - overlap would let one customer own files that appear as    #
# internal ids in another's containers.                                     #
#===========================================================================#

IDENTITY_BAND_START=11000
IDENTITY_BLOCK=1000
IDENTITY_STRIDE=2000
IDENTITY_SLOTS=16000
IDENTITY_SUB_START=100000
# Not a knob: base images contain nobody (65534); the rootless setup refuses less.
IDENTITY_SUB_SIZE=65536
# For useradd -K UID_MAX, else the login.defs guard rail warns about our own -u.
IDENTITY_BAND_END=$((IDENTITY_BAND_START + IDENTITY_STRIDE * (IDENTITY_SLOTS / IDENTITY_BLOCK - 1) + IDENTITY_BLOCK - 1))
IDENTITY_MAX_PROBE=64

# SHA-256 is identical on every platform, unlike crc32 or a language's own hash; the
# mask keeps the value positive after bash's signed 64-bit conversion.
identity_k() {
	local name="${1,,}" probe="${2:-0}" hex
	[ -n "$name" ] || return 1
	[ "${probe:-0}" -gt 0 ] 2> /dev/null && name="$name:$probe"
	hex="$(printf '%s' "$name" | sha256sum | cut -c1-16)"
	echo $(((16#$hex & 0x7FFFFFFFFFFFFFFF) % IDENTITY_SLOTS))
}

identity_uid_from_k() {
	echo $((IDENTITY_BAND_START + IDENTITY_STRIDE * ($1 / IDENTITY_BLOCK) + $1 % IDENTITY_BLOCK))
}

identity_sub_base_from_k() { echo $((IDENTITY_SUB_START + $1 * IDENTITY_SUB_SIZE)); }

# Inverse of identity_uid_from_k. Nothing stores the slot, so enabling Docker for an
# existing customer recovers it from the uid to place the subordinate range. Empty when
# the uid is not a customer slot (a companion uid lands in the gap and is rejected).
identity_k_from_uid() {
	local uid="$1" d b r
	[ "$uid" -ge "$IDENTITY_BAND_START" ] 2> /dev/null || return 1
	d=$((uid - IDENTITY_BAND_START))
	b=$((d / IDENTITY_STRIDE))
	r=$((d % IDENTITY_STRIDE))
	[ "$r" -lt "$IDENTITY_BLOCK" ] || return 1
	echo $((b * IDENTITY_BLOCK + r))
}

# Both blocks: a free customer uid over an occupied companion block would only break
# "enable Docker" later, when moving the account is no longer cheap.
_identity_slot_free() {
	local uid="$1"
	getent passwd "$uid" > /dev/null 2>&1 && return 1
	getent passwd $((uid - IDENTITY_BLOCK)) > /dev/null 2>&1 && return 1
	getent group "$uid" > /dev/null 2>&1 && return 1
	return 0
}

# Usage: identity_allocate <user>  ->  "<uid> <companion_uid> <k>" on stdout
# Probing is deterministic, but nothing may depend on that.
identity_allocate() {
	local user="$1" probe=0 k uid
	[ -n "$user" ] || return 1
	while [ "$probe" -le "$IDENTITY_MAX_PROBE" ]; do
		k="$(identity_k "$user" "$probe")" || return 1
		uid="$(identity_uid_from_k "$k")"
		if _identity_slot_free "$uid"; then
			echo "$uid $((uid - IDENTITY_BLOCK)) $k"
			return 0
		fi
		probe=$((probe + 1))
	done
	return 1
}

# Where a release comes from, for anything that runs on an installed box. install.sh keeps its own
# copy because it resolves a release before this tree exists; the smoke holds the two mirror literals
# against each other.
# RELEASE_BRANCH is `release` for the newest tag or a vX.Y pin. There are no channels.

# main.sh reads sysreg.sh through $HESTIA, so the variable has to exist, not just a fallback inside
# one path expression.
# Probed by function, not by variable: a variable arrives from the environment too, and an exported
# HESTIA_RELEASE_MIRROR then skipped this source and left version_ge undefined - which made the
# updater's lower-bound check refuse with "this box is too old" instead of saying what was missing.

RELEASE_REPO="HestiaRE/Hestia"
RELEASE_API="https://api.github.com/repos/$RELEASE_REPO"
RELEASE_DL="https://github.com/$RELEASE_REPO/releases/download"

# $1 = api|dl, $2 = path below it, rest = curl arguments. Bounded: an unroutable host otherwise
# costs minutes before the first error.
release_get() {
	local kind="$1" path="$2" primary mirror
	shift 2
	case "$kind" in
		api) primary="$RELEASE_API" mirror="$HESTIA_RELEASE_MIRROR/api" ;;
		dl) primary="$RELEASE_DL" mirror="$HESTIA_RELEASE_MIRROR/raw" ;;
		*) return 1 ;;
	esac
	curl -fsSL --connect-timeout 15 --max-time 600 "$@" "$primary$path" && return 0
	[ -n "${HESTIA_RELEASE_MIRROR:-}" ] || return 1
	curl -fsSL --connect-timeout 15 --max-time 600 "$@" "$mirror$path"
}

# The test override. One URL, taken as given, instead of resolving a tag against the release source.
# It stops at the download: the tag functions below never consult it, so `--check` keeps asking the
# real source and the panel flag keeps meaning what it says. The token goes into a header, never into
# the URL, where a proxy log would keep it. Nothing writes it down, it lives in the environment only.
release_override_url() { printf '%s' "${HESTIA_RELEASE_URL:-}"; }

# $1 = "" for the tarball or ".sha256" for its checksum, $2 = destination, $3 = the tag (ignored when
# an override is set, because then there is none).
release_fetch_asset() {
	local suffix="$1" dest="$2" tag="$3"
	local -a auth=()
	if [ -n "${HESTIA_RELEASE_URL:-}" ]; then
		[ -n "${HESTIA_RELEASE_TOKEN:-}" ] && auth=(-H "Authorization: token ${HESTIA_RELEASE_TOKEN}")
		curl -fsSL --connect-timeout 15 --max-time 600 "${auth[@]}" "${HESTIA_RELEASE_URL}${suffix}" -o "$dest"
		return
	fi
	release_get dl "/$tag/hestiare-$tag.tar.gz$suffix" -o "$dest"
}

# Empty means "could not ask", never "there is none": a caller that reads it as nothing-to-do would
# stop updating without saying so.
release_latest_tag() {
	local out
	out=$(release_get api /releases/latest 2> /dev/null | jq -r '.tag_name // empty')
	[ "$out" = null ] && out=""
	printf '%s\n' "$out"
}

release_tag_exists() {
	local out
	[ -n "${1:-}" ] || return 1
	out=$(release_get api "/releases/tags/$1" 2> /dev/null | jq -r '.tag_name // empty')
	[ -n "$out" ] && [ "$out" != null ]
}

# What this box should run. Empty means the question stayed unanswered; the caller says so instead of
# guessing a version.
release_target_tag() {
	local want
	want=$(sed -n "s/^RELEASE_BRANCH='\(.*\)'\$/\1/p" "$HESTIA/conf/hestia.conf" | head -1)
	case "${want:-release}" in
		release) release_latest_tag ;;
		v[0-9]*) printf '%s\n' "$want" ;;
		*)
			echo "release: RELEASE_BRANCH carries '$want', expected 'release' or a tag such as v0.21" >&2
			return 1
			;;
	esac
}
