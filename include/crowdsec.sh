#!/bin/bash
# Engine + nginx Layer-A bouncer for the current web model. Idempotent; no-op when nginx is not the front.

# Sourced here rather than in each caller. Guarded: re-sourcing would reset an in-flight batch.
# shellcheck source=/usr/local/hestia/include/firewall.sh
declare -F fw_set_chain_destroy > /dev/null 2>&1 || source "$HESTIA/include/firewall.sh"

# The EXPOSED web server (PROXY_SYSTEM fronts in 'both'), not "is nginx installed".
crowdsec_public_web() {
	if [ -n "$PROXY_SYSTEM" ]; then
		echo "$PROXY_SYSTEM"
	else
		echo "$WEB_SYSTEM"
	fi
}

# Local-only engine: no central blocklist pull and no signal sharing.
crowdsec_disable_capi() {
	local cfg="/etc/crowdsec/config.yaml"
	[ -f "$cfg" ] || return 0
	grep -qE '^[[:space:]]*credentials_path:.*online_api_credentials' "$cfg" || return 0
	sed -i -E \
		-e 's|^([[:space:]]*)(online_client:.*)|\1# \2 (local-only, #186)|' \
		-e 's|^([[:space:]]*)(credentials_path:[[:space:]]*/etc/crowdsec/online_api_credentials.*)|\1# \2|' \
		"$cfg"
}

# The packages leave both credential files 0644 though they hold machine passwords, and customers have shells here.
crowdsec_secure_credentials() {
	chmod 600 /etc/crowdsec/local_api_credentials.yaml /etc/crowdsec/online_api_credentials.yaml 2> /dev/null || true
}

# Inverse of crowdsec_disable_capi, for a runtime switch back to the community blocklist.
crowdsec_enable_capi() {
	local cfg="/etc/crowdsec/config.yaml" creds="/etc/crowdsec/online_api_credentials.yaml"
	[ -f "$cfg" ] || return 0
	local uncommented=0
	if ! grep -qE '^[[:space:]]*credentials_path:.*online_api_credentials' "$cfg"; then
		# Anchored on disable_capi's own marker, so a hand-commented config is not silently rewritten.
		sed -i -E \
			-e 's|^([[:space:]]*)# (online_client:.*) \(local-only, #186\)$|\1\2|' \
			-e 's|^([[:space:]]*)# (credentials_path:[[:space:]]*/etc/crowdsec/online_api_credentials.*)$|\1\2|' \
			"$cfg"
		grep -qE '^[[:space:]]*credentials_path:.*online_api_credentials' "$cfg" || {
			echo "CrowdSec: could not re-enable the CAPI online_client in $cfg - edit it by hand." >&2
			return 1
		}
		uncommented=1
	fi
	# `cscli capi register` loads the file before writing it: an empty one is enough, an absent one fails.
	if [ ! -f "$creds" ]; then
		: > "$creds"
		chmod 600 "$creds"
		if ! cscli capi register -f "$creds" > /dev/null 2>&1 || ! grep -q '^login:' "$creds" 2> /dev/null; then
			# Config pointing at absent credentials keeps the engine running but never reaching the CAPI.
			rm -f "$creds"
			[ "$uncommented" = 1 ] && crowdsec_disable_capi
			echo "CrowdSec: CAPI registration failed - left in local mode. Check egress and 'cscli capi status'." >&2
			return 1
		fi
	elif ! grep -q '^login:' "$creds" 2> /dev/null; then
		[ "$uncommented" = 1 ] && crowdsec_disable_capi
		echo "CrowdSec: $creds carries no CAPI login - fix or delete it, then retry." >&2
		return 1
	fi
	crowdsec_secure_credentials
}

# Derived from the box, never stored: install.conf is the recipe, not the state. mesh+capi is a legacy state that
# the callers map onto one model.
crowdsec_current_mode() {
	local mesh=0 capi=0
	# No engine is "none", not "local". The config alone is not the engine: a delete without PURGE_DATA keeps it.
	{ [ -f /etc/crowdsec/config.yaml ] && command -v cscli > /dev/null 2>&1; } || {
		echo "none"
		return 0
	}
	[ -f "$CONF_DIR/crowdsec/mesh.conf" ] && mesh=1
	grep -qE '^[[:space:]]*credentials_path:.*online_api_credentials' /etc/crowdsec/config.yaml 2> /dev/null && capi=1
	if [ "$mesh" = 1 ] && [ "$capi" = 1 ]; then
		echo "mesh+capi"
	elif [ "$mesh" = 1 ]; then
		echo "mesh"
	elif [ "$capi" = 1 ]; then
		echo "capi"
	else
		echo "local"
	fi
}

# CROWDSEC_SYSTEM from the box, never from the recipe; "none" is an empty key. Called wherever the model can change:
# apply, mode switch, mesh on/off, delete.
crowdsec_status_record() {
	local m
	m=$(crowdsec_current_mode)
	[ "$m" = 'none' ] && m=''
	change_sys_value "CROWDSEC_SYSTEM" "$m"
}

# SSH detection only when fail2ban is absent, or the two double up. Per scenario, not collection: crowdsecurity/linux
# would re-pull sshd, while dropping the two scenarios keeps its parsers. fail2ban is read from the FILE because the
# installer shell never sees the key it just wrote.
CS_BF_SCENARIOS="crowdsecurity/ssh-bf crowdsecurity/ssh-slow-bf"
crowdsec_gate_bruteforce() {
	command -v cscli > /dev/null 2>&1 || return 0
	local f2b changed='no' s f
	f2b="$(sed -n "s/^FIREWALL_EXTENSION='\([^']*\)'.*/\1/p" "$HESTIA/conf/hestia.conf" 2> /dev/null)"
	for s in $CS_BF_SCENARIOS; do
		f="/etc/crowdsec/scenarios/${s##*/}.yaml"
		if [ "$f2b" = 'fail2ban' ]; then
			[ -e "$f" ] && {
				cscli scenarios remove "$s" > /dev/null 2>&1
				changed='yes'
			}
		else
			[ -e "$f" ] || {
				cscli scenarios install "$s" > /dev/null 2>&1
				changed='yes'
			}
		fi
	done
	[ "$changed" = 'yes' ] && systemctl reload crowdsec > /dev/null 2>&1
	return 0
}

# libnginx-mod-http-lua requires the distribution's nginx ABI, which only the distribution's nginx provides; the
# nginx.org package (preset latest) has none, so the bouncer cannot load there.
crowdsec_l7_capable() {
	dpkg-query -W -f='${Provides}' nginx 2> /dev/null | grep -q 'nginx-abi-'
}

# Install and wire CrowdSec detection and the nginx Layer-A bouncer. Safe to re-run.
# Usage: crowdsec_apply [MODE]   MODE = capi (default) | local | mesh
# The caller passes the mode: only it knows whether the recipe (installer) or the box (a command) is the truth.
crowdsec_apply() {
	local share="$HESTIA/share/crowdsec" mode="${1:-capi}"

	if [ "$(crowdsec_public_web)" != "nginx" ]; then
		echo "CrowdSec: nginx is not the public front - nothing to apply."
		crowdsec_status_record
		return 0
	fi

	local l7='yes' pkgs='crowdsec libnginx-mod-http-lua'
	if ! crowdsec_l7_capable; then
		l7='no'
		pkgs='crowdsec'
		# Without the bouncer only the box's own detections reach L3, so central and peer bans would go unenforced.
		if [ "$mode" != 'local' ]; then
			echo "CrowdSec: this nginx has no lua module, so only local detection with the L3 feeder applies - mode local."
			mode='local'
		fi
	fi

	# The lua module auto-loads and pulls lua-resty-core itself.
	# shellcheck disable=SC2086 # deliberate package list
	DEBIAN_FRONTEND=noninteractive apt-get -y -qq install $pkgs > /dev/null 2>&1 \
		|| {
			echo "CrowdSec: package install failed" >&2
			return 1
		}

	# Hub failures are non-fatal: a network hiccup must not abort the setup.
	cscli hub update > /dev/null 2>&1 || true
	local col
	while read -r col; do
		case "$col" in '' | \#*) continue ;; esac
		cscli collections install "$col" > /dev/null 2>&1 || true
	done < "$share/collections.list"
	# nginx-req-limit-exceeded turns OUR Layer-B 429 into a ban. Removing taints the collection, so re-runs keep it out.
	cscli scenarios remove crowdsecurity/nginx-req-limit-exceeded > /dev/null 2>&1 || true
	# The nginx front logs under /var/log/$WEB_SYSTEM/domains with the real client IP, in 'both' on the apache2 path.
	mkdir -p /etc/crowdsec/acquis.d
	sed "s|%WEB_SYSTEM%|$WEB_SYSTEM|g" "$share/acquis.d/hestia-nginx.yaml" \
		> /etc/crowdsec/acquis.d/hestia-nginx.yaml

	if [ "$l7" = 'yes' ]; then
		crowdsec_l7_wire || return 1
	else
		# A box that had the bouncer keeps no fragment that requires the missing module.
		crowdsec_remove_nginx
	fi
	# Layer B (bot rate limiting) is botpolicy in include/domain.sh; CrowdSec owns Layer A only.

	# Only 'capi' keeps the central blocklist. mesh is local plus peer exchange, so it must not enrol either.
	[ "$mode" = "capi" ] || crowdsec_disable_capi

	crowdsec_secure_credentials

	crowdsec_domain_default
	crowdsec_whitelist_sync

	systemctl restart crowdsec > /dev/null 2>&1 || true
	if nginx_test > /dev/null 2>&1; then
		systemctl reload nginx > /dev/null 2>&1 || systemctl restart nginx > /dev/null 2>&1
	else
		echo "CrowdSec: nginx config test failed after wiring - not reloading" >&2
		return 1
	fi

	# L3 bans the same decisions at SYN level; non-fatal, so L7 stays up if its wiring fails.
	crowdsec_l3_setup || echo "CrowdSec: L3 feeder setup reported an issue" >&2

	# fail2ban owns brute force when present and CrowdSec owns Layer 7, so each side drops the other's jobs.
	crowdsec_gate_bruteforce
	if [ "$(sed -n "s/^FIREWALL_EXTENSION='\([^']*\)'.*/\1/p" "$HESTIA/conf/hestia.conf" 2> /dev/null)" = 'fail2ban' ] \
		&& [ -f /etc/fail2ban/jail.d/hestia.local ]; then
		# shellcheck source=/usr/local/hestia/include/firewall.sh
		declare -F fail2ban_gate_web_jail > /dev/null 2>&1 || source "$HESTIA/include/firewall.sh"
		fail2ban_gate_web_jail
		systemctl reload-or-restart fail2ban > /dev/null 2>&1
	fi

	crowdsec_status_record
	if [ "$l7" = 'yes' ]; then
		echo "CrowdSec: applied (nginx front, L7 bouncer hestia-nginx + L3 set feeder)."
	else
		echo "CrowdSec: applied (nginx front, L3 set feeder; no L7 bouncer on this nginx)."
	fi
}

# The L7 bouncer: key, lua code and the nginx init. Only where crowdsec_l7_capable.
crowdsec_l7_wire() {
	local share="$HESTIA/share/crowdsec"
	# cscli shows the key only at creation, so it lives in the lua config and is recreated only when missing.
	mkdir -p /etc/crowdsec/bouncers
	local keyfile="/etc/crowdsec/bouncers/hestia-nginx.lua"
	if ! cscli bouncers list -o raw 2> /dev/null | grep -q '^hestia-nginx,' || [ ! -s "$keyfile" ]; then
		cscli bouncers delete hestia-nginx > /dev/null 2>&1 || true
		local key
		key=$(cscli bouncers add hestia-nginx -o raw 2> /dev/null)
		[ -n "$key" ] || {
			echo "CrowdSec: bouncer registration failed" >&2
			return 1
		}
		# umask, not only the chmod below: the file holds the key from its first byte on.
		(
			umask 077
			cat > "$keyfile" <<- EOF
				-- CrowdSec nginx bouncer config. Generated - do not edit.
				return {
					host = "127.0.0.1", port = 8054,
					api_key = "$key",
					cache_ttl = 30, ban_ttl = 60, timeout = 1000, fail_open = true,
					dict = "crowdsec_cache",
				}
			EOF
		)
		# Only nginx's master (root) reads it, at (re)load before the workers fork.
		chmod 600 "$keyfile"
	fi

	# The code sits next to its config: share/ is a copy source, never a runtime include path. The update path never
	# runs this setup, so the code is refreshed only when the CrowdSec setup itself runs again.
	cp -f "$share/lua/hestia_bouncer.lua" /etc/crowdsec/bouncers/hestia_bouncer.lua
	cp -f "$share/nginx/crowdsec_init.conf" /etc/nginx/conf.d/crowdsec_init.conf
}

# Own feeder fills the set, h-update-firewall owns the DROP. Not the OS firewall bouncer: it panics.
crowdsec_l3_setup() {
	local share="$HESTIA/share/crowdsec"
	local marker="$CONF_DIR/firewall/crowdsec.conf"

	command -v cscli > /dev/null 2>&1 || {
		echo "CrowdSec: cscli missing, L3 skipped" >&2
		return 1
	}
	# jq drives the feeder's decision filter.
	command -v jq > /dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get -y -qq install jq > /dev/null 2>&1

	mkdir -p "$CONF_DIR/firewall"
	if [ ! -f "$marker" ]; then
		cat > "$marker" <<- EOF
			# HestiaRE CrowdSec L3 marker: presence enables the set, the DROP chain and the feeder timer.
			# Managed by include/crowdsec.sh; do not edit.
			SET='crowdsec-blacklists'
		EOF
		chmod 640 "$marker"
	fi

	# h-update-firewall self-guards mid-install: no rules.conf yet, the configure stage rebuilds later.
	cp -f "$share/systemd/hestia-crowdsec-l3.service" /etc/systemd/system/hestia-crowdsec-l3.service
	cp -f "$share/systemd/hestia-crowdsec-l3.timer" /etc/systemd/system/hestia-crowdsec-l3.timer
	systemctl daemon-reload
	systemctl enable --now hestia-crowdsec-l3.timer > /dev/null 2>&1 || true
	"$BIN/h-update-firewall-crowdsec" > /dev/null 2>&1 || true
	"$BIN/h-update-firewall" > /dev/null 2>&1 || true
}

# Remove the L3 wiring; leaves the engine and /etc/crowdsec.
crowdsec_l3_teardown() {
	systemctl disable --now hestia-crowdsec-l3.timer > /dev/null 2>&1 || true
	systemctl stop hestia-crowdsec-l3.service > /dev/null 2>&1 || true
	rm -f /etc/systemd/system/hestia-crowdsec-l3.service /etc/systemd/system/hestia-crowdsec-l3.timer
	systemctl daemon-reload
	rm -f "$CONF_DIR/firewall/crowdsec.conf"
	# Directly: with the marker gone, h-update-firewall skips the crowdsec chain.
	fw_set_chain_destroy hestia-crowdsec crowdsec-blacklists
	rm -f "$CONF_DIR/firewall/crowdsec.iplist"
	"$BIN/h-update-firewall" > /dev/null 2>&1 || true
}

# The CROWDSEC field is intent, this is capability: an nginx without the bouncer fails the whole config or answers
# 500 per request. Keyed on the artefact the apply step installs.
crowdsec_domain_capable() {
	local sys
	if [ -n "$PROXY_SYSTEM" ]; then sys="$PROXY_SYSTEM"; else sys="$WEB_SYSTEM"; fi
	[ "$sys" = "nginx" ] && [ -f /etc/nginx/conf.d/crowdsec_init.conf ]
}

# Per-domain Layer-A ban check in the public nginx vhost dir (apache has no CrowdSec). Removed when off, so the
# vhost's `include ...nginx.crowdsec.conf*;` glob is a no-op for that domain.
crowdsec_render_domain_fragment() {
	local user="$1" domain="$2"

	local frag="$HOMEDIR/$user/conf/web/$domain/nginx.crowdsec.conf"
	# The switch has two halves, this fragment (L7) and whether the domain's log is read at all.
	crowdsec_whitelist_sync
	# Leftovers of a removal go at the next rebuild.
	if ! crowdsec_domain_capable; then
		rm -f "$frag"
		return 0
	fi

	local rec cs
	rec=$(grep -m1 -F "DOMAIN='$domain'" "$CONF_DIR/users/$user/web.conf" 2> /dev/null)
	[ -n "$rec" ] || return 0
	cs=$(sed -n "s/.*CROWDSEC='\([^']*\)'.*/\1/p" <<< "$rec")

	# Rewrite phase, i.e. ahead of auth_basic 401, the forcessl 301 and limit_req: banned is refused first.
	if [ "$cs" = "yes" ]; then
		echo 'rewrite_by_lua_block { require("hestia_bouncer").allow() }' > "$frag"
		chown root:"$user" "$frag"
		chmod 640 "$frag"
	else
		rm -f "$frag"
	fi
}

# A removal deletes every fragment while the records keep CROWDSEC, so an add renders them again from the records.
crowdsec_render_all_fragments() {
	local wc user d
	crowdsec_whitelist_sync
	for wc in "$CONF_DIR"/users/*/web.conf; do
		[ -e "$wc" ] || continue
		user=$(basename "$(dirname "$wc")")
		for d in $(sed -n "s/^DOMAIN='\([^']*\)'.*CROWDSEC='yes'.*/\1/p" "$wc"); do
			crowdsec_render_domain_fragment "$user" "$d"
		done
	done
	nginx_test > /dev/null 2>&1 && systemctl reload nginx > /dev/null 2>&1
	return 0
}

CS_WHITELIST=/etc/crowdsec/parsers/s02-enrich/hestia-whitelist.yaml
CS_WHITELIST_REFUSED=""

# What CrowdSec must not count: the firewall whitelist, which every other layer already exempts, and the logs of the
# domains whose switch is off, so no ban arises from them at L7 or L3. The log paths come from our acquisition file,
# so they are exactly what CrowdSec reads. Loopback always, so the file exists and parses even with nothing else in it.
# A file the engine refuses goes back to the previous one: an unparsable parser stops all detection. A deleted domain's
# paths stay until the next sync, harmless: its log is gone, and a domain added under that name syncs on its add.
crowdsec_whitelist_sync() {
	local excludes="$CONF_DIR/firewall/excludes.conf" acq=/etc/crowdsec/acquis.d/hestia-nginx.yaml
	local dir tmp keep="${CS_WHITELIST%/*}/.hestia-whitelist.keep" a wc d ips=() cidrs=() srcs=()
	command -v crowdsec > /dev/null 2>&1 && [ -d "${CS_WHITELIST%/*}" ] || return 0
	# Left by an interrupted run, it is the last file that passed; the one beside it may not have.
	[ -f "$keep" ] && mv -f "$keep" "$CS_WHITELIST"
	if [ -f "$excludes" ]; then
		while read -r a; do
			# One address the engine cannot parse would make it refuse the whole file; an unanswered check keeps it.
			[ "$(_is_cidr_valid "$a" 46)" = 1 ] && continue
			case "$a" in */*) cidrs+=("$a") ;; *) ips+=("$a") ;; esac
		done < <(grep -E "$FW_ADDR_RE|$FW_ADDR6_RE" "$excludes")
	fi
	dir=$(sed -n 's|^[[:space:]]*-[[:space:]]*\(/[^*]*\)/\*\.log[[:space:]]*$|\1|p' "$acq" 2> /dev/null | head -n1)
	if [ -n "$dir" ]; then
		for wc in "$CONF_DIR"/users/*/web.conf; do
			[ -e "$wc" ] || continue
			while read -r d; do
				[ -n "$d" ] && srcs+=("\"$dir/$d.log\"" "\"$dir/$d.error.log\"")
			done < <(sed -n "/CROWDSEC='yes'/!s/^DOMAIN='\([^']*\)'.*/\1/p" "$wc")
		done
	fi
	# Beside the file, but not *.yaml: the engine loads every yaml in the stage.
	tmp=$(mktemp "${CS_WHITELIST%/*}/.hestia-whitelist.XXXXXX") || return 0
	{
		echo "# Generated by crowdsec_whitelist_sync from firewall/excludes.conf and the CROWDSEC field of the web"
		echo "# domains. Do not edit: the firewall whitelist and the domains' CrowdSec switch rewrite it."
		echo "name: hestia/whitelist"
		echo 'description: "HestiaRE: the firewall whitelist and the logs of the domains with CrowdSec off"'
		echo "whitelist:"
		echo '  reason: "hestia whitelist"'
		echo "  ip:"
		for a in 127.0.0.1 ::1 "${ips[@]}"; do echo "    - \"$a\""; done
		if [ "${#cidrs[@]}" -gt 0 ]; then
			echo "  cidr:"
			for a in "${cidrs[@]}"; do echo "    - \"$a\""; done
		fi
		if [ "${#srcs[@]}" -gt 0 ]; then
			printf -v a '%s,' "${srcs[@]}"
			echo "  expression:"
			echo "    - evt.Line.Src in [${a%,}]"
		fi
	} > "$tmp" || {
		rm -f "$tmp"
		return 0
	}
	if cmp -s "$tmp" "$CS_WHITELIST"; then
		rm -f "$tmp"
		return 0
	fi
	chmod 644 "$tmp"
	[ -f "$CS_WHITELIST" ] && cp -p "$CS_WHITELIST" "$keep"
	mv -f "$tmp" "$CS_WHITELIST"
	if crowdsec -t -c /etc/crowdsec/config.yaml > /dev/null 2>&1; then
		systemctl reload crowdsec > /dev/null 2>&1 || true
	else
		if [ -f "$keep" ]; then mv -f "$keep" "$CS_WHITELIST"; else rm -f "$CS_WHITELIST"; fi
		CS_WHITELIST_REFUSED=yes
		echo "[ ! ] CrowdSec refused its whitelist, the previous one stays: check crowdsec -t" >&2
	fi
	rm -f "$keep"
	return 0
}

# A domain switch the engine did not take goes back, so the record, the fragment and the whitelist keep agreeing.
crowdsec_switch_refused_undo() { # USER DOMAIN PREVIOUS_VALUE
	[ -n "$CS_WHITELIST_REFUSED" ] || return 0
	update_object_value 'web' 'DOMAIN' "$2" '$CROWDSEC' "$3"
	crowdsec_render_domain_fragment "$1" "$2"
	check_result "$E_UPDATE" "CrowdSec refused its whitelist, so the switch stays as it was: check crowdsec -t"
}

# Deleted, then checked until none is left: a reload restarts the local API, and a delete sent in that second is lost
# without a word. Simulated decisions ban nobody, so only the real ones have to be gone.
crowdsec_decisions_clear() { # CSCLI_SELECTOR...
	local i out
	command -v cscli > /dev/null 2>&1 || return 0
	if ! systemctl is-active --quiet crowdsec; then
		echo "[ ! ] CrowdSec is not running, so its decisions for $* were not deleted" >&2
		return 0
	fi
	for i in $(seq 1 15); do
		cscli decisions delete "$@" > /dev/null 2>&1
		out=$(cscli decisions list --no-simu "$@" -o json 2> /dev/null) \
			&& [ "$(jq '[.[]?.decisions[]?] | length' <<< "$out" 2> /dev/null)" = 0 ] && return 0
		sleep 1
	done
	echo "[ ! ] CrowdSec still holds decisions for $*: cscli decisions delete $*" >&2
	return 0
}

# A whitelisted address loses its decisions as well, or the L7 bouncer keeps answering 403 until they expire.
crowdsec_decisions_release() { # IP_CIDR
	case "$1" in
		*/*) crowdsec_decisions_clear --range "$1" --contained ;;
		*) crowdsec_decisions_clear --ip "$1" ;;
	esac
}

# NAME<TAB>on|off<TAB>DESCRIPTION per installed scenario an admin may switch. Off is CrowdSec's simulation, read from
# its own simulation.yaml, so there is no second list: exclusions are the simulated ones, or with the global switch on
# the ones that are not. The SSH pair belongs to the firewall model (crowdsec_gate_bruteforce) and is left out.
crowdsec_scenarios() {
	local f=/etc/crowdsec/simulation.yaml out global sim
	command -v cscli > /dev/null 2>&1 || return 0
	out=$(cscli scenarios list -o json 2> /dev/null) || return 1
	global=$(sed -n 's/^simulation:[[:space:]]*\([a-z]*\).*/\1/p' "$f" 2> /dev/null)
	sim=$(sed -n '/^exclusions:/,/^[^[:space:]-]/s/^[[:space:]]*-[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$f" 2> /dev/null)
	case "$global" in on | true) global=on ;; *) global=off ;; esac
	jq -r --arg global "$global" --arg sim "$sim" --arg own "$CS_BF_SCENARIOS" '
		($sim | split("\n") | map(select(. != ""))) as $ex | ($own | split(" ")) as $own
		| .scenarios[]? | .name as $n | select($own | any(. == $n) | not)
		| (($ex | any(. == $n)) != ($global == "on")) as $simulated
		| [$n, (if $simulated then "off" else "on" end), (.description // "")] | @tsv' <<< "$out"
}

# A domain without a choice gets the one a new domain gets. Before #1381 an empty field showed as off in the panel
# while CrowdSec still read the domain's log; now off means not read, so empty would silently mean unwatched.
crowdsec_domain_default() {
	local wc
	for wc in "$CONF_DIR"/users/*/web.conf; do
		[ -e "$wc" ] || continue
		grep -q "^DOMAIN=" "$wc" || continue
		sed -i -e "/^DOMAIN=/{s/ CROWDSEC=''/ CROWDSEC='yes'/" \
			-e "/ CROWDSEC='/!s/ SUSPENDED='/ CROWDSEC='yes' SUSPENDED='/}" "$wc" \
			|| echo "[ ! ] $wc: the CrowdSec default was not written" >&2
	done
}

# The update's way in: hestia.conf is not loaded there, and the renderer needs the web model from it.
crowdsec_whitelist_apply() {
	(
		source_conf "$HESTIA/conf/hestia.conf"
		crowdsec_domain_default
		crowdsec_render_all_fragments
	)
	[ -f "$CS_WHITELIST" ] || echo '[ ! ] CrowdSec did not take its whitelist; the next update retries.'
	return 0
}

# Remove the nginx-side wiring (leaves the engine + /etc/crowdsec saved state).
crowdsec_remove_nginx() {
	rm -f /etc/nginx/conf.d/crowdsec_init.conf /etc/crowdsec/bouncers/hestia_bouncer.lua
	# Fragments left behind require the module just removed and answer 500, yet nginx -t passes while the lua module
	# is installed. Found from the tree, not the records: a fragment can outlive the record that asked for it.
	find "${HOMEDIR:-/home}" -mindepth 5 -maxdepth 5 -path '*/conf/web/*' -name 'nginx.crowdsec.conf' \
		-delete 2> /dev/null
	nginx_test > /dev/null 2>&1 && { systemctl reload nginx > /dev/null 2>&1 || true; }
}

# CrowdSec fleet mesh: each box serves its ban list at /mesh-decisions.php behind a per-peer token and pulls its
# peers' over the panel port; the LAPI stays loopback. TLS is pinned by SPKI, as panel certs are usually self-signed.
# curl reads tokens from a 0600 config; the panel hands its payload over in a 0600 file and sees only token hashes.

MESH_CONF_FILE="$CONF_DIR/crowdsec/mesh.conf"
MESH_PEERS_CONF="$CONF_DIR/crowdsec/peers.conf"
MESH_PAIRING_CONF="$CONF_DIR/crowdsec/pairing.conf"
MESH_RUN_DIR='/run/hestia/mesh'

# Returns 1 when the mesh is off: the conf's presence IS the switch, so callers no-op quietly.
mesh_load() {
	[ -f "$MESH_CONF_FILE" ] || return 1
	# shellcheck source=/etc/hestia/crowdsec/mesh.conf
	source "$MESH_CONF_FILE"
	MESH_TTL="${MESH_TTL:-30m}"
	MESH_PUBLISH="${MESH_PUBLISH:-/var/lib/crowdsec/mesh/published.json}"
	MESH_PEERS_DIR="${MESH_PEERS_DIR:-/var/lib/crowdsec/mesh/peers}"
	MESH_MAX_PER_PEER="${MESH_MAX_PER_PEER:-5000}"
	MESH_MAX_TOTAL="${MESH_MAX_TOTAL:-50000}"
	MESH_PAIRING_TTL="${MESH_PAIRING_TTL:-900}"
	MESH_PAIRING_TRIES="${MESH_PAIRING_TRIES:-5}"
	MESH_STALE_MIN="${MESH_STALE_MIN:-360}"
	return 0
}

# The id doubles as filename, scenario suffix and firewall comment, hence the charset and the cap; the trailing
# strip because is_comment_format_valid rejects a trailing . or -.
mesh_peer_id() {
	local id
	id=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9._-' | cut -c1-32)
	id=$(printf '%s' "$id" | sed -e 's/^[^a-z0-9]*//' -e 's/[^a-z0-9]*$//')
	printf '%s' "$id"
}

mesh_fw_comment() { printf 'hestia-mesh %s' "$1"; }

# MESH_TTL ("30m") in seconds, for deciding when imported decisions need renewing.
mesh_ttl_seconds() {
	local t="${MESH_TTL:-30m}" n u
	n=${t%[smhd]}
	u=${t: -1}
	[[ "$n" =~ ^[0-9]+$ ]] || {
		echo 1800
		return
	}
	case "$u" in
		s) echo "$n" ;;
		m) echo $((n * 60)) ;;
		h) echo $((n * 3600)) ;;
		d) echo $((n * 86400)) ;;
		*) echo 1800 ;;
	esac
}

# Compare secrets without storing plaintext.
mesh_hash() { printf '%s' "$1" | sha256sum | cut -f1 -d ' '; }

mesh_token_new() { openssl rand -hex 32; }

# The peer's key in curl's --pinnedpubkey form. Fetched over an unverified handshake on purpose:
# there is no CA to trust, the pin IS the identity from here on.
mesh_spki_pin() {
	local host="$1" port="$2" pin
	# bracketed: -connect splits on the last colon, and an address is full of them
	pin=$(echo | timeout 10 openssl s_client -connect "$(url_host "$host"):$port" 2> /dev/null \
		| openssl x509 -pubkey -noout 2> /dev/null \
		| openssl pkey -pubin -outform der 2> /dev/null \
		| openssl dgst -sha256 -binary 2> /dev/null | base64 | tr -d '\n')
	[ ${#pin} -ge 40 ] || return 1
	printf '%s' "$pin"
}

# Only ADDS to admin access: narrowing it to peers-only would lock the admin out. $1 may name several addresses,
# as a dual-stack peer calls back over v6 and one family alone would not match.
mesh_fw_open() {
	local addr peer="$2" comment opened=0
	for addr in $1; do
		case "$addr" in
			*:*) comment="$(mesh_fw_comment "$peer") v6" ;;
			*) comment="$(mesh_fw_comment "$peer")" ;;
		esac
		# By address and comment: a peer with two A records needs a rule for each.
		if grep -qF "IP='$addr' COMMENT='$comment'" "$CONF_DIR/firewall/rules.conf" 2> /dev/null; then
			opened=1
			continue
		fi
		$BIN/h-add-firewall-rule 'ACCEPT' "$addr" "${BACKEND_PORT:-8083}" 'TCP' "$comment" > /dev/null 2>&1 \
			&& opened=1
	done
	[ "$opened" = 1 ]
}

# FIXED strings: a peer id may carry dots and dashes, which an expression would read as meta.
mesh_fw_rule_ids() {
	local c
	[ -f "$CONF_DIR/firewall/rules.conf" ] || return 0
	c=$(mesh_fw_comment "$1")
	grep -F -e "COMMENT='$c'" -e "COMMENT='$c v6'" "$CONF_DIR/firewall/rules.conf" 2> /dev/null \
		| sed -n "s/^RULE='\([0-9]*\)'.*/\1/p"
}

mesh_fw_close() {
	local id
	for id in $(mesh_fw_rule_ids "$1"); do
		$BIN/h-delete-firewall-rule "$id" > /dev/null 2>&1
	done
	return 0
}

# A handoff path is a plain file in the staging dir and nothing else: the commands read and remove it as root.
mesh_handoff_valid() {
	[ "$(dirname -- "$1")" = "$MESH_RUN_DIR/in" ] && [[ "${1##*/}" =~ ^[A-Za-z0-9]{8,64}$ ]] \
		&& [ -f "$1" ] && [ ! -L "$1" ]
}

# The panel runs as `hestia` and reads neither /etc/hestia nor /var/lib/crowdsec, so it gets the payload and the
# serve-token HASHES under /run: no secret in argv, and a leak of this file yields no working token.
mesh_stage_serve() {
	mkdir -p "$MESH_RUN_DIR/in"
	chown root:hestia "$MESH_RUN_DIR" "$MESH_RUN_DIR/in" 2> /dev/null
	chmod 750 "$MESH_RUN_DIR"
	chmod 730 "$MESH_RUN_DIR/in"

	if [ -f "$MESH_PUBLISH" ]; then
		install -m 640 -o root -g hestia "$MESH_PUBLISH" "$MESH_RUN_DIR/published.json" 2> /dev/null
	fi

	local tmp str
	tmp=$(mktemp)
	if [ -f "$MESH_PEERS_CONF" ]; then
		while read -r str; do
			[ -z "$str" ] && continue
			unset PEER SERVE_TOKEN SUSPENDED
			parse_object_kv_list "$str"
			[ -n "$SERVE_TOKEN" ] || continue
			[ "$SUSPENDED" = 'yes' ] && continue
			echo "$(mesh_hash "$SERVE_TOKEN") $PEER"
		done < "$MESH_PEERS_CONF" >> "$tmp"
	fi
	install -m 640 -o root -g hestia "$tmp" "$MESH_RUN_DIR/tokens" 2> /dev/null
	rm -f "$tmp"
}

# Only a valid response replaces the last good copy, so an unreachable peer keeps its list rather than silently
# unbanning the fleet; one that stays gone ages out via MESH_STALE_MIN.
mesh_pull_peers() {
	[ -f "$MESH_PEERS_CONF" ] || return 0
	local str cfg out
	while read -r str; do
		[ -z "$str" ] && continue
		unset PEER HOST PORT PIN PULL_TOKEN SUSPENDED
		parse_object_kv_list "$str"
		# No pin, no pull: with -k the pin is the only thing that authenticates the peer, and every pairing records one.
		if [ -z "$PEER" ] || [ -z "$HOST" ] || [ -z "$PULL_TOKEN" ] || [ -z "$PIN" ]; then continue; fi
		[ "$SUSPENDED" = 'yes' ] && continue

		cfg=$(mktemp)
		chmod 600 "$cfg"
		{
			echo "url = \"https://$(url_host "$HOST"):${PORT:-8083}/mesh-decisions.php\""
			echo "header = \"Authorization: Bearer $PULL_TOKEN\""
			echo "pinnedpubkey = \"sha256//$PIN\""
		} > "$cfg"
		out=$(mktemp)
		if curl -fsS -k --config "$cfg" --max-time 20 --max-filesize 8000000 -o "$out" 2> /dev/null \
			&& jq -e 'type == "array"' "$out" > /dev/null 2>&1; then
			install -m 600 -o root -g root "$out" "$MESH_PEERS_DIR/$PEER.json" 2> /dev/null
		fi
		rm -f "$cfg" "$out"
	done < "$MESH_PEERS_CONF"

	find "$MESH_PEERS_DIR" -maxdepth 1 -name '*.json' -mmin "+$MESH_STALE_MIN" -delete 2> /dev/null
	return 0
}
