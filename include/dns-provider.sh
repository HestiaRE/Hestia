#!/bin/bash
# DNS provider accounts and their drivers (include/dns-providers/<provider>.sh). An account is a root-only file
# under $CONF_DIR/dns, outside every backup: after a restore it is set up again. What the provider answered is
# cached under /var/cache/hestia/dns-provider, recomputable and never backed up.

DNSP_CONF_DIR="$CONF_DIR/dns"
DNSP_CACHE=/var/cache/hestia/dns-provider

# A zone's records once per process where DNSP_MEMO_ON is set: a run over many sections of one zone that writes
# nothing itself. A write reads afresh, that read is its compare-and-set.
declare -A DNSP_MEMO

# Spelled out: under a German locale a-z matches umlauts.
DNSP_AN='abcdefghijklmnopqrstuvwxyz0123456789'

# The end of every driver's records verb, jq def rows: an object (rel type prio ttl value flag raw) as one row. A
# control character in a field would shift the columns or start a row: it becomes a blank and the row FLAG ctl, which
# no write may take as the stored value.
DNSP_ROWS_JQ='
	def rows: [.rel, .type, (.prio | tostring), (.ttl | tostring), (.value | tostring), (.raw | tostring)] as $f
		| ($f | map(gsub("[[:cntrl:]]"; " "))) as $c
		| $c[0:5] + [if ($f | any(test("[[:cntrl:]]"))) then "ctl" else .flag end, $c[5]] | join("\t");
'

# Names an account may have: they become file names and panel ids.
dnsp_account_format_valid() {
	[[ "$1" =~ ^[$DNSP_AN][${DNSP_AN}_-]{0,31}$ ]] || check_result "$E_INVALID" "invalid account name: $1"
}

# A driver is the set of its four verbs below; one missing and it is no driver.
dnsp_driver_exists() {
	local v
	[[ "$1" =~ ^[$DNSP_AN]+$ ]] || return 1
	for v in hello zones records change; do
		declare -F "dnsp_$1_$v" > /dev/null || return 1
	done
}

# The drivers there are, one per line.
dnsp_drivers() {
	local f p
	while read -r _ _ f; do
		[[ $f == dnsp_*_records ]] || continue
		p=${f#dnsp_}
		p=${p%_records}
		dnsp_driver_exists "$p" && echo "$p"
	done < <(declare -F)
}

# Account names, one per line.
dnsp_accounts() {
	local f
	for f in "$DNSP_CONF_DIR"/*.conf; do
		[ -f "$f" ] || continue
		f=${f##*/}
		echo "${f%.conf}"
	done
}

# dnsp_load ACCOUNT: its values into DNSP_* and its driver sourced. rc 1 when the account or the driver is gone.
dnsp_load() {
	local f="$DNSP_CONF_DIR/$1.conf" line
	[ -f "$f" ] || return 1
	line=$(tr '\n' ' ' < "$f")
	DNSP_ACCOUNT=$1
	DNSP_PROVIDER=$(dns_kv PROVIDER "$line")
	DNSP_KEY=$(dns_kv KEY "$line")
	DNSP_SECRET=$(dns_kv SECRET "$line")
	DNSP_CONSUMER=$(dns_kv CONSUMER "$line")
	DNSP_CONTEXT=$(dns_kv CONTEXT "$line")
	DNSP_REGION=$(dns_kv REGION "$line")
	dnsp_driver_exists "$DNSP_PROVIDER" || return 1
}

# dnsp_call VERB [ARG...]: the loaded account's driver verb; rc 1 key refused, 2 other failure (DNSP_ERROR). Call it
# with stdout redirected, never inside $(): DNSP_ERROR would die with the subshell.
dnsp_call() {
	DNSP_ERROR=''
	"dnsp_${DNSP_PROVIDER}_$1" "${@:2}"
}

# dnsp_throttle SECONDS: at least that long between two requests of one account, across processes. The lock is
# held through the wait, so the next process measures from this request.
dnsp_throttle() {
	local f="$DNSP_CACHE/$DNSP_ACCOUNT.last" last now wait fd
	dnsp_cache_dir
	exec {fd}>> "$f.lock"
	flock "$fd"
	now=$(date +%s%N)
	last=$(cat "$f" 2> /dev/null)
	if [[ "$last" =~ ^[0-9]+$ ]]; then
		wait=$(awk -v l="$last" -v n="$now" -v s="$1" 'BEGIN { w = s - (n - l) / 1e9; if (w > 0) printf "%.3f", w }')
		[ -n "$wait" ] && sleep "$wait"
	fi
	date +%s%N > "$f"
	exec {fd}>&-
}

# dnsp_features: what the loaded driver has beyond records (main, include), as dns-compare.php reads DNSP_FEATURES.
dnsp_features() {
	local f out=''
	for f in main include; do
		declare -F "dnsp_${DNSP_PROVIDER}_$f" > /dev/null && out+=" $f"
	done
	echo "${out# }"
}

dnsp_cache_dir() {
	[ -d "$DNSP_CACHE" ] || { mkdir -p "$DNSP_CACHE" && chmod 700 "$DNSP_CACHE"; }
}

# dnsp_write FILE: stdin into FILE, atomically and root-only.
dnsp_write() {
	local tmp
	dnsp_cache_dir
	tmp=$(mktemp "$1.XXXXXX") || return 1
	cat > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$1"
}

# dnsp_state_set ACCOUNT STATE [MESSAGE]: STATE is ok, refused (the key) or error (anything else).
dnsp_state_set() {
	printf '%s\t%s\t%s\n' "$2" "$(date +%s)" "${3//[$'\t\n']/ }" | dnsp_write "$DNSP_CACHE/$1.state"
}

# dnsp_state_of RC: the account state an rc of dnsp_call stands for.
dnsp_state_of() {
	case "$1" in
		0) echo ok ;;
		1) echo refused ;;
		*) echo error ;;
	esac
}

# dnsp_zones_refresh ACCOUNT: the account's zone list from the provider. A failure keeps the last list and says so
# in the account state; rc as dnsp_call.
dnsp_zones_refresh() {
	local tmp rc
	dnsp_load "$1" || return 2
	tmp=$(mktemp) || return 2
	dnsp_call zones > "$tmp"
	rc=$?
	if [ "$rc" = 0 ]; then
		sed '/^$/d' "$tmp" | dnsp_write "$DNSP_CACHE/$1.zones"
	fi
	rm -f "$tmp"
	dnsp_state_set "$1" "$(dnsp_state_of "$rc")" "$DNSP_ERROR"
	return "$rc"
}

# dnsp_zones_fresh: every account's zone list, refreshed when older than a day. Listing a zone never waits on it
# more than once a day per account, and after a failed request not again for ten minutes: every page of the DNS
# tab lists zones.
dnsp_zones_fresh() {
	local a f now state since
	now=$(date +%s)
	while IFS= read -r a; do
		[ -n "$a" ] || continue
		f="$DNSP_CACHE/$a.zones"
		[ -f "$f" ] && [ $((now - $(stat -c %Y "$f"))) -lt 86400 ] && continue
		# Emptied per account: a failed read keeps the previous account's values.
		state='' since=''
		[ -f "$DNSP_CACHE/$a.state" ] && IFS=$'\t' read -r state since _ < "$DNSP_CACHE/$a.state"
		[ "$state" != 'ok' ] && [[ "$since" =~ ^[0-9]+$ ]] && [ $((now - since)) -lt 600 ] && continue
		dnsp_zones_refresh "$a" > /dev/null 2>&1
	done <<< "$(dnsp_accounts)"
	return 0
}

# dnsp_status_set ZONE ACCOUNT DIFFERENCES: what the last check of a zone found, "error" when it could not run.
dnsp_status_set() {
	dnsp_locked status dnsp_status_put "$@"
}

dnsp_status_put() {
	local f="$DNSP_CACHE/status"
	{
		[ -f "$f" ] && awk -F '\t' -v z="$1" '$1 != z' "$f"
		printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(date +%s)"
	} | dnsp_write "$f"
}

# dnsp_status_drop ACCOUNT: the status of the account's zones forgotten. Under dnsp_locked status.
dnsp_status_drop() {
	local f="$DNSP_CACHE/status"
	[ -f "$f" ] || return 0
	awk -F '\t' -v a="$1" '$2 != a' "$f" | dnsp_write "$f"
}

# dnsp_locked NAME COMMAND...: COMMAND under the lock NAME, against a second process rewriting the same file.
dnsp_locked() {
	local fd rc
	dnsp_cache_dir
	exec {fd}>> "$DNSP_CACHE/$1.lock"
	flock "$fd"
	"${@:2}"
	rc=$?
	exec {fd}>&-
	return "$rc"
}

# dnsp_mask KEY: enough of a key to tell two apart, never enough to use one.
dnsp_mask() {
	local k="$1"
	if [ "${#k}" -le 12 ]; then
		echo '****'
	else
		echo "...${k: -4}"
	fi
}

# dnsp_check_zone ZONE [SECTION OBJECT OWNER [CONFIRM [MOVE]]]: the zone's desired rows (dns_zone_rows) against what
# its account holds, into DNSP_CHECK as dns-compare.php prints it, and the number of differing rows (orphans among them)
# into DNSP_DIFFS and the status cache; with SECTION OBJECT OWNER the writes for that section from the same read into
# DNSP_PLAN, CONFIRM and MOVE as dns-compare.php takes them. DNSP_ACTUAL keeps the provider's records, DNSP_REF names
# the zone at the provider. rc 3 when no account holds the zone, else as dnsp_call. Needs dns.sh.
dnsp_check_zone() {
	local zone="$1" account ref desired rc tmp apex=no owners features resolvers
	DNSP_CHECK='' DNSP_DIFFS='' DNSP_PLAN='' DNSP_REF='' DNSP_ACTUAL=''
	dns_load
	read -r account ref <<< "$(dns_zone_account "$zone")"
	[ -n "$account" ] || return 3
	dnsp_load "$account" || return 3
	DNSP_REF=$ref
	desired=$(dns_zone_rows "$zone" | dns_sections)
	tmp=$(mktemp -d) || return 2
	if [ -n "${DNSP_MEMO[$zone]+set}" ]; then
		printf '%s\n' "${DNSP_MEMO[$zone]}" > "$tmp/actual"
		rc=0
	else
		dnsp_call records "$zone" "$ref" > "$tmp/actual"
		rc=$?
		dnsp_state_set "$account" "$(dnsp_state_of "$rc")" "$DNSP_ERROR"
		[ "$rc" = 0 ] && [ -n "${DNSP_MEMO_ON-}" ] && DNSP_MEMO[$zone]=$(cat "$tmp/actual")
	fi
	if [ "$rc" != 0 ]; then
		rm -rf "$tmp"
		dnsp_status_set "$zone" "$account" error
		return "$rc"
	fi
	DNSP_ACTUAL=$(cat "$tmp/actual")
	awk -F '\t' '$6 == "@" { f = 1 } END { exit !f }' <<< "$desired" && apex=yes
	printf '%s\n' "$desired" > "$tmp/desired"
	# Every owner's exceptions: the admin view holds the sections of all users in the zone.
	mapfile -t owners < <(cut -f 5 <<< "$desired" | sort -u | sed '/^$/d')
	dns_exception_rows "$zone" "${owners[@]}" > "$tmp/kept"
	dns_written_rows "$zone" > "$tmp/written"
	features=$(dnsp_features)
	resolvers=$(public_resolvers)
	DNSP_CHECK=$(DNSP_FEATURES=$features DNS_PUBLIC=$resolvers "$HESTIA_PHP" "$HESTIA/include/dns-compare.php" "$zone" "$tmp/desired" "$tmp/actual" "$apex" \
		"$tmp/kept" "$tmp/written" < /dev/null)
	rc=$?
	if [ "$rc" = 0 ] && [ -n "${4-}" ]; then
		DNSP_PLAN=$(DNSP_FEATURES=$features DNS_PUBLIC=$resolvers "$HESTIA_PHP" "$HESTIA/include/dns-compare.php" "$zone" "$tmp/desired" "$tmp/actual" "$apex" \
			"$tmp/kept" "$tmp/written" "$2" "$3" "$4" "${5-}" ${6:+"$6"} < /dev/null)
		rc=$?
	fi
	rm -rf "$tmp"
	[ "$rc" = 0 ] || return 2
	DNSP_DIFFS=$(awk -F '\t' '$1 != "foreign" && $1 != "hidden" && $9 != "ok" && $9 != "exception" { n++ }
		END { print n + 0 }' <<< "$DNSP_CHECK")
	dnsp_status_set "$zone" "$account" "$DNSP_DIFFS"
}

# dnsp_written_gone ZONE: OWNER REL TYPE VALUE of each record noted as written that DNSP_ACTUAL no longer holds.
dnsp_written_gone() {
	local tmp rc
	tmp=$(mktemp -d) || return 2
	printf '%s\n' "$DNSP_ACTUAL" > "$tmp/actual"
	dns_written_rows "$1" > "$tmp/written"
	"$HESTIA_PHP" "$HESTIA/include/dns-compare.php" "$1" "$tmp/actual" "$tmp/written" < /dev/null
	rc=$?
	rm -rf "$tmp"
	return "$rc"
}

# DNS-01: the _acme-challenge TXT of a name, set through the account holding its zone. Each one set is noted in
# $DNSP_CACHE/acme (TIME PID ZONE ACCOUNT REF REL VALUE) until it is gone again: a run killed before its cleanup
# leaves its records to a later run, and records of the same name set by anyone else are never touched.

# dnsp_acme_zone NAME: "ZONE ACCOUNT REF" of the account zone NAME lies in, into DNSP_ACME_ZONE; rc 1 for none, and
# for an account whose driver takes no DNS-01.
# Without any account it returns at once, so a box without DNS providers issues as it always did. Needs dns.sh.
dnsp_acme_zone() {
	local zone a f now
	DNSP_ACME_ZONE=''
	compgen -G "$DNSP_CONF_DIR/*.conf" > /dev/null || return 1
	dnsp_zones_fresh
	[ -n "${DNS_ACCOUNT_ZONES+set}" ] || dns_account_zones_load
	zone=$(dns_account_zone "$1")
	# A zone added at the provider a moment ago is not in a list up to a day old: read again, once per run, and not a
	# list read in the last five minutes.
	if [ -z "$zone" ] && [ -z "${DNSP_ACME_REREAD-}" ]; then
		DNSP_ACME_REREAD=1
		now=$(date +%s)
		while IFS= read -r a; do
			[ -n "$a" ] || continue
			f="$DNSP_CACHE/$a.zones"
			[ -f "$f" ] && [ $((now - $(stat -c %Y "$f"))) -lt 300 ] && continue
			dnsp_zones_refresh "$a" > /dev/null 2>&1
		done <<< "$(dnsp_accounts)"
		dns_account_zones_load
		zone=$(dns_account_zone "$1")
	fi
	[ -n "$zone" ] || return 1
	DNSP_ACME_ZONE="$zone $(dns_zone_account "$zone")"
	a=${DNSP_ACME_ZONE#* }
	dnsp_account_acme "${a%% *}" || {
		DNSP_ACME_ZONE=''
		return 1
	}
}

# dnsp_account_acme ACCOUNT: whether its driver takes DNS-01. A driver says no with DNSP_<PROVIDER>_ACME=no; loaded in
# a subshell, so the caller's DNSP_* stay as they were.
dnsp_account_acme() {
	(
		dnsp_load "$1" || exit 1
		v="DNSP_${DNSP_PROVIDER^^}_ACME"
		[ "${!v-}" != no ]
	)
}

# dnsp_acme_log NAME LINE: into the sync log beside the zone writes, as section acme with this process as its id.
dnsp_acme_log() {
	(
		umask 077
		printf '%s\t%s\tacme\t%s\t%s\t%s\t%s\n' "$(date '+%F %T')" "${DNSP_ACME_ZONE%% *}" "$1" "$DNSP_ACCOUNT" "$$" \
			"${2//$'\n'/ }" >> /var/log/hestia/dns-sync.log
	)
}

dnsp_acme_note() {
	local f="$DNSP_CACHE/acme"
	{
		[ -f "$f" ] && cat "$f"
		printf '%s\t%s\t%s\n' "$(date +%s)" "$$" "$1"
	} | dnsp_write "$f"
}

# dnsp_acme_set NAME VALUE: the TXT _acme-challenge.NAME with VALUE added beside whatever is there. rc as dnsp_call,
# 3 when no account holds the zone.
dnsp_acme_set() {
	local zone account ref rel tmp rc
	dnsp_acme_zone "$1" || return 3
	read -r zone account ref <<< "$DNSP_ACME_ZONE"
	dnsp_load "$account" || return 2
	rel=_acme-challenge
	[ "$1" = "$zone" ] || rel+=".${1%."$zone"}"
	# Noted before the write: a run killed in between leaves a note for a record that may exist, never the reverse.
	dnsp_locked acme dnsp_acme_note "$zone"$'\t'"$account"$'\t'"$ref"$'\t'"$rel"$'\t'"$2"
	tmp=$(mktemp) || return 2
	printf 'add\t%s\tTXT\t\t60\t%s\n' "$rel" "$2" > "$tmp"
	dnsp_acme_log "$1" "add"$'\t'"$rel"$'\t'"TXT"$'\t\t'"60"$'\t'"$2"
	dnsp_call change "$zone" "$ref" "$tmp" > /dev/null
	rc=$?
	rm -f "$tmp"
	[ "$rc" = 0 ] || dnsp_acme_log "$1" "result"$'\t'"refused: $DNSP_ERROR"
	return "$rc"
}

# dnsp_acme_wait NAME VALUE SECONDS: until every name server the zone names answers VALUE at _acme-challenge.NAME,
# asked directly: a resolver could hold an older answer. rc 1 when that takes longer.
dnsp_acme_wait() {
	local zone="${DNSP_ACME_ZONE%% *}" end ns n left
	end=$(($(date +%s) + $3))
	ns=$(public_dig +short +time=2 +tries=1 NS "$zone" | tr '[:upper:]' '[:lower:]' | sed -n 's/\.$//; /^[a-z0-9.-]*$/p')
	[ -n "$ns" ] || return 1
	while :; do
		left=0
		for n in $ns; do
			dig +short +norecurse +time=3 +tries=1 @"$n" TXT "_acme-challenge.$1" 2> /dev/null | grep -qxF "\"$2\"" \
				|| left=$((left + 1))
		done
		[ "$left" = 0 ] && return 0
		[ "$(date +%s)" -lt "$end" ] || return 1
		sleep 2
	done
}

# dnsp_acme_clear PID|stale: the noted records of that run, or those older than an hour (no run takes that long),
# removed at their provider. A note goes once the zone no longer holds its record; a failed removal keeps it.
dnsp_acme_clear() {
	dnsp_locked acme dnsp_acme_clear_locked "$1"
}

dnsp_acme_clear_locked() {
	local f="$DNSP_CACHE/acme" now sel zone account ref keep='' tmp rows rc left
	[ -s "$f" ] || return 0
	now=$(date +%s)
	sel=$(awk -F '\t' -v w="$1" -v n="$now" 'NF && (w == "stale" ? n - $1 > 3600 : $2 == w)' "$f")
	[ -n "$sel" ] || return 0
	tmp=$(mktemp) || return 2
	while IFS=$'\t' read -r zone account ref; do
		[ -n "$zone" ] || continue
		DNSP_ACME_ZONE="$zone $account $ref"
		if ! dnsp_load "$account"; then
			keep+=$(awk -F '\t' -v z="$zone" -v a="$account" '$3 == z && $4 == a' <<< "$sel")$'\n'
			continue
		fi
		# A rem names the value as stored, which a provider may keep quoted (OVH): the note's value finds it.
		rc=0
		dnsp_call records "$zone" "$ref" > "$tmp" || rc=2
		rows=$(awk -F '\t' -v z="$zone" -v a="$account" '
			NR == FNR { if ($2 == "TXT") h[$1 "\t" $5] = h[$1 "\t" $5] "\n" $7; next }
			$3 == z && $4 == a && (($6 "\t" $7) in h) { n = split(substr(h[$6 "\t" $7], 2), r, "\n")
				for (i = 1; i <= n; i++) print "rem\t" $6 "\tTXT\t\t\t" r[i] }' "$tmp" - <<< "$sel" | sort -u)
		if [ "$rc" = 0 ] && [ -n "$rows" ]; then
			printf '%s\n' "$rows" > "$tmp"
			dnsp_acme_log "$zone" "$(cut -f 2,6 <<< "$rows" | paste -sd ' ')"
			dnsp_call change "$zone" "$ref" "$tmp" > /dev/null
			rc=$?
			# A rem matching nothing answers success as well, so the zone is read again.
			[ "$rc" = 0 ] && dnsp_call records "$zone" "$ref" > "$tmp" || rc=2
		fi
		if [ "$rc" != 0 ]; then
			dnsp_acme_log "$zone" "result"$'\t'"not removed: $DNSP_ERROR"
			keep+=$(awk -F '\t' -v z="$zone" -v a="$account" '$3 == z && $4 == a' <<< "$sel")$'\n'
			continue
		fi
		left=$(awk -F '\t' -v z="$zone" -v a="$account" 'NR == FNR { if ($2 == "TXT") h[$1 "\t" $5] = 1; next }
			$3 == z && $4 == a && (($6 "\t" $7) in h)' "$tmp" - <<< "$sel")
		[ -z "$left" ] \
			|| dnsp_acme_log "$zone" "result"$'\t'"not removed: $(cut -f 6 <<< "$left" | paste -sd ' ') still in the zone"
		keep+="$left"$'\n'
	done <<< "$(cut -f 3-5 <<< "$sel" | sort -u)"
	rm -f "$tmp"
	awk -F '\t' 'NR == FNR { if (NF) s[$0] = 1; next } !($0 in s)' <(printf '%s\n' "$sel") "$f" \
		| cat - <(sed '/^$/d' <<< "$keep") | dnsp_write "$f"
}

# DNS provider driver: InterNetX AutoDNS, JSON API. Sourced by include/dns-provider.sh, which sets DNSP_KEY,
# DNSP_CONTEXT and DNSP_ACCOUNT. Key rights: zone query, 0202002 (stream), zone update bulk (PATCH); never the
# zone update itself, whose PUT replaces the whole zone without locking.

# Fixed, never from the environment: whoever sets the URL is sent the key.
DNSP_AUTODNS_URL=https://api.autodns.com/v1

# dnsp_autodns_req METHOD PATH [BODY]: the answer's JSON into DNSP_BODY. rc 1 when the key is refused, 2 for any
# other failure, with the provider's text in DNSP_ERROR. Globals, not stdout: a $() would lose DNSP_ERROR with its
# subshell. The key travels on stdin, never in the process arguments. A 429 (the limit is per IP, shared behind a
# NAT) is tried once more.
dnsp_autodns_req() {
	local out code body=() json text try max=20
	[ -n "${3-}" ] && body=(-H 'Content-Type: application/json' --data-binary "$3")
	# A read is cut short and tried again (h-sync-dns-zone); a write cut short may still have gone through.
	[ "$1" = GET ] && max=10
	for try in 1 2; do
		dnsp_throttle 0.4
		out=$(printf 'header = "X-Domainrobot-Api-Key: %s"\n' "$DNSP_KEY" \
			| curl -sS --connect-timeout 5 -m "$max" -K - -X "$1" -A "HestiaRE/${VERSION:-0}" \
				-H "X-Domainrobot-Context: ${DNSP_CONTEXT:-4}" "${body[@]}" -w '\n%{http_code}' "$DNSP_AUTODNS_URL$2" 2>&1)
		code=${out##*$'\n'}
		[ "$code" = 429 ] && [ "$try" = 1 ] || break
		sleep 1
	done
	json=${out%$'\n'*}
	DNSP_BODY=''
	text=$(jq -r '[.messages[]?.text, .status.text] | map(select(. != null and . != "")) | first // empty' \
		<<< "$json" 2> /dev/null)
	case "$code" in
		2??) ;;
		401 | 403)
			DNSP_ERROR="key refused: ${text:-HTTP $code}"
			return 1
			;;
		*)
			DNSP_ERROR="${text:-HTTP ${code:-none}: ${json:0:200}}"
			return 2
			;;
	esac
	if [ "$(jq -r '.status.type // empty' <<< "$json" 2> /dev/null)" != 'SUCCESS' ]; then
		DNSP_ERROR="${text:-no SUCCESS in the answer}"
		return 2
	fi
	DNSP_BODY=$json
}

dnsp_autodns_hello() {
	dnsp_autodns_req GET /hello
}

# Zones of the account, "ZONE<TAB>REF" per line; REF is the virtual name server the record calls need.
dnsp_autodns_zones() {
	local off=0 page n
	while :; do
		dnsp_autodns_req POST /zone/_search "{\"view\":{\"limit\":100,\"offset\":$off}}" || return
		page=$DNSP_BODY
		# A name that is no host name would end up in file names, arguments and the table columns.
		jq -r '.data[]? | [(.origin | ascii_downcase), (.virtualNameServer | ascii_downcase)]
			| select(all(test("^[a-z0-9_]([a-z0-9_.-]*[a-z0-9])?$"))) | join("\t")' <<< "$page"
		n=$(jq '.data | length' <<< "$page")
		[ "$n" -ge 100 ] || return 0
		off=$((off + 100))
	done
}

# dnsp_autodns_records ZONE REF: "REL TYPE PRIORITY TTL VALUE FLAG RAW", REL relative to the zone and @ for the
# apex, targets as absolute names, RAW the value as stored, which a rem has to name. The main IP is no record but
# the apex address (FLAG main); wwwInclude serves the whole apex at www as well (FLAG include), next to any www
# record of its own; the zone's name servers come as apex NS (FLAG ns). FLAG ctl: DNSP_ROWS_JQ.
dnsp_autodns_records() {
	dnsp_autodns_req GET "/zone/$1/$2" || return
	jq -r --arg z "$1" "$DNSP_ROWS_JQ"'
		def abs: if endswith(".") then ascii_downcase elif . == "@" or . == "" then "\($z)." else "\(. | ascii_downcase).\($z)." end;
		.data[0] as $d
		| [ (if ($d.main.address // "") != "" then
				{rel: "@", type: (if ($d.main.address | test(":")) then "AAAA" else "A" end), prio: "",
				 ttl: ($d.main.ttl // ""), value: $d.main.address, flag: "main", raw: $d.main.address} else empty end),
			($d.resourceRecords[]? | {rel: (if (.name // "") == "" then "@" else (.name | ascii_downcase) end),
				type: .type, prio: (.pref // ""), ttl: (.ttl // ""),
				value: (if (.type | IN("MX", "CNAME", "NS", "PTR", "ALIAS")) then (.value | abs) else .value end), flag: "",
				raw: .value}),
			($d.nameServers[]? | {rel: "@", type: "NS", prio: "", ttl: "", value: (.name | ascii_downcase | rtrimstr(".") + "."),
				flag: "ns", raw: .name}) ]
		| . + (if $d.wwwInclude then [ .[] | select(.rel == "@" and (.type | IN("A", "AAAA")))
				| .rel = "www" | .flag = "include" ] else [] end)
		| .[] | rows' <<< "$DNSP_BODY"
}

# dnsp_autodns_change ZONE REF FILE: the "add|rem REL TYPE PRIORITY TTL VALUE" lines of FILE as one stream. A rem
# names the RAW value and no TTL: the provider matches it literally, a stored relative target is no absolute one,
# and a rem matching nothing still answers SUCCESS, so only a re-read proves it.
dnsp_autodns_change() {
	local body
	body=$(jq -R -n '[inputs | select(length > 0) | split("\t")
		| {op: .[0], r: ({name: (if .[1] == "@" then "" else .[1] end), type: .[2], value: .[5]}
			+ (if (.[2] | IN("MX", "SRV")) and .[3] != "" then {pref: (.[3] | tonumber)} else {} end)
			+ (if .[0] == "add" and .[4] != "" then {ttl: (.[4] | tonumber)} else {} end))}]
		| {adds: [.[] | select(.op == "add") | .r], rems: [.[] | select(.op == "rem") | .r]}' < "$3") || {
		DNSP_ERROR='unreadable change list'
		return 2
	}
	dnsp_autodns_req POST "/zone/$1/_stream" "$body"
}

# dnsp_autodns_main ZONE REF ADDRESS TTL: the main IP. A PATCH changes only the fields it names.
dnsp_autodns_main() {
	local body
	body=$(jq -n --arg z "$1" --arg a "$3" --arg t "$4" '{origin: $z, main: ({address: $a}
		+ (if $t != "" then {ttl: ($t | tonumber)} else {} end))}') || return 2
	dnsp_autodns_req PATCH "/zone/$1/$2" "$body"
}

# dnsp_autodns_include ZONE REF true|false: whether www serves the apex (wwwInclude), by the same PATCH.
dnsp_autodns_include() {
	local body
	body=$(jq -n --arg z "$1" --argjson i "$3" '{origin: $z, wwwInclude: $i}') || return 2
	dnsp_autodns_req PATCH "/zone/$1/$2" "$body"
}

# DNS provider driver: NameSilo, API version 1 with JSON answers. Sourced by include/dns-provider.sh, which sets
# DNSP_KEY (the key from NameSilo's API Manager). The API takes the key only as a URL parameter and every operation
# only as GET, so the whole URL goes to curl on stdin and never into an argument, a message or a log.

# Fixed, never from the environment: whoever sets the URL is sent the key.
DNSP_NAMESILO_URL=https://www.namesilo.com/api
# The name servers NameSilo serves its zones from; the record list has no NS. A renamed set makes every zone
# "different" and blocks the writes, never the reverse.
DNSP_NAMESILO_NS='ns1.dnsowl.com ns2.dnsowl.com ns3.dnsowl.com'
# NameSilo refuses a TTL below this (reply 280); a shorter one asked for is raised to it.
DNSP_NAMESILO_TTL_MIN=3600
# No DNS-01: NameSilo publishes in batches minutes apart (measured 3 to over 9), and its anycast nodes answer from
# different zone versions meanwhile, so a challenge seen on every name server can still fail at Let's Encrypt.
DNSP_NAMESILO_ACME=no

# dnsp_namesilo_req OPERATION [QUERY]: the answer's JSON into DNSP_BODY. QUERY is url-encoded already. rc 1 when the
# key is refused, 2 for any other failure, the provider's text in DNSP_ERROR. Globals, not stdout: a $() would lose
# DNSP_ERROR.
dnsp_namesilo_req() {
	local out code json rcode text try
	# The key is spliced into curl's config: anything but letters and digits could end its quoted URL.
	[[ "$DNSP_KEY" =~ ^[A-Za-z0-9]+$ ]] || {
		DNSP_ERROR='key refused: a NameSilo key is letters and digits only'
		return 1
	}
	# No limit showed at 40 calls in a row and no answer names one, so a 429 waits a fixed 5 s, once.
	for try in 1 2; do
		dnsp_throttle 0.3
		out=$(printf 'url = "%s/%s?version=1&type=json&key=%s%s"\n' "$DNSP_NAMESILO_URL" "$1" "$DNSP_KEY" "${2:+&$2}" \
			| curl -sS --connect-timeout 5 -m 30 -K - -A "HestiaRE/${VERSION:-0}" -w '\n%{http_code}' 2>&1)
		code=${out##*$'\n'}
		[ "$code" = 429 ] && [ "$try" = 1 ] || break
		sleep 5
	done
	json=${out%$'\n'*}
	DNSP_BODY=''
	read -r rcode text < <(jq -r '[(.reply.code // "-" | tostring), (.reply.detail // "")] | join(" ")' <<< "$json" 2> /dev/null)
	if [ "$rcode" = 300 ] && [ "$code" = 200 ]; then
		DNSP_BODY=$json
		return 0
	fi
	case "$rcode" in
		# No key, a wrong one, a sub-account, or an address the key is not allowed from.
		109 | 110 | 111 | 112 | 113)
			DNSP_ERROR="key refused: ${text:-reply $rcode}"
			return 1
			;;
		- | '')
			# curl's own message carries the URL, and with it the key: only the status goes out.
			[[ "$code" =~ ^[0-9]{3}$ ]] || code=none
			DNSP_ERROR="HTTP $code: no NameSilo answer"
			;;
		*)
			DNSP_ERROR="${text:-no detail} (reply $rcode)"
			;;
	esac
	return 2
}

dnsp_namesilo_hello() {
	dnsp_namesilo_req listDomains
}

# Zones of the account, "ZONE<TAB>REF"; the API names a zone by its domain alone, so REF is a mere "-".
dnsp_namesilo_zones() {
	local page=1 total
	while :; do
		dnsp_namesilo_req listDomains "page=$page&pageSize=500" || return
		# A name that is no host name would end up in file names, arguments and the table columns.
		jq -r '.reply.domains // [] | if type == "array" then .[] else . end | [(.domain | ascii_downcase), "-"]
			| select(.[0] | test("^[a-z0-9_]([a-z0-9_.-]*[a-z0-9])?$")) | join("\t")' <<< "$DNSP_BODY"
		total=$(jq -r '.reply.pager.total // empty' <<< "$DNSP_BODY")
		# Without the pager a full page would end the list in silence, so only a short one may.
		if ! [[ "$total" =~ ^[0-9]+$ ]]; then
			[ "$(jq -r '.reply.domains // [] | if type == "array" then length else 1 end' <<< "$DNSP_BODY")" -lt 500 ] \
				&& return 0
			DNSP_ERROR="listDomains page $page came without its pager, the zone list would be cut short"
			return 2
		fi
		[ $((page * 500)) -lt "$total" ] || return 0
		page=$((page + 1))
	done
}

# dnsp_namesilo_records ZONE REF: "REL TYPE PRIORITY TTL VALUE FLAG RAW" as autodns.sh prints them. The API names a
# record relative to the zone (@ for the apex), stores a value as sent (a target with or without its final dot, a TXT
# unquoted, a quote part of the text), keeps the priority apart as distance and joins SRV and CAA with colons.
dnsp_namesilo_records() {
	dnsp_namesilo_req dnsListRecords "domain=$(jq -rn --arg z "$1" '$z | @uri')" || return
	jq -r --arg z "$1" --arg ns "$DNSP_NAMESILO_NS" "$DNSP_ROWS_JQ"'
		def abs: ascii_downcase | rtrimstr(".") + ".";
		[ (.reply.resource_record // [] | if type == "array" then .[] else . end
			| (.host // "" | ascii_downcase | rtrimstr(".")) as $h | (.value // "" | tostring) as $c
			| {rel: (if $h == "@" or $h == "" or $h == $z then "@" else ($h | rtrimstr(".\($z)")) end), type: .type,
				prio: (if (.type | IN("MX", "SRV")) then (.distance // "") else "" end), ttl: (.ttl // ""),
				value: (if (.type | IN("MX", "CNAME")) then ($c | abs)
					elif .type == "SRV" then ($c | split(":") | (.[0:2] | join(" ")) + " " + (.[2:] | join(":") | abs))
					elif .type == "CAA" then ($c | split(":") | "\(.[0]) \(.[1]) \"\(.[2:] | join(":"))\"")
					else $c end), flag: "", raw: $c}),
			($ns | split(" ")[] | {rel: "@", type: "NS", prio: "", ttl: "", value: "\(.).", flag: "ns", raw: .}) ]
		| .[] | rows' <<< "$DNSP_BODY"
}

# dnsp_namesilo_change ZONE REF FILE: the "add|rem REL TYPE PRIORITY TTL VALUE" lines of FILE, one request each, as
# the API has no batch. A rem names the RAW value; its record id comes from a fresh read, and a rem that finds no
# record stops the run before the first write. Order: rems that make room (a CNAME, anything at a name a CNAME comes
# to: the API refuses a CNAME beside another record), then the adds, then the other rems, so a name keeps answering in
# between. The first failure stops the run, and DNSP_ERROR says how many changes went out before it.
dnsp_namesilo_change() {
	local ops line op query n=0 total rc
	dnsp_namesilo_req dnsListRecords "domain=$(jq -rn --arg z "$1" '$z | @uri')" || return
	ops=$(jq -R -n -r --arg z "$1" --argjson cur "$DNSP_BODY" --argjson min "$DNSP_NAMESILO_TTL_MIN" '
		[inputs | select(length > 0) | split("\t")
			| {op: .[0], rel: .[1], type: .[2], prio: .[3], ttl: .[4], value: .[5]}] as $l
		| [$l[] | select(.op == "add" and .type == "CNAME") | .rel] as $alone
		| def host: ascii_downcase | rtrimstr(".") | if . == "" or . == $z then "@" else rtrimstr(".\($z)") end;
		def rec($r): ($cur.reply.resource_record // [] | if type == "array" then . else [.] end)
			| map(select((.host // "" | host) == $r.rel and .type == $r.type and (.value | tostring) == $r.value
				and ($r.prio == "" or (.type | IN("MX", "SRV") | not) or ((.distance // "") | tostring) == $r.prio))) | first;
		def rank: if .op == "rem" and (.type == "CNAME" or (.rel | IN($alone[]))) then 0 elif .op == "add" then 1 else 2 end;
		$l | sort_by(rank)[]
		| if .op == "rem" then (rec(.) | .record_id // "" | tostring) as $id
				| if $id == "" then "missing\t\(.rel) \(.type) \(.value)" else "rem\tdomain=\($z | @uri)&rrid=\($id | @uri)" end
			else "add\t" + ([["domain", $z], ["rrtype", .type], ["rrhost", (if .rel == "@" then "" else .rel end)],
				["rrvalue", (if .type == "SRV" then (.value | split(" ") | join(":"))
					elif .type == "CAA" then (.value | capture("^(?<f>[0-9]+) +(?<t>[A-Za-z]+) +\"?(?<v>.*?)\"?$")
						| "\(.f):\(.t):\(.v)") else .value end)]]
				+ (if (.type | IN("MX", "SRV")) and .prio != "" then [["rrdistance", .prio]] else [] end)
				+ (if .ttl != "" then [["rrttl", ([(.ttl | tonumber), $min] | max | tostring)]] else [] end)
				| map("\(.[0])=\(.[1] | @uri)") | join("&")) end' < "$3") || {
		DNSP_ERROR='unreadable change list'
		return 2
	}
	line=$(grep -m1 '^missing' <<< "$ops") && {
		DNSP_ERROR="no record to remove at the provider: ${line#*$'\t'}, nothing written"
		return 2
	}
	total=$(grep -c . <<< "$ops")
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		op=${line%%$'\t'*}
		query=${line#*$'\t'}
		if [ "$op" = rem ]; then
			dnsp_namesilo_req dnsDeleteRecord "$query"
		else
			dnsp_namesilo_req dnsAddRecord "$query"
		fi
		rc=$?
		# The exact record exists already: what the add wanted is there.
		if [ "$rc" = 2 ] && [ "$op" = add ] && [[ "$DNSP_ERROR" = *'already exists (reply 280)' ]]; then
			rc=0
			DNSP_ERROR=''
		fi
		if [ "$rc" != 0 ]; then
			DNSP_ERROR="after $n of $total changes: $DNSP_ERROR"
			return "$rc"
		fi
		n=$((n + 1))
	done <<< "$ops"
}

# DNS provider driver: OVHcloud, API 1.0. Sourced by include/dns-provider.sh, which sets DNSP_KEY (application key),
# DNSP_SECRET (application secret), DNSP_CONSUMER (consumer key) and DNSP_REGION (eu, ca or us). Every request is
# signed with the secret; the consumer key needs GET /domain/zone and GET, POST and DELETE /domain/zone/*.
# A write reaches the name servers only with the zone's refresh, which ends every change.

# The regions an account can be in; h-add-dns-provider takes one of them in place of a context.
DNSP_OVH_REGIONS='eu ca us'

# dnsp_ovh_url: the API of the account's region. Fixed, never from the environment: whoever sets the URL is sent
# the key.
dnsp_ovh_url() {
	case "${DNSP_REGION:-eu}" in
		eu) echo https://eu.api.ovh.com/1.0 ;;
		ca) echo https://ca.api.ovh.com/1.0 ;;
		us) echo https://api.us.ovhcloud.com/1.0 ;;
		*) return 1 ;;
	esac
}

# dnsp_ovh_time: the provider's clock minus ours, once per process; a signature more than a few minutes off is refused.
dnsp_ovh_time() {
	local now
	[ -n "${DNSP_OVH_SKEW-}" ] && return 0
	now=$(curl -sS --connect-timeout 5 -m 10 -A "HestiaRE/${VERSION:-0}" "$1/auth/time" 2> /dev/null)
	[[ "$now" =~ ^[0-9]{10,}$ ]] || return 1
	DNSP_OVH_SKEW=$((now - $(date +%s)))
}

# dnsp_ovh_req METHOD PATH [BODY]: the answer's JSON into DNSP_BODY. rc 1 when the key is refused, 2 for any other
# failure, the provider's text in DNSP_ERROR. Globals, not stdout: a $() would lose DNSP_ERROR. Key, consumer key and
# signature travel as headers on stdin; the secret only enters the hash, through a pipe. A 429 waits once.
dnsp_ovh_req() {
	local base url out code json text class body=${3-} try wait ts sig
	base=$(dnsp_ovh_url) || {
		DNSP_ERROR="unknown OVH region: ${DNSP_REGION-}"
		return 2
	}
	dnsp_ovh_time "$base" || {
		DNSP_ERROR='no time from the OVH API, a request cannot be signed'
		return 2
	}
	url=$base$2
	for try in 1 2; do
		dnsp_throttle 0.05
		ts=$(($(date +%s) + DNSP_OVH_SKEW))
		sig=$(printf '%s+%s+%s+%s+%s+%s' "${DNSP_SECRET-}" "${DNSP_CONSUMER-}" "$1" "$url" "$body" "$ts" | sha1sum)
		out=$(printf 'header = "X-Ovh-%s"\n' "Application: $DNSP_KEY" "Consumer: ${DNSP_CONSUMER-}" "Timestamp: $ts" \
			"Signature: \$1\$${sig%% *}" \
			| curl -sS --connect-timeout 5 -m 20 -K - -X "$1" -A "HestiaRE/${VERSION:-0}" \
				-H 'Content-Type: application/json' ${body:+--data-binary "$body"} \
				-w '\n%header{retry-after} %{http_code}' "$url" 2>&1)
		code=${out##*$'\n'}
		wait=${code% *}
		code=${code##* }
		[ "$code" = 429 ] && [ "$try" = 1 ] || break
		[[ "$wait" =~ ^[0123456789]{1,2}$ ]] && [ "$wait" -le 10 ] || wait=2
		sleep "$wait"
	done
	json=${out%$'\n'*}
	DNSP_BODY=''
	# A DELETE and the refresh answer a bare null.
	if [[ "$code" = 2?? ]] && jq . <<< "$json" > /dev/null 2>&1; then
		DNSP_BODY=$json
		return 0
	fi
	read -r class text < <(jq -r '[(.class // "-"), (.message // "")] | join(" ")' <<< "$json" 2> /dev/null)
	case "$class:$text" in
		# A wrong application key, consumer key or secret, an expired or unvalidated credential, a right the key lacks.
		Client::Forbidden:* | Client::BadRequest:'Invalid signature'* | Client::BadRequest:'Missing X-Ovh'*)
			DNSP_ERROR="key refused: ${text:-$class}"
			return 1
			;;
		-:* | :*)
			text=${json//[$'\r\n']/ }
			text=${text%"${text##*[! ]}"}
			DNSP_ERROR="HTTP ${code:-none}: ${text:0:200}"
			;;
		*)
			DNSP_ERROR="${text:-no message} ($class)"
			;;
	esac
	return 2
}

# A credential the account owner has not validated yet answers, but with nothing granted.
dnsp_ovh_hello() {
	[ -n "${DNSP_SECRET-}" ] && [ -n "${DNSP_CONSUMER-}" ] || {
		DNSP_ERROR='key refused: OVH needs the application key, the application secret and the consumer key'
		return 1
	}
	dnsp_ovh_req GET /auth/currentCredential || return
	[ "$(jq -r '.status // empty' <<< "$DNSP_BODY")" = 'validated' ] && return 0
	DNSP_ERROR="key refused: the consumer key is $(jq -r '.status // "unknown"' <<< "$DNSP_BODY"), not validated"
	return 1
}

# Zones of the account, "ZONE<TAB>REF"; the API names a zone by its domain alone, so REF is a mere "-".
dnsp_ovh_zones() {
	dnsp_ovh_req GET /domain/zone || return
	# A name that is no host name would end up in file names, arguments and the table columns.
	jq -r '.[]? | [ascii_downcase, "-"] | select(.[0] | test("^[a-z0-9_]([a-z0-9_.-]*[a-z0-9])?$")) | join("\t")' \
		<<< "$DNSP_BODY"
}

# dnsp_ovh_read ZONE: every record of ZONE as one JSON array into DNSP_ZONE; the API lists ids and gives one record
# per request.
dnsp_ovh_read() {
	local id all=''
	dnsp_ovh_req GET "/domain/zone/$1/record" || return
	for id in $(jq -r '.[]? | tostring | select(test("^[0-9]+$"))' <<< "$DNSP_BODY"); do
		dnsp_ovh_req GET "/domain/zone/$1/record/$id" || return
		all+=$DNSP_BODY$'\n'
	done
	DNSP_ZONE=$(jq -s -c . <<< "$all")
}

# The jq both verbs read a stored record by. OVH keeps a priority inside the target ("10 mail."), a target relative
# to the zone as sent, and a TXT in zone file form: quoted, escaped, cut into strings of 255. SPF, DKIM and DMARC are
# its own record types that it serves as TXT.
DNSP_OVH_JQ='
	def abs: if endswith(".") then ascii_downcase elif . == "@" or . == "" then "\($z)."
		else "\(ascii_downcase).\($z)." end;
	def txt: if startswith("\"") then [scan("\"((?:[^\"\\\\]|\\\\.)*)\"")[0] | gsub("\\\\(?<c>.)"; .c)] | join("")
		else . end;
	def typ: if IN("SPF", "DKIM", "DMARC") then "TXT" else . end;
	def rec: (.subDomain // "" | ascii_downcase) as $s | (.target // "" | tostring) as $t | (.fieldType | typ) as $y
		| ($t | split(" ")) as $w
		| {id: (.id | tostring), rel: (if $s == "" then "@" else $s end), type: $y,
			prio: (if $y | IN("MX", "SRV") then $w[0] else "" end), ttl: (if (.ttl // 0) == 0 then "" else .ttl end),
			value: (if $y == "MX" then ($w[1:] | join(" ") | abs)
				elif $y == "SRV" then ($w[1:3] + [$w[3:] | join(" ") | abs] | join(" "))
				elif $y | IN("CNAME", "NS", "PTR", "DNAME") then ($t | abs)
				elif $y == "TXT" then ($t | txt) else $t end),
			flag: (if $y == "NS" and $s == "" then "ns" else "" end), raw: $t};
'

# dnsp_ovh_records ZONE REF: "REL TYPE PRIORITY TTL VALUE FLAG RAW" as autodns.sh prints them. The apex NS records are
# the ones the zone is served with (FLAG ns).
dnsp_ovh_records() {
	dnsp_ovh_read "$1" || return
	jq -r --arg z "$1" "$DNSP_OVH_JQ$DNSP_ROWS_JQ"'.[] | rec | rows' <<< "$DNSP_ZONE"
}

# dnsp_ovh_change ZONE REF FILE: the "add|rem REL TYPE PRIORITY TTL VALUE" lines of FILE, one request each, as the API
# has no batch, then the refresh that publishes them. A rem names the RAW value and finds its record id in a fresh
# read; a rem that finds none stops the run before the first write. The API takes the same record twice, so an add
# whose record is there already is left out. Order: rems that make room (a CNAME, anything at a name a CNAME comes to:
# the API refuses a CNAME beside other data), then the adds, then the other rems. A failure stops the run and still
# refreshes, so the zone serves what the API holds; DNSP_ERROR says how many changes went out before it.
dnsp_ovh_change() {
	local ops line op arg n=0 total rc=0 err
	dnsp_ovh_read "$1" || return
	ops=$(jq -R -n -r --arg z "$1" --argjson cur "$DNSP_ZONE" "$DNSP_OVH_JQ"'
		[$cur[] | rec] as $have
		| [inputs | select(length > 0) | split("\t")
			| {op: .[0], rel: .[1], type: .[2], prio: .[3], ttl: .[4], value: .[5]}] as $l
		| [$l[] | select(.op == "add" and .type == "CNAME") | .rel] as $alone
		| def rank: if .op == "rem" and (.type == "CNAME" or (.rel | IN($alone[]))) then 0
			elif .op == "add" then 1 else 2 end;
		def target: if .type | IN("MX", "SRV") then "\(.prio) \(.value)"
			elif .type == "TXT" then [.value | range(0; length; 255) as $i | .[$i:$i + 255]
				| "\"" + gsub("(?<c>[\"\\\\])"; "\\\(.c)") + "\""] | join(" ")
			else .value end;
		def pick($o; $used): [$have[] | select(.rel == $o.rel and .type == $o.type and .raw == $o.value) | .id] - $used
			| first;
		# A record this list removes does not count as there for an add.
		(reduce ($l | sort_by(rank)[] | select(.op == "rem")) as $o ([]; pick($o; .) as $id
			| if $id == null then . else . + [$id] end)) as $gone
		| reduce ($l | sort_by(rank)[]) as $o ({used: [], out: []};
			if $o.op == "rem" then
				pick($o; .used) as $id
				| if $id == null then .out += ["missing\t\($o.rel) \($o.type) \($o.value)"]
					else .used += [$id] | .out += ["rem\t\($id)"] end
			elif any($have[]; (.id | IN($gone[]) | not) and .rel == $o.rel and .type == $o.type and .value == $o.value
				and ($o.prio == "" or (.prio | tostring) == $o.prio)) then .
			else .out += ["add\t" + ({fieldType: $o.type, subDomain: (if $o.rel == "@" then "" else $o.rel end),
				target: ($o | target)} + (if $o.ttl != "" then {ttl: ($o.ttl | tonumber)} else {} end) | tojson)] end)
		| .out[]' < "$3") || {
		DNSP_ERROR='unreadable change list'
		return 2
	}
	line=$(grep -m1 '^missing' <<< "$ops") && {
		DNSP_ERROR="no record to remove at the provider: ${line#*$'\t'}, nothing written"
		return 2
	}
	total=$(grep -c . <<< "$ops")
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		op=${line%%$'\t'*}
		arg=${line#*$'\t'}
		if [ "$op" = rem ]; then
			dnsp_ovh_req DELETE "/domain/zone/$1/record/$arg"
		else
			dnsp_ovh_req POST "/domain/zone/$1/record" "$arg"
		fi
		rc=$?
		[ "$rc" = 0 ] || break
		n=$((n + 1))
	done <<< "$ops"
	[ "$n" = 0 ] && [ "$rc" = 0 ] && return 0
	[ "$n" = 0 ] && {
		DNSP_ERROR="after 0 of $total changes: $DNSP_ERROR"
		return "$rc"
	}
	err=$DNSP_ERROR
	if ! dnsp_ovh_req POST "/domain/zone/$1/refresh"; then
		err="after $n of $total changes${err:+: $err}; the refresh failed, the name servers do not serve them"
		DNSP_ERROR="$err: $DNSP_ERROR"
		return 2
	fi
	[ "$rc" = 0 ] && return 0
	DNSP_ERROR="after $n of $total changes: $err"
	return "$rc"
}

# DNS provider driver: Porkbun, JSON API v3. Sourced by include/dns-provider.sh, which sets DNSP_KEY (API key, pk1_)
# and DNSP_SECRET (secret API key, sk1_). Key rights: read and dns. A domain answers only with API access on at
# Porkbun (per domain, or Opt In All Domains); listAll's apiAccess does not show the latter, so only the records
# call tells, and its refusal names the switch.

# Fixed, never from the environment: whoever sets the URL is sent the key.
DNSP_PORKBUN_URL=https://api.porkbun.com/api/json/v3
# The name servers Porkbun serves from; the record list has none of them (older zones carry apex NS under other
# names, which stay foreign records). A renamed set makes every zone "different" and blocks the writes, never the reverse.
DNSP_PORKBUN_NS='curitiba.ns.porkbun.com fortaleza.ns.porkbun.com maceio.ns.porkbun.com salvador.ns.porkbun.com'

# dnsp_porkbun_req PATH [BODY]: a POST, the answer's JSON into DNSP_BODY. rc 1 when the key is refused, 2 for any
# other failure, the provider's text in DNSP_ERROR. Globals, not stdout: a $() would lose DNSP_ERROR. Key and secret
# travel as headers on stdin, never in the arguments or the body. A 429 waits its Retry-After (at most 10 s) once.
dnsp_porkbun_req() {
	local out code json text err body=${2-} try wait
	[ -n "$body" ] || body='{}'
	for try in 1 2; do
		dnsp_throttle 0.2
		out=$(printf 'header = "X-API-Key: %s"\nheader = "X-Secret-API-Key: %s"\n' "$DNSP_KEY" "${DNSP_SECRET-}" \
			| curl -sS --connect-timeout 5 -m 20 -K - -X POST -A "HestiaRE/${VERSION:-0}" \
				-H 'Content-Type: application/json' --data-binary "$body" \
				-w '\n%header{retry-after} %{http_code}' "$DNSP_PORKBUN_URL$1" 2>&1)
		code=${out##*$'\n'}
		wait=${code% *}
		code=${code##* }
		[ "$code" = 429 ] && [ "$try" = 1 ] || break
		[[ "$wait" =~ ^[0123456789]{1,2}$ ]] && [ "$wait" -le 10 ] || wait=2
		sleep "$wait"
	done
	json=${out%$'\n'*}
	DNSP_BODY=''
	read -r err text < <(jq -r '[(.code // "-"), (.message // "")] | join(" ")' <<< "$json" 2> /dev/null)
	if [ "$(jq -r '.status // empty' <<< "$json" 2> /dev/null)" = 'SUCCESS' ] && [[ "$code" = 2?? ]]; then
		DNSP_BODY=$json
		return 0
	fi
	case "$err" in
		API_KEY_REQUIRED | INVALID_API_KEYS_* | MISSING_SECRETAPIKEY | INVALID_USER | IP_NOT_ALLOWED | INSUFFICIENT_SCOPE | \
			ACCOUNT_VERIFICATION_REQUIRED)
			DNSP_ERROR="key refused: ${text:-$err}"
			return 1
			;;
		API_ACCESS_DISABLED)
			DNSP_ERROR="API access is off for this domain at Porkbun (domain details, API Access)"
			;;
		- | '')
			text=${json//[$'\r\n']/ }
			text=${text%"${text##*[! ]}"}
			DNSP_ERROR="HTTP ${code:-none}: ${text:0:200}"
			;;
		*)
			DNSP_ERROR="${text:-$err} ($err)"
			;;
	esac
	return 2
}

# The key is checked by its pair: a key without its secret is refused as well.
dnsp_porkbun_hello() {
	dnsp_porkbun_req /ping || return
	[ "$(jq -r '.credentialsValid // empty' <<< "$DNSP_BODY")" = 'true' ] && return 0
	DNSP_ERROR='key refused: the provider did not confirm the key'
	return 1
}

# Zones of the account, "ZONE<TAB>REF"; the API names a zone by its domain alone, so REF is a mere "-".
dnsp_porkbun_zones() {
	local start=0 page n
	while :; do
		dnsp_porkbun_req /domain/listAll "{\"start\":$start}" || return
		page=$DNSP_BODY
		# A name that is no host name would end up in file names, arguments and the table columns.
		jq -r '.domains[]? | [(.domain | ascii_downcase), "-"]
			| select(.[0] | test("^[a-z0-9_]([a-z0-9_.-]*[a-z0-9])?$")) | join("\t")' <<< "$page"
		n=$(jq '.domains | length' <<< "$page")
		[ "$n" -ge 1000 ] || return 0
		start=$((start + n))
	done
}

# dnsp_porkbun_records ZONE REF: "REL TYPE PRIORITY TTL VALUE FLAG RAW" as autodns.sh prints them. The API names
# records by their full name and stores a value as sent, a target with or without its final dot, a TXT unquoted (a
# quote is part of the text); the name servers come as apex NS (FLAG ns).
dnsp_porkbun_records() {
	dnsp_porkbun_req "/dns/retrieve/$1" || return
	jq -r --arg z "$1" --arg ns "$DNSP_PORKBUN_NS" "$DNSP_ROWS_JQ"'
		def abs: ascii_downcase | rtrimstr(".") + ".";
		[ (.records[]? | (.name // "" | ascii_downcase) as $n | (.content // "") as $c
			| {rel: (if $n == $z or $n == "" then "@" else ($n | rtrimstr(".\($z)")) end), type: .type,
				prio: (if (.type | IN("MX", "SRV")) then (.prio // "") else "" end), ttl: (.ttl // ""),
				value: (if (.type | IN("MX", "CNAME", "NS", "PTR", "ALIAS")) then ($c | abs) else $c end), flag: "",
				raw: $c}),
			($ns | split(" ")[] | {rel: "@", type: "NS", prio: "", ttl: "", value: "\(.).", flag: "ns", raw: .}) ]
		| .[] | rows' <<< "$DNSP_BODY"
}

# dnsp_porkbun_change ZONE REF FILE: the "add|rem REL TYPE PRIORITY TTL VALUE" lines of FILE, one request each, as
# there is no batch that removes. A rem names the RAW value; its record id comes from a fresh read, and a rem that
# finds no record stops the run before the first write. Order: rems that make room (a CNAME or ALIAS, anything at a
# name a CNAME or ALIAS comes to, an SPF where another SPF comes: the API refuses a second one), then the adds, then
# the other rems, so a name keeps answering in between. The first failure stops the run,
# and DNSP_ERROR says how many changes went out before it.
dnsp_porkbun_change() {
	local ops line op id body n=0 total rc
	dnsp_porkbun_req "/dns/retrieve/$1" || return
	ops=$(jq -R -n -r --arg z "$1" --argjson cur "$DNSP_BODY" '
		[inputs | select(length > 0) | split("\t")
			| {op: .[0], rel: .[1], type: .[2], prio: .[3], ttl: .[4], value: .[5]}] as $l
		| [$l[] | select(.op == "add" and (.type | IN("CNAME", "ALIAS"))) | .rel] as $alone
		| def spf: .type == "TXT" and (.value | test("^v=spf1( |$)"; "i"));
		[$l[] | select(.op == "add" and spf) | .rel] as $spf
		| def rec($r): ($cur.records // []) | map(select((.name | ascii_downcase) as $n
				| ($n == $z and $r.rel == "@") or $n == "\($r.rel).\($z)") | select(.type == $r.type and .content == $r.value
				and ($r.prio == "" or (.type | IN("MX", "SRV") | not) or ((.prio // "") | tostring) == $r.prio))) | first;
		def rank: if .op == "rem" and ((.type | IN("CNAME", "ALIAS")) or (.rel | IN($alone[])) or (spf and (.rel | IN($spf[]))))
			then 0
			elif .op == "add" then 1 else 2 end;
		$l | sort_by(rank)[]
		| if .op == "rem" then (rec(.) | .id // "" | tostring) as $id | if $id == "" then "missing\t\t\(.rel) \(.type) \(.value)"
				else "rem\t\($id)\t" end
			else "add\t\t" + ({name: (if .rel == "@" then "" else .rel end), type: .type,
				content: (if (.type | IN("MX", "CNAME", "NS", "PTR", "ALIAS")) then (.value | rtrimstr(".")) else .value end)}
				+ (if (.type | IN("MX", "SRV")) and .prio != "" then {prio: (.prio | tonumber)} else {} end)
				+ (if .ttl != "" then {ttl: (.ttl | tonumber)} else {} end) | tojson) end' < "$3") || {
		DNSP_ERROR='unreadable change list'
		return 2
	}
	line=$(grep -m1 '^missing' <<< "$ops") && {
		DNSP_ERROR="no record to remove at the provider: ${line##*$'\t'}, nothing written"
		return 2
	}
	total=$(grep -c . <<< "$ops")
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		op=${line%%$'\t'*}
		line=${line#*$'\t'}
		id=${line%%$'\t'*}
		body=${line#*$'\t'}
		if [ "$op" = rem ]; then
			dnsp_porkbun_req "/dns/delete/$1/$id"
		else
			dnsp_porkbun_req "/dns/create/$1" "$body"
		fi
		rc=$?
		# The exact record exists already: what the add wanted is there.
		[ "$rc" = 2 ] && [ "$op" = add ] && [[ "$DNSP_ERROR" = *'(DUPLICATE_RECORD)' ]] && rc=0
		if [ "$rc" != 0 ]; then
			DNSP_ERROR="after $n of $total changes: $DNSP_ERROR"
			return "$rc"
		fi
		n=$((n + 1))
	done <<< "$ops"
}
