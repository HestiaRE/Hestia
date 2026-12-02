#!/bin/bash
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
	jq -r --arg z "$1" --arg ns "$DNSP_PORKBUN_NS" '
		def abs: ascii_downcase | rtrimstr(".") + ".";
		def ctl: "[[:cntrl:]]";
		[ (.records[]? | (.name // "" | ascii_downcase) as $n | (.content // "") as $c
			| {rel: (if $n == $z or $n == "" then "@" else ($n | rtrimstr(".\($z)")) end), type: .type,
				prio: (if (.type | IN("MX", "SRV")) then (.prio // "") else "" end), ttl: (.ttl // ""),
				value: (if (.type | IN("MX", "CNAME", "NS", "PTR", "ALIAS")) then ($c | abs) else $c end), flag: "",
				raw: $c}),
			($ns | split(" ")[] | {rel: "@", type: "NS", prio: "", ttl: "", value: "\(.).", flag: "ns", raw: .}) ]
		| .[] | [.rel, .type, (.prio | tostring), (.ttl | tostring), (.value | tostring), (.raw | tostring)] as $f
		| ($f | map(gsub(ctl; " "))) as $c
		| $c[0:5] + [if ($f | any(test(ctl))) then "ctl" else .flag end, $c[5]] | join("\t")' <<< "$DNSP_BODY"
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
