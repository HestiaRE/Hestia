#!/bin/bash

#===========================================================================#
#                                                                           #
# Hestia Control Panel - Firewall Function Library                          #
#                                                                           #
#===========================================================================#

# The one place that knows nft syntax: callers speak object model, open a batch, append, apply. Buffered in sections
# because the emit order is not the ruleset order; one `nft -f` swap leaves no instant with an open policy.
# One inet table for both families, and nothing may REQUIRE v6: it has to load v4-only and with disable_ipv6=1.

FW_NFT="/usr/sbin/nft"
FW_FAMILY="inet"
FW_TABLE="hestia"
FW_RULESET="/etc/hestia/firewall/ruleset.nft"
# The document last applied, bans included; the smoke holds ruleset.nft against it.
FW_APPLIED="/etc/hestia/firewall/ruleset.applied.nft"
FW_WORK=""
FW_INPUT_POLICY="drop"
# Comment prefix of a live hand rule; sbin/h-nft writes it, the render and the smoke count it.
FW_HAND_TAG="h-nft"

# One address pattern for the whole library, so the grep form and the test form cannot drift apart.
FW_ADDR_RE='^[0-9]{1,3}(\.[0-9]{1,3}){3}(/[0-9]{1,2})?$'
# Deliberately loose: a sanity filter that keeps nft grammar out, not a parser; nft validates the rest.
FW_ADDR6_RE='^[0-9A-Fa-f:]*:[0-9A-Fa-f:.]*(/[0-9]{1,3})?$'
# What no blocklist and no CrowdSec ban may drop (h-update-crowdsec-mesh reads it too). FireHOL level1 carries 10/8
# through fullbogons, and a DROP on it locks the admin network out of a NAT'd box; 100.64/10 is CGNAT (Tailscale).
FW_KEEP_V4=(127.0.0.0/8 10.0.0.0/8 100.64.0.0/10 172.16.0.0/12 192.168.0.0/16)
FW_KEEP_V6=(::1 fe80::/10 fc00::/7)

# Sections, not one buffer: jail rules are added last but must match first.
fw_batch_begin() {
	FW_WORK="$(mktemp -d)"
	: > "$FW_WORK/exclude"
	: > "$FW_WORK/jail"
	: > "$FW_WORK/base"
	: > "$FW_WORK/setjump"
	: > "$FW_WORK/rules"
	: > "$FW_WORK/local"
	FW_INPUT_POLICY="drop"
}

fw_batch_discard() {
	[ -n "${FW_WORK:-}" ] && rm -rf "$FW_WORK"
	FW_WORK=""
}

# Refuses without an open batch: $FW_WORK is empty then and the append would land on /$1 at the root.
fw_sec() {
	[ -n "${FW_WORK:-}" ] || {
		echo "firewall: fw_sec '$1' without an open batch" >&2
		return 1
	}
	echo "$2" >> "$FW_WORK/$1"
}

# The empty declaration before the delete keeps a box with no table yet from failing the whole transaction.
# $1=boot renders the boot copy: the same document without the ban elements.
fw_batch_render() {
	local f
	# A fixed string: callers run with IFS=newline, which splits a list.
	echo "# keep-private"
	echo "table $FW_FAMILY $FW_TABLE {}"
	echo "delete table $FW_FAMILY $FW_TABLE"
	echo "table $FW_FAMILY $FW_TABLE {"
	fw_render_sets "${1:-}"
	echo "	chain input {"
	echo "		type filter hook input priority filter; policy $FW_INPUT_POLICY;"
	# Jails above the conntrack accept, so a ban drops live connections too.
	cat "$FW_WORK/exclude" "$FW_WORK/jail" "$FW_WORK/base" "$FW_WORK/setjump" "$FW_WORK/rules"
	echo "	}"
	# Only when something asks, always policy accept: this restricts loopback ports, it does not filter egress.
	if [ -s "$FW_WORK/local" ]; then
		echo "	chain output {"
		echo "		type filter hook output priority filter; policy accept;"
		cat "$FW_WORK/local"
		echo "	}"
	fi
	for f in "$FW_WORK"/chain.*; do
		[ -e "$f" ] || continue
		echo "	chain ${f##*/chain.} {"
		cat "$f"
		echo "	}"
	done
	echo "}"
}

# `-c -f`, never `-f -c`: that order takes -c as the filename and reports a syntax error against the real path.
# The boot copy is never applied here, so it passes the same check before it may replace the one that booted.
fw_batch_apply() {
	local doc="$FW_WORK/ruleset.nft" boot="$FW_WORK/boot.nft" f hand
	fw_batch_render > "$doc"
	fw_batch_render boot > "$boot"
	for f in "$doc" "$boot"; do
		if ! "$FW_NFT" -c -f "$f" 2> "$FW_WORK/err"; then
			echo "firewall: rendered ${f##*/} rejected, keeping the running ruleset and $FW_RULESET" >&2
			sed 's/^/  /' "$FW_WORK/err" >&2
			return 1
		fi
	done
	hand=$(fw_hand_rules)
	"$FW_NFT" -f "$doc" 2> "$FW_WORK/err" || {
		echo "firewall: apply failed, ruleset unchanged" >&2
		sed 's/^/  /' "$FW_WORK/err" >&2
		return 1
	}
	# A vanished hand DROP is the unsafe direction, so the replacement is said rather than done silently.
	if [ "$hand" -gt 0 ]; then
		fw_say 4 "the render replaced $hand live hand rule(s) from h-nft"
		"$HESTIA/bin/h-log-action" system Warning Firewall \
			"The firewall render replaced $hand live hand rule(s) from h-nft." > /dev/null 2>&1 || true
	fi
	fw_persist_file "$boot" "$FW_RULESET"
	fw_persist_file "$doc" "$FW_APPLIED"
	return 0
}

# Through a temporary name, so a crash mid-copy never leaves the boot unit half a document; a name of its own,
# because nothing serialises two renders. 644 as cp left it: mktemp makes 600.
fw_persist_file() {
	local tmp
	tmp="$(mktemp "$2.XXXXXX")" || return 1
	cp -f "$1" "$tmp" && chmod 644 "$tmp" && mv -f "$tmp" "$2"
	rm -f "$tmp"
}

# A record nft rejects makes every later render fail, so a command that writes one renders with a way back.
fw_conf_checkpoint() {
	FW_CHECKPOINT_OF="$1"
	FW_CHECKPOINT="$(mktemp)"
	cat "$1" > "$FW_CHECKPOINT" 2> /dev/null
}

fw_update_or_rollback() {
	if "$HESTIA/bin/h-update-firewall"; then
		rm -f "$FW_CHECKPOINT"
		return 0
	fi
	cat "$FW_CHECKPOINT" > "$FW_CHECKPOINT_OF"
	rm -f "$FW_CHECKPOINT"
	return 1
}

# Policy is a property of the chain in nft, so this records it for the render instead of emitting.
fw_policy() {
	[ "$1" = 'INPUT' ] && FW_INPUT_POLICY="${2,,}"
	return 0
}

# nft chain names are lower case; one shared conversion, or a lookup silently misses a chain that exists.
fw_chain_id() {
	echo "${1,,}"
}

# Chains are declared by being written to; replacing the table is the flush.
fw_chain_create() { [ "$(fw_chain_id "$1")" = 'input' ] || touch "$FW_WORK/chain.$(fw_chain_id "$1")"; }

# Schema-versioned JSON, not the text rendering, whose layout shifts between nft versions. jq is a prereq.
# Live rules carrying FW_HAND_TAG; 0 without a table. grep -c prints its 0 itself, so no fallback echo.
fw_hand_rules() {
	"$FW_NFT" list table "$FW_FAMILY" "$FW_TABLE" 2> /dev/null | grep -c "comment \"$FW_HAND_TAG" || true
}

fw_policy_get() {
	"$FW_NFT" -j list chain "$FW_FAMILY" "$FW_TABLE" "$(fw_chain_id "$1")" 2> /dev/null \
		| jq -r 'first(.nftables[] | select(.chain) | .chain.policy) // empty' 2> /dev/null \
		| tr '[:lower:]' '[:upper:]'
}

fw_accept_established() {
	fw_sec base "		ct state established,related accept"
}

# Family from the source, as in fw_rule: `ip saddr <v6>` is invalid nft and fails the WHOLE document.
fw_accept_source() {
	case "$(fw_addr_family "$1")" in
		4) fw_sec base "		ip saddr $1 accept" ;;
		6) fw_sec base "		ip6 saddr $1 accept" ;;
		*)
			command -v log_event > /dev/null 2>&1 \
				&& log_event "${E_PARSING:-}" "firewall: own-IP accept skipped, unparseable address '$1'"
			;;
	esac
	return 0
}

# By interface, not address: `ip saddr 127.0.0.1` is v4-only and leaves ::1 (redis binds it) without an accept.
fw_accept_loopback() {
	fw_sec base "		iif lo accept"
}

# Infrastructure, not a user rule: NDP and PMTUD are NEW packets, so under the drop policy v6 loses its gateway.
fw_accept_icmpv6() {
	fw_sec base "		meta l4proto ipv6-icmp accept"
}

# The DHCPv6 reply comes from the server's link-local address to 546, the request went to ff02::1:2: conntrack never
# sees it as established, and a host that leases its v6 (AWS, Azure, OCI, GCP) could not renew it.
fw_accept_dhcpv6() {
	fw_sec base "		ip6 saddr fe80::/10 udp sport 547 udp dport 546 accept"
}

# Ahead of the ban matches, so it releases an existing lockout too; one file feeds both family sets.
fw_accept_excludes() {
	[ -s "$CONF_DIR/firewall/excludes.conf" ] || return 0
	fw_set_declare excludes interval
	fw_set_declare excludes6 v6interval
	fw_sec exclude "		ip saddr @excludes accept"
	fw_sec exclude "		ip6 saddr @excludes6 accept"
}

fw_join() {
	local IFS=,
	echo "$*" | sed 's/,/, /g'
}

fw_return_source() {
	fw_sec "chain.$(fw_chain_id "$1")" "		ip saddr $2 return"
}

fw_return_source6() {
	fw_sec "chain.$(fw_chain_id "$1")" "		ip6 saddr $2 return"
}

fw_chain_tail() {
	fw_sec "chain.$(fw_chain_id "$1")" "		${2,,}"
}

# Declared here so the document never references a missing set.
fw_set_jump() {
	fw_set_declare "$2" interval
	fw_sec setjump "		ip saddr @$(fw_set_id "$2") jump $(fw_chain_id "$1")"
}

# IPv6 counterpart, typed v6 so the render filters its source file to v6 addresses. Interval: a range decision is a
# prefix, and a plain set refuses the whole document over one.
fw_set_jump6() {
	fw_set_declare "$2" v6interval
	fw_sec setjump "		ip6 saddr @$(fw_set_id "$2") jump $(fw_chain_id "$1")"
}

# Cosmetic (nft takes dashes), but it is the name every existing box carries: do not widen it into a rename.
fw_set_id() {
	echo "${1//-/_}"
}

# nft re-parses what it is handed: an element with extra grammar could append more, and one bad one fails it all.
fw_is_addr() {
	[[ "$1" =~ $FW_ADDR_RE ]]
}

fw_is_addr6() {
	[[ "$1" =~ $FW_ADDR6_RE ]]
}

# For rows nobody validated on the way in (ban loader, its smoke check): nft resolves by DNS whatever it cannot read
# as an address, and the loose pattern passes words like dead:beef. A full v6 literal with no v4 tail.
fw_is_addr6_strict() {
	local a="${1%/*}" x n=0
	local -a g
	if [[ "$1" == */* ]]; then
		[[ "${1##*/}" =~ ^[0-9]{1,3}$ ]] && [ "${1##*/}" -le 128 ] || return 1
	fi
	[[ "$a" =~ ^[0-9A-Fa-f:]+$ ]] || return 1
	case "$a" in *:::* | *::*::*) return 1 ;; esac
	[[ "$a" == :* && "$a" != ::* ]] && return 1
	[[ "$a" == *: && "$a" != *:: ]] && return 1
	IFS=: read -ra g <<< "$a"
	for x in "${g[@]}"; do
		[ -n "$x" ] || continue
		[ "${#x}" -le 4 ] || return 1
		n=$((n + 1))
	done
	if [[ "$a" == *::* ]]; then
		[ "$n" -le 7 ]
	else
		[ "$n" -eq 8 ]
	fi
}

# fw_jail_set_for with the strict v6 test. v4 stays on the pattern: a token that starts with a digit is never a name.
fw_ban_set_for() {
	if fw_is_addr "$2"; then
		fw_jail_set "$1"
	elif fw_is_addr6_strict "$2"; then
		fw_jail_set6 "$1"
	fi
}

# 4, 6, or nothing. The nothing case is what keeps a malformed value out of nft entirely.
fw_addr_family() {
	if fw_is_addr "$1"; then
		echo 4
	elif fw_is_addr6 "$1"; then
		echo 6
	fi
}

# Cache file, set type and match qualifier must agree, or a v6 list renders as an empty set that blocks nothing.
fw_ipset_family() {
	case "$(grep -F "LISTNAME='$1' " "$CONF_DIR/firewall/ipset.conf" 2> /dev/null | sed -n "s/.*IP_VERSION='\([^']*\)'.*/\1/p" | head -1)" in
		v6) echo 6 ;;
		*) echo 4 ;;
	esac
}

# Replacing the table drops every element, so a set always renders from a file. The CrowdSec feeder and the
# blocklist refresh each own one.
fw_set_src() {
	case "$1" in
		crowdsec-blacklists) echo "$CONF_DIR/firewall/crowdsec.iplist" ;;
		crowdsec6-blacklists) echo "$CONF_DIR/firewall/crowdsec6.iplist" ;;
		excludes | excludes6) echo "$CONF_DIR/firewall/excludes.conf" ;;
		*)
			if [ "$(fw_ipset_family "$1")" = 6 ]; then
				echo "$CONF_DIR/firewall/ipset/$1.v6.iplist"
			else
				echo "$CONF_DIR/firewall/ipset/$1.v4.iplist"
			fi
			;;
	esac
}

# The fed sets that have a cache file: CrowdSec's two and every list a rule matches. The jail sets load from banlist.conf.
fw_cache_sets() {
	echo crowdsec-blacklists
	echo crowdsec6-blacklists
	grep -o "IP='ipset:[^']*'" "$CONF_DIR/firewall/rules.conf" 2> /dev/null | sed "s/^IP='ipset://;s/'\$//" | sort -u
}

# The family fw_set_replace filters a cache file to.
fw_cache_set_family() {
	case "$1" in
		crowdsec-blacklists) echo 4 ;;
		crowdsec6-blacklists) echo 6 ;;
		*) fw_ipset_family "$1" ;;
	esac
}

# Metadata, not a finished line, so elements fold in at assembly time; a set referenced twice declares once.
# `interval` is required for CIDR members and brings auto-merge, so overlaps collapse instead of failing.
fw_set_declare() {
	local id
	id="$(fw_set_id "$1")"
	echo "${2:-plain}" > "$FW_WORK/set.$id"
	echo "$1" > "$FW_WORK/name.$id"
}

# Only a render changes the excludes. Every other set has a writer outside the render, so hestia-nftables refills
# it at boot: the jail sets from banlist.conf, the CrowdSec and blocklist sets from their cache files.
fw_set_fed() {
	case "$1" in
		excludes | excludes6) return 1 ;;
	esac
	return 0
}

# Buffered bans plus the source file, filtered to the set's own family: one bad element fails the whole document.
# The boot copy leaves every fed set empty, so a reboot cannot bring back an element its writer has lifted since.
fw_set_elements() {
	local id="$1" name kind='' src re fam
	IFS= read -r name < "$FW_WORK/name.$id"
	[ "${2:-}" = boot ] && fw_set_fed "$name" && return 0
	[ -s "$FW_WORK/elem.$id" ] && cat "$FW_WORK/elem.$id"
	src="$(fw_set_src "$name")"
	[ -s "$src" ] || return 0
	IFS= read -r kind 2> /dev/null < "$FW_WORK/set.$id"
	case "$kind" in
		v6*) re="$FW_ADDR6_RE" fam=6 ;;
		*) re="$FW_ADDR_RE" fam=4 ;;
	esac
	case "$name" in
		excludes | excludes6) fw_excludes_valid "$src" "$re" "$fam" "${2:-}" ;;
		*) grep -oE "$re" "$src" ;;
	esac
	return 0
}

# The one hand-kept source. The regex passes a line nft refuses (1.2.3.4/33), and one such element fails the whole
# ruleset, so what the add command would refuse is left out and named; the boot copy renders it a second time, quietly.
fw_excludes_valid() { # FILE RE FAMILY [boot]
	local a memo="$FW_WORK/excludes.valid.$3"
	# The check starts PHP per line; the boot copy takes the answer of the first render.
	if [ "$4" = boot ] && [ -f "$memo" ]; then
		cat "$memo"
		return 0
	fi
	while read -r a; do
		# Only a firm no: an unanswered check prints nothing, and that must not empty the whitelist.
		if [ "$(_is_cidr_valid "$a" "$3")" = 1 ]; then
			[ "$4" = boot ] && continue
			fw_say 4 "excludes.conf: $a is not an address nft takes, left out"
			"$HESTIA/bin/h-log-action" system Warning Firewall \
				"The whitelist line $a in excludes.conf is not a valid address and was left out." > /dev/null 2>&1 || true
			continue
		fi
		echo "$a"
	done < <(grep -oE "$2" "$1") | tee "$memo"
}

fw_render_sets() {
	local f id kind elems list
	for f in "$FW_WORK"/set.*; do
		[ -e "$f" ] || continue
		id="${f##*/set.}"
		IFS= read -r kind < "$f"
		mapfile -t list < <(fw_set_elements "$id" "${1:-}" | sort -u)
		elems=''
		if [ ${#list[@]} -gt 0 ]; then
			printf -v elems '%s,' "${list[@]}"
			elems=${elems%,}
			elems=${elems//,/, }
		fi
		[ -n "$elems" ] && elems=" elements = { $elems };"
		case "$kind" in
			interval) echo "	set $id { type ipv4_addr; flags interval; auto-merge;${elems} }" ;;
			v6interval) echo "	set $id { type ipv6_addr; flags interval; auto-merge;${elems} }" ;;
			*) echo "	set $id { type ipv4_addr;${elems} }" ;;
		esac
	done
}

# By the literal name: a dot in a list name is a regex wildcard, and a.b would answer for aXb.
fw_ipset_known() {
	grep -qF "LISTNAME='$1' " "$CONF_DIR/firewall/ipset.conf" 2> /dev/null
}

# For the feeder and the blocklist refresh, which must not rebuild the ruleset. Flush and refill in ONE
# transaction, so the set is never observably empty.
fw_set_replace() {
	local id doc re="$FW_ADDR_RE"
	# $3=6 loads an ipv6_addr set: filter the source to v6 literals (a v4 element fails the whole document).
	[ "${3:-}" = '6' ] && re="$FW_ADDR6_RE"
	id="$(fw_set_id "$1")"
	doc="$(mktemp)"
	{
		echo "flush set $FW_FAMILY $FW_TABLE $id"
		# C locale and a thousand elements per command: element by element, a list of catalog size delays the boot.
		# Safe in C because the patterns are ASCII addresses; one per set, since adds interleaved across sets fail.
		LC_ALL=C grep -oE "$re" "$2" 2> /dev/null | LC_ALL=C sort -u \
			| awk -v cmd="add element $FW_FAMILY $FW_TABLE $id" \
				'{ b = b (n++ ? ", " : "") $0 } n == 1000 { print cmd " { " b " }"; b = ""; n = 0 } END { if (n) print cmd " { " b " }" }'
	} > "$doc"
	"$FW_NFT" -f "$doc" 2> /dev/null
	local rc=$?
	rm -f "$doc"
	return $rc
}

# For the boot loaders. Under the unit stderr is the journal, which reads a leading <N> as the priority.
fw_say() {
	if [ -n "${JOURNAL_STREAM:-}" ]; then
		echo "<$1>firewall: $2" >&2
	else
		echo "firewall: $2" >&2
	fi
}

fw_set_exists() {
	"$FW_NFT" list set "$FW_FAMILY" "$FW_TABLE" "$(fw_set_id "$1")" > /dev/null 2>&1
}

# Non-zero while a rule still matches it: nft refuses to delete a referenced set, and that is a useful answer.
fw_set_destroy() {
	"$FW_NFT" delete set "$FW_FAMILY" "$FW_TABLE" "$(fw_set_id "$1")" 2> /dev/null
}

# A port list becomes an anonymous nft set. iptables writes ranges with a colon, nft with a dash.
fw_port_expr() {
	local spec="${1//:/-}"
	case "$spec" in
		*,* | *-*) echo "{ ${spec//,/, } }" ;;
		*) echo "$spec" ;;
	esac
}

# A TCP loopback listener has no filesystem permissions: every local user reaches it, and only the connecting UID
# tells them apart. `reject` so a wrong caller fails at once instead of hanging.
fw_restrict_local_port() {
	local port="$1" uids="$2"
	fw_sec local "		oif lo tcp dport $port meta skuid != { $uids } reject with tcp reset"
}

# By name, the uid number is not the contract. Root is not optional: smoke probes these listeners over HTTP.
fw_local_allowed_uids() {
	local web
	web="$(id -u www-data 2> /dev/null)"
	if [ -n "$web" ]; then
		echo "0, $web"
	else
		echo "0"
	fi
}

# Host-local containers have no owner, so every local user reaches them: one rule per customer /24, webserver allowed.
# v4 only on purpose: the model lives in 127.20.0.0/16 on loopback, unreachable from outside even on a v6-only box.
fw_restrict_docker_nets() {
	local uconf u net uid cuid web uids
	web="$(id -u www-data 2> /dev/null)"
	for uconf in "$CONF_DIR"/users/*/user.conf; do
		[ -f "$uconf" ] || continue
		net=$(grep -o "^DOCKER_IP='[^']*'" "$uconf")
		net=${net//DOCKER_IP=\'/}
		net=${net//\'/}
		docker_ip_valid "$net" || continue
		u=${uconf%/user.conf}
		u=${u##*/}
		uid=$(id -u "$u" 2> /dev/null) || continue
		# the companion runs the daemon and rootlesskit, which does the actual binding
		cuid=$(id -u "${u}-docker" 2> /dev/null)
		uids="0, $uid${cuid:+, $cuid}${web:+, $web}"
		fw_sec local "		ip daddr ${net%.*}.0/24 meta skuid != { $uids } reject"
	done
}

# A rule's IP_VERSION as stored, on two lines: the source, then v4, v6 or empty for both. Only a rule for any source
# carries one, and its source literal follows it, so the record reads right; a CIDR or a list fixes its own family, so
# a contradicting value is refused and a matching one dropped.
fw_rule_family() {
	local src="$1" ver="$2" proto="${3:-}" fam
	case "$ver" in
		'' | v4 | v6 | both) ;;
		*)
			echo "invalid ip version '$ver', valid: v4, v6, both"
			return 1
			;;
	esac
	case "$src" in
		0.0.0.0/0 | ::/0 | '')
			# The record reads as it acts: ::/0 given without a version is v6, and both is spelled 0.0.0.0/0.
			[ "$src" = '::/0' ] && [ -z "$ver" ] && ver=v6
			case "$ver" in
				v4) src='0.0.0.0/0' ;;
				v6) src='::/0' ;;
				both)
					[ -n "$src" ] && src='0.0.0.0/0'
					ver=''
					;;
			esac
			fam="$ver"
			;;
		ipset:*) fam="v$(fw_ipset_family "${src#ipset:}")" ;;
		*) fam="v$(fw_addr_family "$src")" ;;
	esac
	# The base chain accepts all ICMPv6 ahead of the rules, neighbour discovery needs it.
	if [ "$fam" = v6 ] && [ "$proto" = 'ICMP' ]; then
		echo "ICMPv6 is always accepted, so an ICMP rule applies to IPv4 only"
		return 1
	fi
	case "$src" in
		0.0.0.0/0 | ::/0 | '')
			printf '%s\n%s\n' "$src" "$ver"
			return 0
			;;
	esac
	[ "$ver" = both ] && ver=''
	if [ -n "$ver" ] && [ "$ver" != "$fam" ]; then
		echo "$src is an IP$fam source and cannot be limited to IP$ver"
		return 1
	fi
	printf '%s\n\n' "$src"
}

# One rules.conf record. Custom PassivePorts get neither FTP range.
fw_rule() {
	local action="$1" protocol="$2" port_val="$3" source="$4" conntrack_ftp="${5:-}" ip_version="${6:-}"
	local proto expr=""

	proto="${protocol,,}"

	# An unknown family is skipped like a malformed source: rendered without a qualifier it would cover both.
	case "$ip_version" in
		'' | v4 | v6) ;;
		*)
			command -v log_event > /dev/null 2>&1 \
				&& log_event "${E_PARSING:-}" "firewall rule skipped: unknown ip version '$ip_version'"
			return 0
			;;
	esac

	case "$source" in
		ipset:*)
			# Per the list's own family: a v6 list in an ipv4_addr set matched nothing and said nothing.
			if [ "$(fw_ipset_family "${source#ipset:}")" = 6 ]; then
				fw_set_declare "${source#ipset:}" v6interval
				expr="ip6 saddr @$(fw_set_id "${source#ipset:}") "
				[ "$action" = 'DROP' ] && expr="${expr}ip6 saddr != { $(fw_join "${FW_KEEP_V6[@]}") } "
			else
				fw_set_declare "${source#ipset:}" interval
				expr="ip saddr @$(fw_set_id "${source#ipset:}") "
				[ "$action" = 'DROP' ] && expr="${expr}ip saddr != { $(fw_join "${FW_KEEP_V4[@]}") } "
			fi
			;;
		# Any source: no family qualifier covers v4 and v6, IP_VERSION narrows it to one.
		0.0.0.0/0 | ::/0 | '')
			case "$ip_version" in
				v4) expr="meta nfproto ipv4 " ;;
				v6) expr="meta nfproto ipv6 " ;;
			esac
			;;
		*)
			# A malformed source is skipped, never rendered wide open; the validators prevent it, this is depth.
			case "$(fw_addr_family "$source")" in
				4) expr="ip saddr $source " ;;
				6) expr="ip6 saddr $source " ;;
				*)
					command -v log_event > /dev/null 2>&1 \
						&& log_event "${E_PARSING:-}" "firewall rule skipped: unparseable source '$source'"
					return 0
					;;
			esac
			;;
	esac

	# meta l4proto, not ip protocol: that one is v4 only, and after an ip6 saddr nft rejects the whole document.
	if [ "$proto" = 'icmp' ] || [ "$port_val" = '0' ]; then
		expr="${expr}meta l4proto $proto "
	elif [ "$port_val" = '21' ]; then
		if [ "$conntrack_ftp" != 'no' ]; then
			expr="${expr}${proto} dport $(fw_port_expr "$port_val") ct state new "
		else
			expr="${expr}${proto} dport $(fw_port_expr '20,21,12000-12100') "
		fi
	else
		expr="${expr}${proto} dport $(fw_port_expr "$port_val") "
	fi

	fw_sec rules "		${expr}${action,,}"
}

# A jail is a set plus one rule, not a chain of per-IP rules: constant-time match, a ban is an element add.
fw_jail_set() {
	echo "f2b_$1"
}

# nft cannot hold both families in one set, so a jail is two sets and two rules; v6 banning stays additive.
fw_jail_set6() {
	echo "f2b6_$1"
}

# Which of a jail's two sets an address belongs in. Empty for anything that is neither.
fw_jail_set_for() {
	case "$(fw_addr_family "$2")" in
		4) fw_jail_set "$1" ;;
		6) fw_jail_set6 "$1" ;;
	esac
}

# Scanner jails guard no login, so nobody legitimate lands there and a silent drop is cheap. Every other chain
# guards a login, where a phone with a stale password is normal and a visible reject lets the owner notice.
fw_jail_verdict() {
	case "$1" in
		WEBSCAN) echo "drop" ;;
		*) echo "reject with icmpx type port-unreachable" ;;
	esac
}

fw_jail_rebuild() {
	local chain="$1" protocol="$2" port_val="$3" proto verdict
	proto="${protocol,,}"
	verdict="$(fw_jail_verdict "$chain")"
	fw_set_declare "$(fw_jail_set "$chain")" interval
	fw_set_declare "$(fw_jail_set6 "$chain")" v6interval
	fw_sec jail "		ip saddr @$(fw_jail_set "$chain") ${proto} dport $(fw_port_expr "$port_val") $verdict"
	# Unconditional: it loads with ipv6 off, and the family-less service accepts let v6 reach the jailed ports.
	fw_sec jail "		ip6 saddr @$(fw_jail_set6 "$chain") ${proto} dport $(fw_port_expr "$port_val") $verdict"
}

# At the head of the chain, so a ban outranks the service accepts. fail2ban's actionstart lands here, so the
# verdict comes from fw_jail_verdict exactly as in fw_jail_rebuild.
fw_jail_attach() {
	local chain="$1" protocol="$2" port_val="$3" proto
	local -a verdict
	proto="${protocol,,}"
	read -r -a verdict <<< "$(fw_jail_verdict "$chain")"
	"$FW_NFT" add set "$FW_FAMILY" "$FW_TABLE" "$(fw_jail_set "$chain")" '{ type ipv4_addr; flags interval; auto-merge; }' 2> /dev/null
	"$FW_NFT" add set "$FW_FAMILY" "$FW_TABLE" "$(fw_jail_set6 "$chain")" '{ type ipv6_addr; flags interval; auto-merge; }' 2> /dev/null
	"$FW_NFT" list chain "$FW_FAMILY" "$FW_TABLE" input 2> /dev/null \
		| grep -q "@$(fw_jail_set "$chain") " && return 0
	"$FW_NFT" insert rule "$FW_FAMILY" "$FW_TABLE" input index 0 \
		ip saddr "@$(fw_jail_set "$chain")" "$proto" dport "$(fw_port_expr "$port_val")" \
		"${verdict[@]}" 2> /dev/null
	"$FW_NFT" insert rule "$FW_FAMILY" "$FW_TABLE" input index 0 \
		ip6 saddr "@$(fw_jail_set6 "$chain")" "$proto" dport "$(fw_port_expr "$port_val")" \
		"${verdict[@]}" 2> /dev/null
}

# Exact token match, not a regex from the jail name: a metacharacter would leave the handle empty and "succeed".
fw_jail_detach() {
	local handle tok
	for tok in "@$(fw_jail_set "$1")" "@$(fw_jail_set6 "$1")"; do
		handle=$("$FW_NFT" -a list chain "$FW_FAMILY" "$FW_TABLE" input 2> /dev/null \
			| awk -v tok="$tok" '{ for (i = 1; i < NF; i++) if ($i == tok) { print $NF; exit } }')
		[ -n "$handle" ] && "$FW_NFT" delete rule "$FW_FAMILY" "$FW_TABLE" input handle "$handle" 2> /dev/null
	done
	return 0
}

fw_jail_destroy() {
	"$FW_NFT" delete set "$FW_FAMILY" "$FW_TABLE" "$(fw_jail_set "$1")" 2> /dev/null
	"$FW_NFT" delete set "$FW_FAMILY" "$FW_TABLE" "$(fw_jail_set6 "$1")" 2> /dev/null
	return 0
}

# Wired means the set exists and the input chain still matches it.
fw_jail_wired() {
	"$FW_NFT" list set "$FW_FAMILY" "$FW_TABLE" "$(fw_jail_set "$1")" > /dev/null 2>&1 || return 1
	"$FW_NFT" list chain "$FW_FAMILY" "$FW_TABLE" input 2> /dev/null | grep -q "@$(fw_jail_set "$1") "
}

fw_set_chain_destroy() {
	"$FW_NFT" delete set "$FW_FAMILY" "$FW_TABLE" "$(fw_set_id "$2")" 2> /dev/null
	"$FW_NFT" delete chain "$FW_FAMILY" "$FW_TABLE" "$(fw_chain_id "$1")" 2> /dev/null
	return 0
}

# The /64 of a global v6 address as hestia-mail-grace prints it, which is one spelling per network but not RFC 5952;
# rc 1 where the address stands for itself (ULA, link-local, NAT64, Teredo, mapped). The rule of the mail grace and the
# session pin, so a network means the same everywhere. For comparing; a record takes fw_ban6_net.
fw_ban6_key() {
	local net
	net=$("$HESTIA/sbin/hestia-mail-grace" net "$1") || return 1
	[[ $net == */64 ]] || return 1
	echo "$net"
}

# fw_ban6_key in RFC 5952 form, as banlist.conf stores it. Needs ip.sh.
fw_ban6_net() {
	local key net
	key=$(fw_ban6_key "$1") || return 1
	net=$(ip6_canonical "${key%/64}") || return 1
	echo "$net/64"
}

# What a ban on one v6 address takes: its /64, which one owner holds, unless FIREWALL_IPV6_BAN_PREFIX is 128 or an own
# address or a whitelisted single address lives in it. A whitelisted CIDR is not compared: the excludes match first.
fw_ban6_scope() {
	local key net a
	if [ "${FIREWALL_IPV6_BAN_PREFIX:-64}" = 128 ] || ! key=$(fw_ban6_key "$1"); then
		echo "$1"
		return 0
	fi
	for a in "$CONF_DIR"/ips/*:*; do
		[ -e "$a" ] || continue
		if [ "$(fw_ban6_key "${a##*/}")" = "$key" ]; then
			echo "$1"
			return 0
		fi
	done
	while IFS= read -r a; do
		[[ $a == *:* && $a != */* ]] || continue
		if [ "$(fw_ban6_key "$a")" = "$key" ]; then
			echo "$1"
			return 0
		fi
	done < <(cat "$CONF_DIR/firewall/excludes.conf" 2> /dev/null)
	net=$(ip6_canonical "${key%/64}") || {
		echo "$1"
		return 0
	}
	echo "$net/64"
}

# nft merges an address into the /64 around it in the live set, so deleting either cuts a hole in the other or fails:
# put back the remaining rows of the chain that share the /64 of the one just deleted. Wider v6 CIDRs are not compared.
fw_ban6_heal() {
	local key line IP CHAIN
	[[ $2 == *:* ]] || return 0
	[[ $2 != */* || $2 == */64 || $2 == */128 ]] || return 0
	key=$(fw_ban6_key "${2%/*}") || return 0
	# Stored RFC 5952, so the first group of the key opens every address in its /64.
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		parse_object_kv_list "$line"
		[[ $IP != */* || $IP == */64 || $IP == */128 ]] || continue
		[ "$(fw_ban6_key "${IP%/*}")" = "$key" ] && fw_ban_add "$1" "$IP"
	done < <(grep -F "IP='${key%%:*}:" "$3" 2> /dev/null | grep -F "CHAIN='$1'")
	return 0
}

fw_ban_add() {
	local set
	set="$(fw_jail_set_for "$1" "$2")"
	[ -n "$set" ] || return 1
	"$FW_NFT" add element "$FW_FAMILY" "$FW_TABLE" "$set" "{ $2 }" 2> /dev/null
	return 0
}

# Declared on demand, since a banlist row can name a chain that chains.conf no longer has.
fw_ban_emit() {
	local set kind
	# The tests of fw_jail_set_for without its substitutions: the replay emits every row, and each one is a fork.
	if fw_is_addr "$2"; then
		set="$(fw_jail_set "$1")" kind=interval
	elif fw_is_addr6 "$2"; then
		set="$(fw_jail_set6 "$1")" kind=v6interval
	else
		return 0
	fi
	# Interval like the jail declaration: a ban takes a CIDR, and a plain set fails the document on one.
	[ -f "$FW_WORK/set.$set" ] || fw_set_declare "$set" "$kind"
	echo "$2" >> "$FW_WORK/elem.$set"
}

fw_ban_delete() {
	local set
	set="$(fw_jail_set_for "$1" "$2")"
	[ -n "$set" ] || return 1
	"$FW_NFT" delete element "$FW_FAMILY" "$FW_TABLE" "$set" "{ $2 }" 2> /dev/null && return 0
	fw_ban_set_reload "$1" "$set"
	return 0
}

# nft 1.0.6 folds neighbouring elements into one range that no single delete matches, so the set is loaded again from
# banlist.conf, which the caller already left without the row. One transaction: a row nft refuses leaves the set as is.
fw_ban_set_reload() {
	local line ip v6='' elems=''
	[ "$2" = "$(fw_jail_set6 "$1")" ] && v6=1
	# Read by pattern like h-update-firewall-bans: field order free, and only address literals reach nft grammar.
	while IFS= read -r line || [ -n "$line" ]; do
		[[ $line =~ (^|[[:space:]])CHAIN=\'([^\']*)\' && ${BASH_REMATCH[2]} == "$1" ]] || continue
		[[ $line =~ (^|[[:space:]])IP=\'([^\']*)\' ]] || continue
		ip=${BASH_REMATCH[2]}
		if [ -n "$v6" ]; then
			fw_is_addr6_strict "$ip" || continue
		else
			fw_is_addr "$ip" || continue
		fi
		elems="${elems:+$elems, }$ip"
	done < <(cat "$CONF_DIR/firewall/banlist.conf" 2> /dev/null)
	{
		echo "flush set $FW_FAMILY $FW_TABLE $2"
		[ -z "$elems" ] || echo "add element $FW_FAMILY $FW_TABLE $2 { $elems }"
	} | "$FW_NFT" -f - 2> /dev/null
}

# fw_batch_apply already wrote the ruleset file, so persisting is only the boot unit.
# Own file and unit, not the dpkg conffile /etc/nftables.conf: writing to one is how the distro jail returned.
fw_boot_unit_path() {
	echo "/lib/systemd/system/hestia-nftables.service"
}

# Always rendered, never appended: a template change reaches a box that already has the unit, and a second
# call cannot bolt on a second [Unit] block. daemon-reload only when the content actually moved.
fw_boot_unit_write() {
	local sd_unit tmp
	sd_unit="$(fw_boot_unit_path)"
	tmp="$(mktemp)"
	{
		echo "[Unit]"
		echo "Description=Loading Hestia firewall rules"
		echo "DefaultDependencies=no"
		echo "Wants=network-pre.target local-fs.target"
		echo "Before=network-pre.target"
		echo "After=local-fs.target"
		echo ""
		echo "[Service]"
		echo "Type=oneshot"
		echo "RemainAfterExit=yes"
		# No separate set-provisioning ExecStartPre: sets and their rules load in one transaction.
		echo "ExecStart=$FW_NFT -f $FW_RULESET"
		# '-': a bad banlist row or cache file costs those elements, never the unit. Before= waits for ExecStartPost too.
		echo "ExecStartPost=-$HESTIA/bin/h-update-firewall-bans"
		echo "ExecStartPost=-$HESTIA/bin/h-update-firewall-sets"
		echo ""
		echo "[Install]"
		echo "WantedBy=multi-user.target"
	} > "$tmp"
	if cmp -s "$tmp" "$sd_unit" 2> /dev/null; then
		rm -f "$tmp"
		return 0
	fi
	mv -f "$tmp" "$sd_unit"
	chmod 644 "$sd_unit"
	systemctl -q daemon-reload
}

# The update's way in: a change to the render reaches a box only when something renders, and the boot loads the saved
# document. A failed render leaves the entry open for the next update.
firewall_render_apply() {
	"$BIN/h-update-firewall" > /dev/null 2>&1 || echo "Warning: the firewall did not render, run h-update-firewall" >&2
	return 0
}

fw_persist_enable() {
	fw_boot_unit_write
	systemctl -q is-enabled hestia-nftables 2> /dev/null || systemctl -q enable hestia-nftables
	return 0
}

fw_persist_disable() {
	fw_boot_unit_write
	systemctl -q is-enabled hestia-nftables 2> /dev/null && systemctl -q disable hestia-nftables
	if [ -z "$FIREWALL_SYSTEM" ]; then
		rm -f "$(fw_boot_unit_path)"
		systemctl -q daemon-reload
	fi
	return 0
}

fw_table_destroy() {
	"$FW_NFT" delete table "$FW_FAMILY" "$FW_TABLE" 2> /dev/null
	rm -f "$FW_RULESET" "$FW_APPLIED"
	return 0
}

# Also drops the cron line older installs appended to the daily queue, or such a box refreshes twice.
fw_blocklist_timer_install() {
	local src="$HESTIA/share/firewall/systemd"
	[ -d "$src" ] || return 0
	cp -f "$src/hestia-blocklist.service" "$src/hestia-blocklist.timer" /etc/systemd/system/ 2> /dev/null || return 0
	fw_blocklist_interval_apply "${BLOCKLIST_INTERVAL:-1d}"
	sed -i '/h-update-firewall-ipset/d' "$CONF_DIR/queue/daily.pipe" 2> /dev/null
	systemctl -q daemon-reload
	systemctl -q enable --now hestia-blocklist.timer 2> /dev/null
	return 0
}

# One global interval, not one per list. Re-validated here, not only in the command: the install path feeds
# BLOCKLIST_INTERVAL straight from hestia.conf into sed.
fw_blocklist_interval_apply() {
	local unit=/etc/systemd/system/hestia-blocklist.timer
	[ -f "$unit" ] || return 0
	[[ "$1" =~ ^[0-9]+(s|m|min|h|d|w)$ ]] || return 1
	sed -i "s|^OnUnitActiveSec=.*|OnUnitActiveSec=${1}|" "$unit"
	return 0
}

fw_blocklist_timer_remove() {
	systemctl -q disable --now hestia-blocklist.timer 2> /dev/null
	rm -f /etc/systemd/system/hestia-blocklist.service /etc/systemd/system/hestia-blocklist.timer
	systemctl -q daemon-reload
	return 0
}

# Required, not tidy-up: iptables here is xtables-nft-multi, so its rules sit in our kernel backend and keep being
# evaluated. Driven off the live ruleset, not chains.conf, so a fail2ban chain whose record is gone goes too.
fw_legacy_teardown() {
	local ipt=/sbin/iptables c
	[ -x "$ipt" ] || return 0
	"$ipt" -S INPUT > /dev/null 2>&1 || return 0

	"$ipt" -P INPUT ACCEPT 2> /dev/null
	"$ipt" -F INPUT 2> /dev/null
	for c in $("$ipt" -S 2> /dev/null | sed -n 's/^-N \(fail2ban-[A-Za-z0-9_]*\|hestia\|hestia-crowdsec\)$/\1/p'); do
		"$ipt" -F "$c" 2> /dev/null
		"$ipt" -X "$c" 2> /dev/null
	done

	# The old boot unit and its saved dump would otherwise reinstate all of it on the next reboot.
	if [ -e /lib/systemd/system/hestia-iptables.service ]; then
		systemctl -q disable hestia-iptables 2> /dev/null
		rm -f /lib/systemd/system/hestia-iptables.service
		systemctl -q daemon-reload
	fi
	rm -f /etc/iptables.rules
	return 0
}

#===========================================================================#
#                                                                           #
# Hestia Control Panel - fail2ban Function Library                          #
#                                                                           #
#===========================================================================#

# One "configured fail2ban", shared by the installer and the addon commands. fail2ban is a CLIENT of the
# hestia firewall: action.d/hestia.conf maps its actions onto h-*-firewall-*, so bans survive a rebuild.

F2B_DIR="/etc/fail2ban"
F2B_OURS="$F2B_DIR/jail.d/hestia.local"
# Own file, not a block in hestia.local: a broken sed range over a delimited block deletes to EOF. Sorts last.
F2B_WHITELIST="$F2B_DIR/jail.d/hestia-zz-whitelist.local"

# The L7 jails on the per-domain web access logs. Gating, logpath repointing and the per-domain add/del all
# iterate this one list, so a new signature jail is added here only.
F2B_WEB_JAILS="web-botsearch web-badactor web-exploit web-authprobe"

# fail2ban takes a config it cannot parse with rc 0 and dies after, so the rc alone proves nothing: test first,
# then ask the server. 'reload' keeps a running daemon's bans where a reload suffices.
# shellcheck disable=SC2120  # h-restart-service passes 'reload'
fail2ban_restart() {
	local i verb=restart
	[ "${1:-}" = 'reload' ] && verb=reload-or-restart
	fail2ban-client -t > /dev/null 2>&1 || return 2
	systemctl "$verb" fail2ban > /dev/null 2>&1 || return 1
	for i in 1 2 3 4 5 6 7 8 9 10; do
		sleep 1
		fail2ban-client ping > /dev/null 2>&1 && return 0
	done
	return 1
}

# jail.d/hestia.local is read last and wins; jail.local stays the admin's. hestia.local is only seeded when absent,
# everything else is overwritten from share/.
fail2ban_install_config() {
	local stage
	mkdir -p "$F2B_DIR/filter.d" "$F2B_DIR/action.d" "$F2B_DIR/jail.d"
	# The whole tree, not a file list, so no action or filter is left behind. Staged so share/'s jail.local
	# never reaches /etc, where being read first would resurrect a jail block an admin deleted.
	stage="$(mktemp -d)"
	cp -rf "$HESTIA/share/fail2ban/." "$stage/"
	[ -f "$F2B_OURS" ] || cp -f "$stage/jail.local" "$F2B_OURS"
	rm -f "$stage/jail.local"
	cp -rf "$stage/." "$F2B_DIR/"
	rm -rf "$stage"
	chmod 644 "$F2B_OURS" 2> /dev/null
}

# From our own config, not by deleting the dpkg conffile jail.d/defaults-debian.conf, which an update restores.
fail2ban_disable_distro_jails() {
	grep -q '^\[sshd\]' "$F2B_OURS" 2> /dev/null && return 0
	{
		echo ""
		echo "# The distro's own sshd jail, disabled here rather than by deleting"
		echo "# jail.d/defaults-debian.conf: that is a dpkg conffile, so removing it is undone by the next"
		echo "# package update. Its banaction writes to a ruleset HestiaRE does not manage."
		echo "[sshd]"
		echo "enabled = false"
	} >> "$F2B_OURS"
}

# Both spellings: install.conf writes "true", the installer's locals "yes".
fail2ban_flag_on() {
	case "${1:-}" in
		true | yes | 1) return 0 ;;
		*) return 1 ;;
	esac
}

# Disable jails whose service is absent: a jail on a missing logpath never fires, silently.
fail2ban_gate_jails() {
	local mail="${1:-no}" ftp="${2:-no}"
	[ -f "$F2B_OURS" ] || return 0
	if ! fail2ban_flag_on "$mail"; then
		fail2ban_set_enabled 'exim-iptables' 'false'
		fail2ban_set_enabled 'dovecot-iptables' 'false'
	fi
	fail2ban_flag_on "$ftp" || fail2ban_set_enabled 'proftpd-iptables' 'false'
}

# Read WEB_SYSTEM from the FILE: the installer's own shell never sees the key it just wrote.
fail2ban_web_logdir() {
	local ws
	ws="$(sed -n "s/^WEB_SYSTEM='\([^']*\)'.*/\1/p" "$HESTIA/conf/hestia.conf" 2> /dev/null)"
	# Mailfront: the webmail vhosts log into the same domains dir, so the web jails watch that login on purpose.
	# Keep the fallback order in step with webmail_front() in include/main.sh.
	[ -n "$ws" ] || ws="$(sed -n "s/^WEBMAIL_FRONT='\([^']*\)'.*/\1/p" "$HESTIA/conf/hestia.conf" 2> /dev/null)"
	[ -n "$ws" ] || return 1
	echo "/var/log/$ws/domains"
}

# For the domain lifecycle: the first domain must arm the web jails and the last must disarm them, or protection is
# silently off or fail2ban cannot start. Rebuilds do not call it, since no domain appears or disappears there.
fail2ban_regate_web_apply() {
	[ -f "$F2B_OURS" ] || return 0
	local before after
	before=$(md5sum "$F2B_OURS" 2> /dev/null)
	fail2ban_gate_web_jail
	after=$(md5sum "$F2B_OURS" 2> /dev/null)
	if [ "$before" != "$after" ]; then
		systemctl reload-or-restart fail2ban 2> /dev/null || true
	fi
}

fail2ban_gate_web_jail() {
	local dir jail
	[ -f "$F2B_OURS" ] || return 0
	# CrowdSec owns L7 when present and these would double its http scenarios; without the marker they come back.
	if [ -f "$CONF_DIR/firewall/crowdsec.conf" ]; then
		for jail in $F2B_WEB_JAILS; do fail2ban_set_enabled "$jail" 'false'; done
		return 0
	fi
	if ! dir="$(fail2ban_web_logdir)"; then
		for jail in $F2B_WEB_JAILS; do fail2ban_set_enabled "$jail" 'false'; done
		return 0
	fi
	# Enable only when the glob can match: fail2ban refuses to start over a jail whose logpath matches nothing.
	local have_logs='false'
	ls "$dir"/*.log > /dev/null 2>&1 && have_logs='true'
	for jail in $F2B_WEB_JAILS; do
		fail2ban_set_enabled "$jail" "$have_logs"
		awk -v jail="[$jail]" -v path="$dir/*.log" '
			$0 == jail { inj = 1; print; next }
			/^\[/ { inj = 0 }
			inj && /^logpath[[:space:]]*=/ { print "logpath  = " path; next }
			{ print }
		' "$F2B_OURS" > "$F2B_OURS.tmp" && mv -f "$F2B_OURS.tmp" "$F2B_OURS"
	done
}

# fail2ban globs a logpath once at jail start, so a later domain goes unwatched. Never fails its caller.
fail2ban_watch_domain() {
	local verb="$1" domain="$2" dir jail
	[ -n "${FIREWALL_EXTENSION:-}" ] || return 0
	systemctl -q is-active fail2ban 2> /dev/null || return 0
	# The web jails are disabled under crowdsec, so arming here would flip a deliberately-off jail back on.
	[ -f "$CONF_DIR/firewall/crowdsec.conf" ] && return 0
	dir="$(fail2ban_web_logdir)" || return 0
	for jail in $F2B_WEB_JAILS; do
		case "$verb" in
			add)
				# First domain re-arms a jail pruned at install; later ones just add the new file.
				if fail2ban_jail_enabled "$jail"; then
					fail2ban-client set "$jail" addlogpath "$dir/$domain.log" tail > /dev/null 2>&1
				else
					fail2ban_rearm_jail "$jail"
				fi
				;;
			del) fail2ban-client set "$jail" dellogpath "$dir/$domain.log" > /dev/null 2>&1 ;;
		esac
	done
	return 0
}

# Flip one jail's `enabled` without disturbing the rest of its block.
fail2ban_set_enabled() {
	awk -v jail="[$1]" -v val="$2" '
		$0 == jail { inj = 1; print; next }
		/^\[/ { inj = 0 }
		inj && /^enabled[[:space:]]*=/ { print "enabled  = " val; next }
		{ print }
	' "$F2B_OURS" > "$F2B_OURS.tmp" && mv -f "$F2B_OURS.tmp" "$F2B_OURS"
}

# Is a jail currently enabled in our config?
fail2ban_jail_enabled() {
	[ "$(sed -n "/^\[$1\]/,/^\[/{/^enabled[[:space:]]*=/p}" "$F2B_OURS" 2> /dev/null | head -1 | tr -d ' ')" = 'enabled=true' ]
}

# fail2ban aborts startup on an enabled jail whose logpath matches no file, as proftpd's does on a fresh box.
# Run last; h-add-sys-proftpd and fail2ban_watch_domain re-arm later.
fail2ban_prune_empty_jails() {
	[ -f "$F2B_OURS" ] || return 0
	local j lp
	for j in $(fail2ban_enabled_jails); do
		lp="$(fail2ban_jail_logpath "$j")"
		[ -n "$lp" ] || continue
		compgen -G "$lp" > /dev/null 2>&1 || fail2ban_set_enabled "$j" 'false'
	done
}

# Re-enable a jail prune switched off, once its log exists; the reload re-globs.
fail2ban_rearm_jail() {
	[ "${FIREWALL_EXTENSION:-}" = 'fail2ban' ] || return 0
	systemctl -q is-active fail2ban 2> /dev/null || return 0
	fail2ban_jail_enabled "$1" && return 0
	fail2ban_set_enabled "$1" 'true'
	systemctl reload-or-restart fail2ban > /dev/null 2>&1
}

# Debian logs auth to the journal; create /var/log/auth.log so the sshd/phpmyadmin filters have a file.
fail2ban_ensure_authlog() {
	[ -e /var/log/auth.log ] && return 0
	touch /var/log/auth.log
	chmod 640 /var/log/auth.log
	chown root:adm /var/log/auth.log 2> /dev/null
}

# One jail per client in WEBMAIL_SYSTEM, read from the FILE for the installer's sake, plus the log it watches.
fail2ban_gate_webmail_jails() {
	local wm
	[ -f "$F2B_OURS" ] || return 0
	wm="$(sed -n "s/^WEBMAIL_SYSTEM='\([^']*\)'.*/\1/p" "$HESTIA/conf/hestia.conf" 2> /dev/null)"
	case ",$wm," in
		*,roundcube,*)
			fail2ban_set_enabled 'roundcube-auth' 'true'
			fail2ban_ensure_webmail_log /var/log/roundcube/userlogins.log
			;;
		*) fail2ban_set_enabled 'roundcube-auth' 'false' ;;
	esac
	case ",$wm," in
		*,tachyon,*)
			fail2ban_set_enabled 'tachyon-auth' 'true'
			fail2ban_ensure_webmail_log /var/log/tachyon/fail2ban/auth.txt
			;;
		*) fail2ban_set_enabled 'tachyon-auth' 'false' ;;
	esac
}

# For a runtime client add/remove. No-op unless fail2ban is ours and running, so callers need no gate.
fail2ban_refresh_webmail() {
	[ "${FIREWALL_EXTENSION:-}" = 'fail2ban' ] || return 0
	systemctl -q is-active fail2ban 2> /dev/null || return 0
	fail2ban_gate_webmail_jails
	systemctl reload-or-restart fail2ban > /dev/null 2>&1
}

# Owned by caddy, the pool that writes it; created up front so the jail has a file to watch.
fail2ban_ensure_webmail_log() {
	local f="$1"
	[ -e "$f" ] && return 0
	mkdir -p "$(dirname "$f")"
	touch "$f"
	chown -R caddy:caddy "$(dirname "$f")" 2> /dev/null
	chmod 640 "$f" 2> /dev/null
}

# The jails our config enables, by name: the reference the smoke and h-list-firewall-jail hold the daemon to.
fail2ban_enabled_jails() {
	[ -f "$F2B_OURS" ] || return 0
	awk '/^\[/ { j = substr($0, 2, length($0) - 2) }
	     /^enabled[[:space:]]*=[[:space:]]*true/ { if (j != "") print j }' "$F2B_OURS"
}

# The logpath our config gives a jail, before fail2ban expands any glob in it.
fail2ban_jail_logpath() {
	awk -v jail="[$1]" '
		$0 == jail { inj = 1; next }
		/^\[/ { inj = 0 }
		inj && /^logpath[[:space:]]*=/ { sub(/^logpath[[:space:]]*=[[:space:]]*/, ""); print; exit }
	' "$F2B_OURS" 2> /dev/null
}

# Mirror the whitelist into ignoreip so a whitelisted address is never even counted. Own file, whole rewrite.
fail2ban_sync_ignoreip() {
	local excludes="$CONF_DIR/firewall/excludes.conf" ips='' rc=0 a keep=()
	[ -d "$F2B_DIR/jail.d" ] || return 0
	# shellcheck source=/usr/local/hestia/include/firewall.sh
	declare -F fw_is_addr > /dev/null 2>&1 || source "$HESTIA/include/firewall.sh"
	# grep rc 0/1 is the normal empty case; rc>=2 is a real read failure and must not vanish into `|| true`.
	if [ -f "$excludes" ]; then
		ips="$(grep -oE "$FW_ADDR_RE|$FW_ADDR6_RE" "$excludes")" || rc=$?
		[ "$rc" -le 1 ] || check_result "$E_PARSING" "fail2ban_sync_ignoreip: cannot read $excludes (grep rc=$rc)"
		while read -r a; do
			# What the firewall leaves out stays out: fail2ban reads 10.0.0.0/08 as a /8. Only a firm no drops it.
			if [ -n "$a" ] && [ "$(_is_cidr_valid "$a" 46)" != 1 ]; then keep+=("$a"); fi
		done <<< "$ips"
		printf -v ips '%s ' "${keep[@]}"
		ips="${ips% }"
	fi
	# Written even when the whitelist is empty: loopback belongs in ignoreip regardless.
	{
		echo "# Generated by fail2ban_sync_ignoreip from firewall/excludes.conf - do not edit."
		echo "# Manage entries with h-add-firewall-exclude / h-delete-firewall-exclude."
		echo "[DEFAULT]"
		echo "ignoreip = 127.0.0.1/8 ::1 $ips"
	} > "$F2B_WHITELIST"
	chmod 644 "$F2B_WHITELIST" 2> /dev/null
}

fail2ban_apply() {
	local mail="${1:-no}" ftp="${2:-no}"
	fail2ban_install_config
	fail2ban_disable_distro_jails
	fail2ban_gate_jails "$mail" "$ftp"
	fail2ban_gate_web_jail
	fail2ban_gate_webmail_jails
	fail2ban_ensure_authlog
	fail2ban_sync_ignoreip
	fail2ban_prune_empty_jails
	systemctl -q enable fail2ban 2> /dev/null
	fail2ban_restart
}

# Chain names are captured before the loop, since h-delete-firewall-chain rewrites chains.conf as it goes.
# Without KEEP_RECORDS the banlist records go too: an admin removing the addon wants the bans gone.
fail2ban_teardown() {
	local chains="$CONF_DIR/firewall/chains.conf" chain
	systemctl -q disable --now fail2ban 2> /dev/null
	if [ -f "$chains" ]; then
		for chain in $(sed -n "s/.*CHAIN='\([^']*\)'.*/\1/p" "$chains"); do
			"$BIN/h-delete-firewall-chain" "$chain" > /dev/null 2>&1
		done
	fi
	rm -f "$F2B_OURS" "$F2B_WHITELIST"
}
