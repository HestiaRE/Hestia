#!/bin/bash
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
	jq -r --arg z "$1" "$DNSP_OVH_JQ"'
		def ctl: "[[:cntrl:]]";
		.[] | rec | [.rel, .type, (.prio | tostring), (.ttl | tostring), (.value | tostring), (.raw | tostring)] as $f
		| ($f | map(gsub(ctl; " "))) as $c
		| $c[0:5] + [if ($f | any(test(ctl))) then "ctl" else .flag end, $c[5]] | join("\t")' <<< "$DNSP_ZONE"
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
