#!/bin/bash
# DNS target records of the objects on this box, and the zone each name lives in. Nothing here talks to a
# provider: the zone lists of the accounts are read from the cache include/dns-provider.sh keeps.

DNS_ZONE_CACHE=/var/cache/hestia/dns-zones
DNS_ACCOUNT_CACHE=/var/cache/hestia/dns-provider
DNS_TTL=14400

# dns_kv KEY LINE: one value of a record line. Values carry no single quote, so no parser is needed.
dns_kv() {
	[[ " $2" =~ \ $1=\'([^\']*)\' ]] && echo "${BASH_REMATCH[1]}"
}

# dns_nat IP: the address that belongs into public DNS, the NAT one where the IP record has it.
dns_nat() {
	local nat=''
	[ -f "$CONF_DIR/ips/$1" ] && nat=$(sed -n "s/^NAT='\([^']*\)'.*/\1/p" "$CONF_DIR/ips/$1" | head -n1)
	echo "${nat:-$1}"
}

# dns_wild_base REL: the name a wildcard REL lies right below (@ for *), nothing for any other REL. The compare hands a
# wildcard A/AAAA the provider holds to the web, sub or alias section of that name (dns-compare.php), so a command
# that asks for a row takes it there as well.
dns_wild_base() {
	case "$1" in
		'*') echo @ ;;
		'*.'*) echo "${1#\*.}" ;;
	esac
}

# dns_ascii NAME: lower case, an IDN in its ACE form, which is what DNS carries.
dns_ascii() {
	local n="${1,,}" a
	# A failed conversion keeps the name: an empty one would match every zone.
	[[ "$n" == *[![:ascii:]]* ]] && a=$(idn2 -- "$n" 2> /dev/null) && [ -n "$a" ] && n="$a"
	echo "$n"
}

# Rows are tab separated: KIND OBJECT OWNER NAME TYPE PRIORITY TTL VALUE, NAME as an ASCII FQDN.
dns_row() {
	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(dns_ascii "$4")" "$5" "$6" "$7" "$8"
}

# dns_web_rows USER: A and AAAA for each web domain and every alias, each name in whatever zone it lives in.
dns_web_rows() {
	local u="$1" line d ip ip6 n aliases
	[ -f "$CONF_DIR/users/$u/web.conf" ] || return 0
	while IFS= read -r line; do
		d=$(dns_kv DOMAIN "$line")
		[ -n "$d" ] || continue
		ip=$(dns_kv IP "$line")
		ip6=$(dns_kv IP6 "$line")
		# An array, not a word list: a wildcard alias would glob against the current directory.
		IFS=, read -ra aliases <<< "$(dns_kv ALIAS "$line")"
		[ "$ip6" = 'none' ] && ip6=''
		for n in "$d" "${aliases[@]}"; do
			[ -n "$n" ] || continue
			[ -n "$ip" ] && dns_row web "$d" "$u" "$n" A '' "$DNS_TTL" "$(dns_nat "$ip")"
			[ -n "$ip6" ] && dns_row web "$d" "$u" "$n" AAAA '' "$DNS_TTL" "$ip6"
		done
	done < "$CONF_DIR/users/$u/web.conf"
	return 0
}

# dns_first_addrs USER: "v4 v6", the user's first address per family as get_user_ip picks them, "-" for none.
dns_first_addrs() {
	local a v4='' v6=''
	# get_user_ips reads the global $user.
	for a in $(user="$1" get_user_ips); do
		case "$(ip_family "$a")" in
			4) [ -n "$v4" ] || v4="$a" ;;
			6) [ -n "$v6" ] || v6="$a" ;;
		esac
	done
	echo "${v4:--} ${v6:--}"
}

# dns_mail_addrs USER DOMAIN: "v4 v6" the domain sends from, its webmail follows them. The pins exim sends
# from first; without them (a relay sends) the user's first address per family.
dns_mail_addrs() {
	local u="$1" d="$2" v4='' v6=''
	{ read -r v4 < "$HOMEDIR/$u/conf/mail/$d/ip"; } 2> /dev/null
	{ read -r v6 < "$HOMEDIR/$u/conf/mail/$d/ipv6"; } 2> /dev/null
	[[ "$v4" =~ ^[0-9.]+$ ]] || v4=''
	[[ "$v6" =~ ^[0-9A-Fa-f:]+$ ]] || v6=''
	if [ -z "$v4" ] && [ -z "$v6" ]; then
		read -r v4 v6 <<< "$(dns_first_addrs "$u")"
		[ "$v4" = '-' ] && v4=''
		[ "$v6" = '-' ] && v6=''
	fi
	[ -n "$v4" ] && v4=$(dns_nat "$v4")
	echo "${v4:--} ${v6:--}"
}

# dns_mail_rows USER [DOMAIN]: what a mail domain needs, the values the mail "DNS records" page has shown.
dns_mail_rows() {
	local u="$1" line d v4 v6 sel pub n wm
	[ -f "$CONF_DIR/users/$u/mail.conf" ] || return 0
	while IFS= read -r line; do
		d=$(dns_kv DOMAIN "$line")
		[ -n "$d" ] || continue
		[ -z "$2" ] || [ "$d" = "$2" ] || continue
		read -r v4 v6 <<< "$(dns_mail_addrs "$u" "$d")"
		[ "$v4" = '-' ] && v4=''
		[ "$v6" = '-' ] && v6=''
		wm=$(dns_kv WEBMAIL "$line")
		[ "$wm" = 'disabled' ] && wm=''
		for n in mail ${WEBMAIL_SYSTEM:+${wm:+"${WEBMAIL_ALIAS:-webmail}"}}; do
			[ -n "$v4" ] && dns_row mail "$d" "$u" "$n.$d" A '' "$DNS_TTL" "$v4"
			[ -n "$v6" ] && dns_row mail "$d" "$u" "$n.$d" AAAA '' "$DNS_TTL" "$v6"
		done
		dns_row mail "$d" "$u" "$d" MX 10 "$DNS_TTL" "mail.$(dns_ascii "$d")."
		# No address in it, a and mx carry them: dns-compare.php checks the section's A/AAAA rows instead.
		dns_row mail "$d" "$u" "$d" TXT '' "$DNS_TTL" 'v=spf1 a mx ~all'
		dns_row mail "$d" "$u" "_dmarc.$d" TXT '' "$DNS_TTL" 'v=DMARC1; p=none'
		[ -e "$CONF_DIR/users/$u/mail/$d.pub" ] || continue
		# What exim signs with: the rebuild falls back to mail for a selector that is no DNS label.
		sel=$(dns_kv DKIM_SELECTOR "$line")
		dkim_selector_ok "$sel" || sel=mail
		pub=$(grep -v -- '-----' "$CONF_DIR/users/$u/mail/$d.pub" | tr -d '\n')
		dns_row mail "$d" "$u" "$sel._domainkey.$d" TXT '' 3600 "v=DKIM1; k=rsa; p=$pub"
	done < "$CONF_DIR/users/$u/mail.conf"
	return 0
}

# dns_server_rows: the hostname on the admin's first address per family.
dns_server_rows() {
	local h v4 v6
	h=$(hostname -f 2> /dev/null)
	[[ "$h" == *.* ]] || return 0
	read -r v4 v6 <<< "$(dns_first_addrs "$ROOT_USER")"
	[ "$v4" != '-' ] && dns_row server "$h" "$ROOT_USER" "$h" A '' "$DNS_TTL" "$(dns_nat "$v4")"
	[ "$v6" != '-' ] && dns_row server "$h" "$ROOT_USER" "$h" AAAA '' "$DNS_TTL" "$v6"
	return 0
}

# dns_rows: every row of every user on the box, the server's under the admin.
dns_rows() {
	local d u
	for d in "$CONF_DIR"/users/*; do
		[ -e "$d" ] || continue
		[ -f "$d/user.conf" ] || continue
		u=${d##*/}
		dns_web_rows "$u"
		dns_mail_rows "$u"
	done
	dns_server_rows
}

# dns_owned ROWS: one owner per name and type. The most specific object wins (more labels in its own name),
# on a tie mail before web before the server, so a web domain mail.example.com beats the mail domain's row there.
dns_owned() {
	awk -F '\t' 'BEGIN { OFS = FS; r["mail"] = 1; r["web"] = 2; r["server"] = 3 }
		NF { print split($2, l, "."), r[$1], $0 }' <<< "$1" \
		| sort -t $'\t' -k6,6 -k7,7 -k1,1nr -k2,2n \
		| awk -F '\t' 'BEGIN { OFS = FS }
			{ k = $6 FS $7; o = $3 FS $4 FS $5; if (k in w && w[k] != o) next; w[k] = o
			  print $3, $4, $5, $6, $7, $8, $9, $10 }'
}

# dns_public_suffix ZONE: a public suffix is where a lookup for an unregistered name ends, never a zone of ours.
dns_public_suffix() {
	local f
	for f in /usr/share/publicsuffix/public_suffix_list.dat "$CONF_DIR/public_suffix_list.dat"; do
		[ -f "$f" ] || continue
		grep -qxF -- "$1" "$f"
		return
	done
	return 1
}

# dns_soa_lookup NAME: the zone NAME lives in, from public DNS; empty when that cannot be told.
# The answer's SOA counts only when owned by NAME itself: a CNAME is followed, and the SOA after it is the
# target's zone. A CNAME means NAME is no apex, so the parent is asked; otherwise the authority section names
# the closest enclosing zone, for a missing name as for an existing one. An answer with no SOA at all is the
# local resolver speaking for the box's own hostname (systemd-resolved): the parent is asked as well.
dns_soa_lookup() {
	local q="$1" out zone
	while [[ "$q" == *.* ]]; do
		out=$(timeout 5 dig +nosearch +time=2 +tries=1 +noall +comments +answer +authority SOA "$q" 2> /dev/null)
		# rc 2: the resolver failed (SERVFAIL, timeout), which says nothing about the zone.
		[[ "$out" == *"status: NOERROR"* || "$out" == *"status: NXDOMAIN"* ]] || return 2
		zone=$(awk -v q="$q." '
			/^;; ANSWER SECTION/ { s = "a"; next } /^;; AUTHORITY SECTION/ { s = "u"; next } /^;/ || NF < 4 { next }
			s == "a" && $4 == "SOA" && tolower($1) == q { print "self"; exit }
			s == "a" && $4 == "CNAME" && tolower($1) == q { c = 1 }
			s == "u" && $4 == "SOA" && !u { u = tolower($1) }
			END { if (c) print "up"; else if (u) print u; else print "up" }' <<< "$out" | head -n1)
		case "$zone" in
			self) zone="$q" ;;
			up)
				q="${q#*.}"
				continue
				;;
		esac
		zone="${zone%.}"
		[[ "$zone" == *.* ]] || return 0
		[ "$1" = "$zone" ] || [[ "$1" == *".$zone" ]] || return 0
		dns_public_suffix "$zone" && return 0
		echo "$zone"
		return 0
	done
}

# dns_zone NAME: dns_soa_lookup behind a box-local cache (a day, an hour for an unknown). Public data only,
# recomputable, and never part of a backup. A resolver failure is not cached: it would hold every zone unknown.
dns_zone() {
	local n now line zone rc
	n=$(dns_ascii "${1#\*.}")
	[ -n "$n" ] || return 0
	now=$(date +%s)
	if [ -f "$DNS_ZONE_CACHE" ]; then
		line=$(awk -F '\t' -v n="$n" -v now="$now" \
			'$1 == n && (($2 != "-" && now - $3 < 86400) || now - $3 < 3600) { print $2; exit }' "$DNS_ZONE_CACHE")
		if [ -n "$line" ]; then
			[ "$line" = '-' ] || echo "$line"
			return 0
		fi
	fi
	zone=$(dns_soa_lookup "$n")
	rc=$?
	[ "$rc" = 2 ] && return 0
	dns_zone_remember "$n" "${zone:--}" "$now"
	echo "$zone"
}

dns_zone_remember() {
	local tmp
	mkdir -p "${DNS_ZONE_CACHE%/*}"
	tmp=$(mktemp "$DNS_ZONE_CACHE.XXXXXX") || return 0
	{
		[ -f "$DNS_ZONE_CACHE" ] && awk -F '\t' -v n="$1" '$1 != n' "$DNS_ZONE_CACHE"
		printf '%s\t%s\t%s\n' "$1" "$2" "$3"
	} > "$tmp"
	chmod 644 "$tmp"
	mv -f "$tmp" "$DNS_ZONE_CACHE"
}

# dns_sections: zone rows (ZONE STATE KIND OBJECT OWNER NAME TYPE PRIORITY TTL VALUE [ORIGIN]) as ZONE STATE SECTION
# OBJECT OWNER REL TYPE PRIORITY TTL VALUE ORIGIN, sorted for display: the apex objects, then each sub with its web
# before its mail, then aliases, then the server. From inside its zone a web object named after the zone is
# "web", one below it "sub", one elsewhere "alias" (its aliases here); REL is @ for the apex. ORIGIN is added for a
# record the user added or adopted, empty for a derived one.
dns_sections() {
	awk -F '\t' 'BEGIN { OFS = FS; t["A"] = 1; t["AAAA"] = 2; t["MX"] = 3; t["TXT"] = 4 }
		NF {
			z = $1; k = $3; n = $6; under = (substr($4, length($4) - length(z)) == "." z)
			if (k == "web") k = ($4 == z) ? "web" : (under ? "sub" : "alias")
			g = (k == "server") ? 3 : ($4 == z) ? 0 : under ? 1 : 2
			r = (n == z) ? "@" : substr(n, 1, length(n) - length(z) - 1)
			print z, g, $4, (k == "mail"), (n == $4 ? 0 : 1), r, ($7 in t ? t[$7] : 5), $2, k, $5, $7, $8, $9, $10, $11
		}' \
		| sort -t $'\t' -k1,1 -k2,2n -k3,3 -k4,4n -k5,5n -k6,6 -k7,7n \
		| awk -F '\t' 'BEGIN { OFS = FS } { print $1, $8, $9, $3, $10, $6, $11, $12, $13, $14, $15 }'
}

# dns_account_zone NAME: the longest zone of a provider account NAME is or lies under, from DNS_ACCOUNT_ZONES.
dns_account_zone() {
	awk -F '\t' -v n="${1#\*.}" 'NF && (n == $1 || substr(n, length(n) - length($1)) == "." $1) && length($1) > length(b) {
		b = $1 } END { print b }' <<< "$DNS_ACCOUNT_ZONES"
}

# dns_zone_account ZONE: "ACCOUNT REF" of a zone some account holds, empty otherwise.
dns_zone_account() {
	awk -F '\t' -v z="$1" '$1 == z { print $2, $3; exit }' <<< "$DNS_ACCOUNT_ZONES"
}

# dns_zone_of NAME: "ZONE STATE". The accounts' zones come first (STATE account), then public DNS. A name neither
# can place falls to the shortest name on the box it is or lies under (DNS_NAMES), marked unknown: sub and www land
# with their parent, never guessed from the last labels.
dns_zone_of() {
	local z
	z=$(dns_account_zone "$1")
	if [ -n "$z" ]; then
		echo "$z account"
		return 0
	fi
	z=$(dns_zone "$1")
	if [ -n "$z" ]; then
		echo "$z resolved"
		return 0
	fi
	z=$(awk -v n="${1#\*.}" '{ m = $0; sub(/^\*\./, "", m) }
		(n == m || substr(n, length(n) - length(m)) == "." m) && (!b || length(m) < length(b)) { b = m }
		END { print b }' <<< "$DNS_NAMES")
	echo "${z:-${1#\*.}} unknown"
}

# dns_anchored: the owned rows of the box, each prefixed with its anchor, the name whose zone it shares: the
# longest object name on the box it is or lies under, so a sub domain delegated elsewhere still resolves on its
# own; an alias outside every object hangs on its shortest root. One lookup per anchor, not per name.
dns_anchored() {
	local all o
	all=$(dns_owned "$(dns_rows)")
	{
		cut -f 2 <<< "$all" | sort -u | while IFS= read -r o; do
			[ -n "$o" ] && printf 'O\t%s\n' "$(dns_ascii "$o")"
		done
		sed '/^$/d; s/^/R\t/' <<< "$all"
	} | awk -F '\t' '
		function up(m) { p = index(m, "."); return p ? substr(m, p + 1) : "" }
		$1 == "O" { obj[$2] = 1; next }
		{ row[++n] = substr($0, 3); nm = $5; sub(/^\*\./, "", nm); key[n] = nm; names[nm] = 1 }
		END {
			for (i = 1; i <= n; i++) {
				a = ""
				for (m = key[i]; m != "" && a == ""; m = up(m)) if (m in obj) a = m
				if (a == "") for (m = key[i]; m != ""; m = up(m)) if (m in names) a = m
				print a "\t" row[i]
			}
		}'
}

# dns_inputs_stamp: one line that changes when anything the derivation reads does, by name, size and time. Keep in
# step with dns_rows, dns_mail_addrs, get_user_ips, the zones store and the zone caches. Not covered, so a caller
# keeps what it stamped an hour at most: a public DNS answer expiring in the zone cache, the public suffix list.
dns_inputs_stamp() {
	{
		stat -c '%n %s %Y' "$CONF_DIR"/users/*/user.conf "$CONF_DIR"/users/*/web.conf "$CONF_DIR"/users/*/mail.conf \
			"$CONF_DIR"/users/*/mail/*.pub "$CONF_DIR"/users/*/zones/*.conf "$HOMEDIR"/*/conf/mail/*/ip \
			"$HOMEDIR"/*/conf/mail/*/ipv6 "$CONF_DIR"/ips/* "$CONF_DIR"/dns/*.conf "$DNS_ACCOUNT_CACHE"/*.zones \
			"$DNS_ZONE_CACHE" "$HESTIA/conf/hestia.conf" /etc/hostname 2> /dev/null
		hostname -f 2> /dev/null
	} | sha256sum | cut -c 1-16
}

declare -A DNS_ZONE_MEMO

# dns_load: the anchored rows into DNS_ANCHORED and their names into DNS_NAMES, once per process. The derivation is
# the costly part, and a $() started afterwards inherits both.
dns_load() {
	[ -n "${DNS_ANCHORED+set}" ] && return 0
	dns_account_zones_load
	DNS_ANCHORED=$(dns_anchored)
	DNS_NAMES=$(cut -f 5 <<< "$DNS_ANCHORED")
}

# dns_account_zones_load: "ZONE ACCOUNT REF" of every account that still exists into DNS_ACCOUNT_ZONES. The first
# account listing a zone holds it.
dns_account_zones_load() {
	local f a out=''
	for f in "$DNS_ACCOUNT_CACHE"/*.zones; do
		[ -f "$f" ] || continue
		a=${f##*/}
		a=${a%.zones}
		[ -f "$CONF_DIR/dns/$a.conf" ] || continue
		out+=$(awk -F '\t' -v a="$a" 'NF { print $1 "\t" a "\t" $2 }' "$f")$'\n'
	done
	DNS_ACCOUNT_ZONES=$(awk -F '\t' 'NF && !($1 in s) { s[$1] = 1; print }' <<< "$out")
}

# dns_anchor_zone ANCHOR: dns_zone_of into DNS_ZONE_STATE, once per anchor and run. A global, not stdout: in a
# $() the memo would die with the subshell.
dns_anchor_zone() {
	[ -n "${DNS_ZONE_MEMO[$1]}" ] || DNS_ZONE_MEMO[$1]=$(dns_zone_of "$1")
	DNS_ZONE_STATE="${DNS_ZONE_MEMO[$1]}"
}

# dns_zone_rows ZONES: the owned rows of every user that live in one of ZONES (blank separated), with zone and
# state prefixed, then the records the users added there (dns_added_rows). Only names under one of them are looked
# up, so a delegated sub-zone drops out by its own SOA.
dns_zone_rows() {
	local zones=" $1 " z state hit anchor kind obj owner name rest out=''
	dns_load
	while IFS=$'\t' read -r anchor kind obj owner name rest; do
		[ -n "$name" ] || continue
		hit=''
		for z in $1; do
			if [ "${name#\*.}" = "$z" ] || [[ "$name" == *".$z" ]]; then
				hit=1
				break
			fi
		done
		[ -n "$hit" ] || continue
		dns_anchor_zone "$anchor"
		read -r z state <<< "$DNS_ZONE_STATE"
		[[ "$zones" == *" $z "* ]] || continue
		out+=$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s' "$z" "$state" "$kind" "$obj" "$owner" "$name" "$rest")$'\n'
	done <<< "$DNS_ANCHORED"
	printf '%s' "$out"
	dns_added_rows "$1" "$out"
}

# dns_user_zones USER: the zones USER's rows live in, one "ZONE STATE" per line, into DNS_USER_ZONES, and those of
# the user's zones store an account holds: what HestiaRE wrote there outlives a deleted domain. Not stdout: run in
# this shell, its lookups stay in the memo, which a later dns_zone_rows in a $() inherits.
dns_user_zones() {
	local anchor kind obj owner rest out='' f z
	dns_load
	while IFS=$'\t' read -r anchor kind obj owner rest; do
		[ "$owner" = "$1" ] || continue
		dns_anchor_zone "$anchor"
		out+="$DNS_ZONE_STATE"$'\n'
	done <<< "$DNS_ANCHORED"
	for f in "$CONF_DIR/users/$1/zones"/*.conf; do
		[ -e "$f" ] || continue
		z=${f##*/}
		z=${z%.conf}
		[ -n "$(dns_zone_account "$z")" ] && out+="$z account"$'\n'
	done
	DNS_USER_ZONES=$(sort -u <<< "$out" | sed '/^$/d')
}

# The records a user keeps for a zone, one line per value: KIND exception is a value accepted instead of the derived
# one, KIND written a derived record HestiaRE wrote to the provider. In the user's data directory, so they travel with
# the backup; zones/, never dns/, which a HestiaCP restore reads as its own records.
dns_zone_file() {
	echo "$CONF_DIR/users/$1/zones/$2.conf"
}

# dns_store_read FILE OWNER KIND: OWNER REL TYPE VALUE SECTION OBJECT of each line of KIND, an MX value as
# "PRIORITY HOST". The file may come from an archive: a line outside the record grammar is left out.
dns_store_read() {
	local line rel type prio value
	[ -f "$1" ] && [ ! -L "$1" ] || return 0
	while IFS= read -r line || [ -n "$line" ]; do
		record_line_valid "$line" || continue
		[ "$(record_field "$line" KIND)" = "$3" ] || continue
		rel=$(record_field "$line" RECORD) && type=$(record_field "$line" TYPE) || continue
		prio=$(record_field "$line" PRIORITY)
		value=$(record_value_decode "$(record_field "$line" VALUE)")
		[ "$type" = MX ] && [ -n "$value" ] && value="$prio $value"
		printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$2" "$rel" "$type" "${value//$'\t'/ }" "$(record_field "$line" SECTION)" \
			"$(record_field "$line" OBJECT)"
	done < "$1"
}

# dns_store_other FILE KIND [REL TYPE [VALUE]]: the valid lines of FILE but those of KIND, or of KIND at REL TYPE
# (with VALUE as dns_store_read prints it).
dns_store_other() {
	local line v
	[ -f "$1" ] && [ ! -L "$1" ] || return 0
	while IFS= read -r line || [ -n "$line" ]; do
		record_line_valid "$line" || continue
		if [ "$(record_field "$line" KIND)" = "$2" ]; then
			[ "$#" -lt 4 ] && continue
			if [ "$(record_field "$line" RECORD)" = "$3" ] && [ "$(record_field "$line" TYPE)" = "$4" ]; then
				[ "$#" -lt 5 ] && continue
				v=$(record_value_decode "$(record_field "$line" VALUE)")
				[ "$4" = MX ] && [ -n "$v" ] && v="$(record_field "$line" PRIORITY) $v"
				[ "${v//$'\t'/ }" = "$5" ] && continue
			fi
		fi
		printf '%s\n' "$line"
	done < "$1"
}

# dns_store_line KIND REL TYPE VALUE SECTION OBJECT: one line, an MX VALUE given as "PRIORITY HOST".
dns_store_line() {
	local v="$4" prio=''
	if [ "$3" = MX ] && [[ "$v" =~ ^([0-9]+)\ +(.+)$ ]]; then
		prio=${BASH_REMATCH[1]}
		v=${BASH_REMATCH[2]}
	fi
	printf "RECORD='%s' TYPE='%s' PRIORITY='%s' VALUE='%s' SECTION='%s' OBJECT='%s' KIND='%s' TIME='%s' DATE='%s'\n" \
		"$2" "$3" "$prio" "$(record_value_encode "$v")" "$5" "$6" "$1" "$(date +%T)" "$(date +%F)"
}

# dns_store_write FILE: stdin as FILE through a temp file, so a reader never sees half a file; nothing left, no file.
dns_store_write() {
	local f="$1" tmp
	# A restored archive can carry zones/ as a symlink, and mktemp and mv would follow it.
	[ -L "${f%/*}" ] && return 1
	mkdir -p "${f%/*}" || return 1
	tmp=$(mktemp "${f%/*}/.tmp.XXXXXX") || return 1
	cat > "$tmp" || {
		rm -f "$tmp"
		return 1
	}
	if [ -s "$tmp" ]; then
		chmod 640 "$tmp"
		mv -f "$tmp" "$f"
	else
		rm -f "$tmp" "$f"
	fi
}

# dns_exception_rows ZONE OWNER...: OWNER REL TYPE VALUE SECTION OBJECT of each accepted value the owners keep in ZONE.
dns_exception_rows() {
	local zone="$1" owner
	shift
	for owner in "$@"; do
		dns_store_read "$(dns_zone_file "$owner" "$zone")" "$owner" exception
	done
}

# dns_exception_set USER ZONE REL TYPE SECTION OBJECT [VALUE...]: replace what USER keeps for REL TYPE in ZONE by
# these values; none means the record is kept absent. An MX value is "PRIORITY HOST".
dns_exception_set() {
	local user="$1" zone="$2" rel="$3" type="$4" section="$5" object="$6" f v
	shift 6
	f=$(dns_zone_file "$user" "$zone")
	[ "$#" -gt 0 ] || set -- ''
	{
		dns_store_other "$f" exception "$rel" "$type"
		for v in "$@"; do
			dns_store_line exception "$rel" "$type" "$v" "$section" "$object"
		done
	} | dns_store_write "$f"
}

# dns_exception_drop USER ZONE REL TYPE: forget what USER keeps for REL TYPE; the file goes with its last line.
dns_exception_drop() {
	local f
	f=$(dns_zone_file "$1" "$2")
	[ -f "$f" ] && [ ! -L "$f" ] || return 0
	dns_store_other "$f" exception "$3" "$4" | dns_store_write "$f"
}

# dns_written_rows ZONE: OWNER REL TYPE VALUE SECTION OBJECT of every derived record HestiaRE wrote to ZONE, for
# every user: the owner of a deleted domain may have no section left in the zone, and its records are the orphans.
dns_written_rows() {
	local d
	for d in "$CONF_DIR"/users/*; do
		[ -e "$d" ] || continue
		dns_store_read "$d/zones/$1.conf" "${d##*/}" written
	done
}

# dns_written_add USER ZONE SECTION OBJECT REL TYPE VALUE: note a record the sync wrote, once.
dns_written_add() {
	local f
	f=$(dns_zone_file "$1" "$2")
	dns_store_read "$f" "$1" written | awk -F '\t' -v r="$5" -v t="$6" -v v="${7//$'\t'/ }" \
		'$2 == r && $3 == t && $4 == v { f = 1 } END { exit !f }' && return 0
	{
		dns_store_other "$f" '-'
		dns_store_line written "$5" "$6" "$7" "$3" "$4"
	} | dns_store_write "$f"
}

# dns_written_drop USER ZONE REL TYPE VALUE: forget a written record, VALUE as dns_store_read prints it; without
# VALUE every one at REL TYPE.
dns_written_drop() {
	local f
	f=$(dns_zone_file "$1" "$2")
	[ -f "$f" ] && [ ! -L "$f" ] || return 0
	dns_store_other "$f" written "${@:3}" | dns_store_write "$f"
}

# dns_written_adopt FROM TO: FROM's notes of what HestiaRE wrote, in every zone, noted for TO as well. A deleted
# user's records would otherwise be foreign; under the admin they stay orphans the zone page can remove.
dns_written_adopt() {
	local f z owner rel type value section object
	for f in "$CONF_DIR/users/$1/zones"/*.conf; do
		[ -e "$f" ] || continue
		z=${f##*/}
		z=${z%.conf}
		while IFS=$'\t' read -r owner rel type value section object; do
			[ -n "$owner" ] && dns_written_add "$2" "$z" "$section" "$object" "$rel" "$type" "$value"
		done <<< "$(dns_store_read "$f" "$1" written)"
	done
	return 0
}

# Records a user added to a zone by hand or adopted from the provider (KIND added): desired rows like the derived ones,
# RECORD TYPE PRIORITY VALUE TTL as the provider is to hold them. Their section is not stored but found from the name,
# as for a derived row, so a record follows its domain through a backup and a move.

# dns_added_valid REL TYPE PRIORITY TTL VALUE: whether a record can stand as an added one. The name servers and a
# CNAME at the apex belong to the zone, never to a user. h-add-dns-zone-record asks the same, so nothing it notes
# is dropped here.
dns_added_valid() {
	[[ "$1" =~ ^(@|[a-z0-9_*]([a-z0-9_.*-]*[a-z0-9_])?)$ ]] && [[ "$2" =~ ^[A-Z][A-Z0-9]{0,9}$ ]] || return 1
	[[ "$3" =~ ^[0-9]{0,5}$ ]] && [ "${3:-0}" -le 65535 ] && [[ "$4" =~ ^[0-9]{0,7}$ ]] || return 1
	case $2 in
		MX | SRV) ;;
		*) [ -z "$3" ] || return 1 ;;
	esac
	[ "$1" = @ ] && [[ "$2" =~ ^(NS|CNAME)$ ]] && return 1
	[ -n "$5" ] && [ "${#5}" -le 4096 ] && [[ "$5" != *[[:cntrl:]]* ]]
}

# dns_added_read FILE OWNER: OWNER REL TYPE PRIORITY TTL VALUE of each added record in FILE. The file may come from
# an archive or a hand: a record the command would not take is left out.
dns_added_read() {
	local line rel type prio ttl value
	[ -f "$1" ] && [ ! -L "$1" ] || return 0
	while IFS= read -r line || [ -n "$line" ]; do
		record_line_valid "$line" || continue
		[ "$(record_field "$line" KIND)" = added ] || continue
		rel=$(record_field "$line" RECORD)
		type=$(record_field "$line" TYPE)
		prio=$(record_field "$line" PRIORITY)
		ttl=$(record_field "$line" TTL)
		value=$(record_value_decode "$(record_field "$line" VALUE)")
		dns_added_valid "$rel" "$type" "$prio" "$ttl" "$value" || continue
		printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$2" "$rel" "$type" "$prio" "$ttl" "$value"
	done < "$1"
}

# dns_added_rows ZONES ROWS: zone rows (ORIGIN added) for the records the users added in ZONES, placed by
# dns_added_place among the derived ROWS. A record under none of them is left out: it has no section until its
# domain is back.
dns_added_rows() {
	local z d list=''
	for z in $1; do
		for d in "$CONF_DIR"/users/*; do
			[ -e "$d" ] || continue
			list+=$(dns_added_read "$d/zones/$z.conf" "${d##*/}" | sed "s/^/$z\t/")$'\n'
		done
	done
	[ -n "${list//$'\n'/}" ] || return 0
	dns_added_place "$2" "$list"
}

# dns_added_place ROWS LIST: each "ZONE OWNER REL TYPE PRIORITY TTL VALUE" of LIST as a zone row in the section of the
# most specific derived row of its owner in ROWS whose name it is at or under, on a tie web before mail; nothing for
# one under none of them.
dns_added_place() {
	awk -F '\t' 'BEGIN { OFS = FS; r["web"] = 1; r["mail"] = 2; r["server"] = 3 }
		FILENAME == ARGV[1] { if (NF && $11 == "") { n = $6; sub(/^\*\./, "", n); row[++m] = $0; nm[m] = n; z[m] = $1; o[m] = $5 }
			next }
		NF {
			name = ($3 == "@") ? $1 : $3 "." $1; b = 0
			for (i = 1; i <= m; i++) {
				if (z[i] != $1 || o[i] != $2 || !(name == nm[i] || substr(name, length(name) - length(nm[i])) == "." nm[i])) continue
				split(row[i], f, "\t")
				if (!b || length(nm[i]) > length(nm[b]) || (length(nm[i]) == length(nm[b]) && r[f[3]] < rk)) { b = i; rk = r[f[3]]; bf = row[i] }
			}
			if (!b) next
			split(bf, f, "\t")
			print $1, f[2], f[3], f[4], $2, name, $4, $5, $6, $7, "added"
		}' <(printf '%s' "$1") <(printf '%s' "$2")
}

# dns_added_line REL TYPE PRIORITY TTL VALUE: one line of the store.
dns_added_line() {
	printf "RECORD='%s' TYPE='%s' PRIORITY='%s' VALUE='%s' TTL='%s' KIND='added' TIME='%s' DATE='%s'\n" \
		"$1" "$2" "$3" "$(record_value_encode "$5")" "$4" "$(date +%T)" "$(date +%F)"
}

# dns_added_other FILE [REL TYPE PRIORITY VALUE]: the valid lines of FILE but the added record given, or but every
# added one.
dns_added_other() {
	local line
	[ -f "$1" ] && [ ! -L "$1" ] || return 0
	while IFS= read -r line || [ -n "$line" ]; do
		record_line_valid "$line" || continue
		if [ "$(record_field "$line" KIND)" = added ]; then
			[ "$#" -lt 5 ] && continue
			[ "$(record_field "$line" RECORD)" = "$2" ] && [ "$(record_field "$line" TYPE)" = "$3" ] \
				&& [ "$(record_field "$line" PRIORITY)" = "$4" ] \
				&& [ "$(record_value_decode "$(record_field "$line" VALUE)")" = "$5" ] && continue
		fi
		printf '%s\n' "$line"
	done < "$1"
}

# dns_added_set USER ZONE REL TYPE PRIORITY TTL VALUE: note an added record, replacing the same one with another TTL.
dns_added_set() {
	local f
	f=$(dns_zone_file "$1" "$2")
	{
		dns_added_other "$f" "$3" "$4" "$5" "$7"
		dns_added_line "$3" "$4" "$5" "$6" "$7"
	} | dns_store_write "$f"
}

# dns_added_drop USER ZONE REL TYPE PRIORITY VALUE: forget an added record; the file goes with its last line.
dns_added_drop() {
	local f
	f=$(dns_zone_file "$1" "$2")
	[ -f "$f" ] && [ ! -L "$f" ] || return 0
	dns_added_other "$f" "$3" "$4" "$5" "$6" | dns_store_write "$f"
}

# The server move a restore recorded: which old address each new one replaces, for h-sync-dns USER stored. Beside
# user.conf, not under zones/: it describes this box's restore, and a later restore records its own.
dns_move_file() {
	echo "$CONF_DIR/users/$1/dns-move.conf"
}

# dns_move_read USER: the recorded move as OLD=NEW[,OLD=NEW...], empty without one. The file may come from an
# archive: a line whose addresses are no addresses is left out.
dns_move_read() {
	local f line o n out=''
	f=$(dns_move_file "$1")
	[ -f "$f" ] && [ ! -L "$f" ] || return 0
	while IFS= read -r line || [ -n "$line" ]; do
		o=$(dns_kv OLD "$line")
		n=$(dns_kv NEW "$line")
		[[ "$o" =~ ^[0-9a-fA-F.:]+$ ]] && [[ "$n" =~ ^[0-9a-fA-F.:]+$ ]] || continue
		out+="${out:+,}$o=$n"
	done < "$f"
	echo "$out"
}

# dns_move_set USER OLD=NEW...: record the move, replacing the one before; none removes it.
dns_move_set() {
	local f p
	f=$(dns_move_file "$1")
	shift
	if [ "$#" = 0 ]; then
		rm -f "$f"
		return 0
	fi
	{
		for p in "$@"; do
			printf "OLD='%s' NEW='%s' TIME='%s' DATE='%s'\n" "${p%%=*}" "${p#*=}" "$(date +%T)" "$(date +%F)"
		done
	} | dns_store_write "$f"
}
