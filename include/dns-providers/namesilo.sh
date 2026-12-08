#!/bin/bash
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
	jq -r --arg z "$1" --arg ns "$DNSP_NAMESILO_NS" '
		def abs: ascii_downcase | rtrimstr(".") + ".";
		def ctl: "[[:cntrl:]]";
		[ (.reply.resource_record // [] | if type == "array" then .[] else . end
			| (.host // "" | ascii_downcase | rtrimstr(".")) as $h | (.value // "" | tostring) as $c
			| {rel: (if $h == "@" or $h == "" or $h == $z then "@" else ($h | rtrimstr(".\($z)")) end), type: .type,
				prio: (if (.type | IN("MX", "SRV")) then (.distance // "") else "" end), ttl: (.ttl // ""),
				value: (if (.type | IN("MX", "CNAME")) then ($c | abs)
					elif .type == "SRV" then ($c | split(":") | (.[0:2] | join(" ")) + " " + (.[2:] | join(":") | abs))
					elif .type == "CAA" then ($c | split(":") | "\(.[0]) \(.[1]) \"\(.[2:] | join(":"))\"")
					else $c end), flag: "", raw: $c}),
			($ns | split(" ")[] | {rel: "@", type: "NS", prio: "", ttl: "", value: "\(.).", flag: "ns", raw: .}) ]
		| .[] | [.rel, .type, (.prio | tostring), (.ttl | tostring), (.value | tostring), (.raw | tostring)] as $f
		| ($f | map(gsub(ctl; " "))) as $c
		| $c[0:5] + [if ($f | any(test(ctl))) then "ctl" else .flag end, $c[5]] | join("\t")' <<< "$DNSP_BODY"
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
