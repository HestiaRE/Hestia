#!/bin/bash
# Update building blocks: conditions and actions behind one dispatcher, so a manifest entry is data.
# Boundary: a guard reports, an action writes. No upd_act_* in the smoke.
# One root, $HESTIA. The release is unpacked over the install tree before any of this runs.
#
# Trust: a manifest ships in the release tarball and is reviewed like any other file here, so an
# entry may name any path. path_delete and file_copy are therefore checked for shape, never for
# location. A deny list would read as protection it cannot give: the next path is one line away.

UPDATE_ROOT="${HESTIA:-/usr/local/hestia}"
# Higher than any version this project will carry: "every manifest, whatever the box runs".
UPD_VERSION_MAX=99999

# shellcheck source=/usr/local/hestia/include/main.sh
source "$UPDATE_ROOT/include/main.sh"

#----------------------------------------------------------#
# Conditions #
#----------------------------------------------------------#
# rc 0 true, rc 1 false, rc 2 entry is wrong. True and false silent: most are legitimately false.
# Box decides the value, tree decides the name. Unknown in hestia.conf is a box fact, unknown in the
# registry is a typo.

# Anchored, never sourced: key names are prefixes of each other, and a config is not a script.
# $1 goes into the expression unquoted on purpose: every caller passes a name the registry validated,
# or the literal VERSION. A name that is not in the registry never reaches here.
upd_key_value() {
	local conf="$UPDATE_ROOT/conf/hestia.conf"
	[ -f "$conf" ] || return 1
	sed -n "s/^$1='\\(.*\\)'\$/\\1/p" "$conf" | head -1
}

# Name check, first in every key condition.
upd_key_known() {
	sysreg_class "$1" > /dev/null 2>&1 && return 0
	echo "update: '$1' is no key in this tree's registry - a manifest entry cannot reference it" >&2
	return 2
}

# Absent == empty, one name.
upd_cond_key_empty() {
	upd_key_known "$1" || return 2
	[ -z "$(upd_key_value "$1")" ]
}

# Value outside the vocabulary: wrong entry, not false condition.
upd_cond_key_is() {
	upd_key_known "$1" || return 2
	sysreg_value_ok "$1" "$2" || {
		echo "update: '$2' is not a value $1 may carry" >&2
		return 2
	}
	[ "$(upd_key_value "$1")" = "$2" ]
}

# Token lists only; the registry says which.
upd_cond_key_has_token() {
	local tok toks=()
	upd_key_known "$1" || return 2
	[ "$(sysreg_tokens "$1")" = yes ] || {
		echo "update: $1 is not a token list - key_has_token does not apply" >&2
		return 2
	}
	IFS=, read -ra toks <<< "$(upd_key_value "$1")"
	for tok in "${toks[@]}"; do [ "$tok" = "$2" ] && return 0; done
	return 1
}

# The other direction, and the most common shape of update work there is: we ship something the box
# does not have yet. path_exists cannot say it, and the vocabulary has no negation.
upd_cond_path_absent() {
	[ -n "$1" ] || {
		echo "update: path_absent needs a path" >&2
		return 2
	}
	if [ -e "$1" ] || [ -L "$1" ]; then return 1; fi
	return 0
}

# File, directory or symlink in one type.
upd_cond_path_exists() {
	[ -n "$1" ] || {
		echo "update: path_exists needs a path" >&2
		return 2
	}
	[ -e "$1" ] || [ -L "$1" ]
}

# A regular file or directory where a symlink belongs: a tool that writes through the link's place leaves a copy.
upd_cond_path_not_link() {
	[ -n "$1" ] || {
		echo "update: path_not_link needs a path" >&2
		return 2
	}
	[ -e "$1" ] && [ ! -L "$1" ]
}

# True while an account or the box default names a language the panel no longer ships (#1160). Read
# from languages.json, which the overlay has replaced, so it holds before the dropped catalogs are deleted.
upd_cond_language_unlisted() {
	local out
	out=$(languages_unlisted) || {
		echo "update: languages.json is unusable - language_unlisted cannot decide" >&2
		return 2
	}
	[ -n "$out" ]
}

# True while a docker companion's subordinate ids are out of the order newuidmap maps, or its daemon runs on such a map.
upd_cond_docker_map_drift() {
	local u
	if ! declare -F companion_map_ok > /dev/null; then
		# shellcheck source=/usr/local/hestia/include/domain.sh
		declare -F docker_companion_map_apply > /dev/null 2>&1 || source "$UPDATE_ROOT/include/domain.sh" || return 2
	fi
	while IFS= read -r u; do
		[ -n "$u" ] || continue
		companion_map_ok "$u" || return 0
	done <<< "$(companion_users)"
	return 1
}

# True while an export still carries ADOPTED, which kept it out of the protected slots and its file on delete.
upd_cond_backup_export_adopted() {
	local f
	for f in "$CONF_DIR"/users/*/backup.conf; do
		[ -e "$f" ] || continue
		grep -qE "^BACKUP='[^']*' .* MODE='export' .*ADOPTED='yes'" "$f" && return 0
	done
	return 1
}

# True while a MySQL database of a record still has a grant whose name acts as a pattern, or its host is unreadable.
upd_cond_mysql_wildcard_grants() {
	[ -s "$UPDATE_ROOT/conf/mysql.conf" ] || return 1
	if ! declare -F mysql_wildcard_grants > /dev/null; then
		# shellcheck source=/usr/local/hestia/include/db.sh
		source "$UPDATE_ROOT/include/db.sh" || return 2
	fi
	[ -n "$(mysql_wildcard_grants)" ]
}

# True while the web config is behind the tenant isolation of 0.41: a PHP profile under TPL_OWN still as 0.40 shipped it,
# an apache vhost on a customer docroot without the catch-all worker, or a pool without sys_temp_dir whose profile has
# it. A profile the operator edited does not keep it true; web_isolation_apply names it instead.
upd_cond_web_isolation_behind() {
	local known="$UPDATE_ROOT/share/updates/patches/0.41/php-templates-shipped.sha256" f u rec dom be p
	[ -f "$known" ] || {
		echo "update: $known is missing, web_isolation_behind cannot decide" >&2
		return 2
	}
	for f in "$TPL_OWN"/php/*.tpl; do
		[ -e "$f" ] || continue
		grep -qxF "$(sha256sum < "$f" | cut -d ' ' -f 1)  templates/php/${f##*/}" "$known" && return 0
	done
	for f in /etc/apache2/conf.d/domains/*.conf; do
		[ -e "$f" ] || continue
		grep -q "^[[:space:]]*DocumentRoot $HOMEDIR/" "$f" && ! grep -qF 'ProxyPassMatch "^(?!)' "$f" && return 0
	done
	# In both, a protected domain needs apache's auth fragment beside nginx's.
	if [ "$(upd_key_value WEB_SYSTEM)" = apache2 ] && [ "$(upd_key_value PROXY_SYSTEM)" = nginx ]; then
		for f in "$HOMEDIR"/*/conf/web/*/nginx.conf_htaccess; do
			[ -e "$f" ] || continue
			[ -e "${f%/nginx.conf_htaccess}/apache2.conf_htaccess" ] && continue
			u=${f#"$HOMEDIR"/}
			grep -q "^SUSPENDED='yes'" "$CONF_DIR/users/${u%%/*}/user.conf" 2> /dev/null || return 0
		done
	fi
	# A suspended user's rebuild exits early and their pools stay as they were; unsuspending renders them anew.
	for f in "$CONF_DIR"/users/*/web.conf; do
		[ -e "$f" ] || continue
		grep -q "^SUSPENDED='yes'" "${f%/web.conf}/user.conf" 2> /dev/null && continue
		while IFS= read -r rec; do
			dom=$(sed -n "s/^DOMAIN='\([^']*\)'.*/\1/p" <<< "$rec")
			be=$(sed -n "s/.* BACKEND='\([^']*\)'.*/\1/p" <<< "$rec")
			[ -n "$dom" ] && [ -n "$be" ] || continue
			grep -q '^php_admin_value\[sys_temp_dir\]' "$(tpl_path php "$be.tpl")" 2> /dev/null || continue
			for p in /etc/php/*/fpm/pool.d/"$dom".conf /etc/php/*/fpm/users/*/"$dom".conf; do
				[ -e "$p" ] || continue
				grep -q '^php_admin_value\[sys_temp_dir\]' "$p" || return 0
			done
		done < "$f"
	done
	return 1
}

# Nothing in HestiaRE runs CGI: mod_fcgid ran any executable .fcgi in a docroot as www-data, past every customer boundary.
upd_cond_apache_cgi_present() {
	local m
	for m in fcgid suexec actions; do
		[ -e "/etc/apache2/mods-enabled/$m.load" ] && return 0
	done
	upd_cond_package_installed libapache2-mod-fcgid || upd_cond_package_installed apache2-suexec-custom
}

# customer_fpm_unit_behind: an installed version's customer master unit differs from the tree's template. A version
# without the unit is fpm_per_customer_behind's.
upd_cond_customer_fpm_unit_behind() {
	local out v f
	out=$("$UPDATE_ROOT/bin/h-list-sys-php" plain 2> /dev/null) || {
		echo "update: customer_fpm_unit_behind could not ask h-list-sys-php" >&2
		return 2
	}
	while read -r v; do
		[ -n "$v" ] || continue
		f="/etc/systemd/system/hestia-php$v-fpm@.service"
		[ -f "$f" ] || continue
		[ "$(< "$f")" = "$(sed "s|%version%|$v|g" "$UPDATE_ROOT/share/php-fpm/hestia-php-fpm@.service")" ] || return 0
	done <<< "$out"
	return 1
}

# docker_vhost_dotfiles_open: an apache vhost of a customer who is not suspended, rendered from the docker template
# without the dot path exemption, so ProxyPass hands a .env to the container before hestia-dotfiles.conf sees it. Found
# by content in the homes; a suspended customer takes it when h-unsuspend-user renders anew.
upd_cond_docker_vhost_dotfiles_open() {
	[ -n "$(_upd_docker_vhosts_open)" ]
}

_upd_docker_vhosts_open() { # the customers, one per line
	local f u
	for f in "$HOMEDIR"/*/conf/web/*/apache2.conf "$HOMEDIR"/*/conf/web/*/apache2.ssl.conf; do
		[ -e "$f" ] || continue
		grep -q 'Docker Proxy Domain Template' "$f" || continue
		grep -qF 'ProxyPassMatch "/\.(?!well-known/)" "!"' "$f" && continue
		u=${f#"$HOMEDIR"/}
		u=${u%%/*}
		[ -f "$CONF_DIR/users/$u/user.conf" ] || continue
		grep -q "^SUSPENDED='yes'" "$CONF_DIR/users/$u/user.conf" || echo "$u"
	done | sort -u
}

# suspended_user_open: a suspended account that SSH and SFTP still let in, as the policy for a read-only look did
# before 0.44. The account's own expiry decides; its second accounts were open or closed with it.
upd_cond_suspended_user_open() {
	local f u
	for f in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$f" ] || continue
		grep -qx "SUSPENDED='yes'" "$f" || continue
		u=${f%/user.conf}
		u=${u##*/}
		getent passwd "$u" > /dev/null || continue
		[ "$(getent shadow "$u" | cut -d : -f 8)" = 1 ] || return 0
	done
	return 1
}

# mail_conf_open: a mail domain's conf/mail directory that is not root's 751, holds a file others than root may write,
# an nginx.* or apache2.* root does not own, or another file neither root, exim nor dovecot owns. Found from the
# directories, so a domain without a record counts as well; a home whose name is no account does not, as
# mail_conf_perms_apply leaves it. Not covered: ssl/ (mail_ssl_modes) and a domain directory that is a link.
upd_cond_mail_conf_open() {
	local d u f
	local -a incl=(\( -name 'nginx.*' -o -name 'apache2.*' \)) mine=(-user root)
	for f in "${MAIL_USER:-Debian-exim}" dovecot; do
		id -u "$f" > /dev/null 2>&1 && mine+=(-o -user "$f")
	done
	for d in "$HOMEDIR"/*/conf/mail/*; do
		[ -e "$d" ] || continue
		[ -d "$d" ] && [ ! -L "$d" ] || continue
		u=${d#"$HOMEDIR"/}
		[ -d "$CONF_DIR/users/${u%%/*}" ] || continue
		[ "$(stat -c '%U:%G %a' "$d")" = 'root:mail 751' ] || return 0
		[ -z "$(find "$d" -mindepth 1 -maxdepth 1 \( -type f -perm /022 -o "${incl[@]}" ! -user root \
			-o -type f ! "${incl[@]}" ! \( "${mine[@]}" \) \) -print -quit)" ] || return 0
	done
	return 1
}

# _upd_suspend_vhosts_behind: the customers, one per line, with a suspended or offline web domain whose rendered vhost
# lacks the 503's Retry-After. A suspended customer is left out: their rebuild exits early, unsuspending renders anew.
_upd_suspend_vhosts_behind() {
	local f u d v
	for f in "$CONF_DIR"/users/*/web.conf; do
		[ -e "$f" ] || continue
		grep -qx "SUSPENDED='yes'" "${f%/web.conf}/user.conf" 2> /dev/null && continue
		u=${f%/web.conf}
		u=${u##*/}
		while IFS= read -r d; do
			for v in "$HOMEDIR/$u/conf/web/$d"/nginx.conf "$HOMEDIR/$u/conf/web/$d"/apache2.conf; do
				[ -e "$v" ] || continue
				grep -q 'Retry-After' "$v" && continue
				echo "$u"
				continue 3
			done
		done < <(grep -E "(SUSPENDED|OFFLINE)='yes'" "$f" | sed -n "s/^DOMAIN='\([^']*\)'.*/\1/p")
	done
}

# _upd_relay_pins_missing: "USER DOMAIN" of each mail domain with a relay and neither pin, found from the records. Not
# covered: a domain whose conf/mail directory is missing or a link, which mail_relay_pin_apply could not write either.
_upd_relay_pins_missing() {
	local f u d dir
	for f in "$CONF_DIR"/users/*/mail.conf; do
		[ -e "$f" ] || continue
		u=${f%/mail.conf}
		u=${u##*/}
		while IFS= read -r d; do
			dir="$HOMEDIR/$u/conf/mail/$d"
			[ -d "$dir" ] && [ ! -L "$dir" ] || continue
			[ -e "$dir/ip" ] || [ -e "$dir/ipv6" ] || echo "$u $d"
		done < <(grep "U_SMTP_RELAY='true'" "$f" | sed -n "s/^DOMAIN='\([^']*\)'.*/\1/p")
	done
}

# mail_relay_pin_missing: a mail domain with a relay and no pin, which its relay exceptions and derived DNS records need.
upd_cond_mail_relay_pin_missing() {
	[ -n "$(_upd_relay_pins_missing)" ]
}

# suspend_vhost_behind: a suspended or offline web domain still answering as before 0.45, 200 for a suspension and
# a 503 without Retry-After. Not covered: the HTTPS vhost alone, which the rebuild renders together with the other.
upd_cond_suspend_vhost_behind() {
	[ -n "$(_upd_suspend_vhosts_behind)" ]
}

# fpm_per_customer_behind: a domain or file manager pool of a customer still in a version master's pool.d, an installed
# version without the customer master unit, or a customer's pool dir whose master is not enabled. Pools are found from
# the records, so an operator's own pool in pool.d stays where it is and keeps none of this true. Not covered: a master
# that is enabled but fails to start (the smoke names it).
upd_cond_fpm_per_customer_behind() {
	local out v f u dom
	out=$("$UPDATE_ROOT/bin/h-list-sys-php" plain 2> /dev/null) || {
		echo "update: fpm_per_customer_behind could not ask h-list-sys-php" >&2
		return 2
	}
	while read -r v; do
		[ -n "$v" ] || continue
		[ -f "/etc/systemd/system/hestia-php$v-fpm@.service" ] || return 0
	done <<< "$out"
	for f in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$f" ] || continue
		u=${f%/user.conf}
		u=${u##*/}
		compgen -G "/etc/php/*/fpm/pool.d/fm-$u.conf" > /dev/null && return 0
		[ -f "${f%/user.conf}/web.conf" ] || continue
		for dom in $(sed -n "s/^DOMAIN='\([^']*\)'.*/\1/p" "${f%/user.conf}/web.conf"); do
			compgen -G "/etc/php/*/fpm/pool.d/$dom.conf" > /dev/null && return 0
		done
	done
	for f in /etc/php/*/fpm/users/*/; do
		[ -e "$f" ] || continue
		compgen -G "$f*.conf" > /dev/null || continue
		u=${f%/}
		v=${u#/etc/php/}
		systemctl is-enabled --quiet "hestia-php${v%%/*}-fpm@${u##*/}.service" 2> /dev/null || return 0
	done
	return 1
}

# php_ini_missing SOURCE: a customer PHP version whose FPM conf.d lacks an identical copy of the tree file. The versions
# come from h-list-sys-php, as for php_ext_missing.
upd_cond_php_ini_missing() {
	local src="$UPDATE_ROOT/$1" v out
	[ -n "$1" ] && [ -f "$src" ] || {
		echo "update: php_ini_missing needs a tree-relative ini, '$1' is none" >&2
		return 2
	}
	out=$("$UPDATE_ROOT/bin/h-list-sys-php" plain 2> /dev/null) || {
		echo "update: php_ini_missing could not ask h-list-sys-php" >&2
		return 2
	}
	while read -r v; do
		[ -n "$v" ] || continue
		cmp -s "$src" "/etc/php/$v/fpm/conf.d/${1##*/}" || return 0
	done <<< "$out"
	return 1
}

# locale_missing NAME, answered by locale -a: a line in /etc/locale.gen says nothing about the archive.
upd_cond_locale_missing() {
	[ -n "$1" ] || {
		echo "update: locale_missing needs a name" >&2
		return 2
	}
	! locale_present "$1"
}

# command_exists NAME
upd_cond_command_exists() {
	[ -n "$1" ] || {
		echo "update: command_exists needs a name" >&2
		return 2
	}
	command -v "$1" > /dev/null 2>&1
}

# Half-configured counts as not installed, so a dependent action runs again.
upd_cond_package_installed() {
	local st
	[ -n "$1" ] || {
		echo "update: package_installed needs a name" >&2
		return 2
	}
	st=$(dpkg-query -W -f='${db:Status-Abbrev}' "$1" 2> /dev/null) || return 1
	case "$st" in ii*) return 0 ;; *) return 1 ;; esac
}

# Absent target counts as different: that is what the copy action is for.
upd_cond_file_differs() {
	local src="$UPDATE_ROOT/$1"
	[ -n "$1" ] && [ -n "$2" ] || {
		echo "update: file_differs needs a tree-relative source and a target" >&2
		return 2
	}
	[ -f "$src" ] || {
		echo "update: $1 is not a file in this tree" >&2
		return 2
	}
	[ -f "$2" ] || return 0
	! cmp -s "$src" "$2"
}

# A shipped file the operator may edit (every target of h-change-sys-service-config, and the exim
# template the addons set macros in). Copying the tree version over it destroys their work, so a
# change arrives as a patch. Three-way on purpose: rc 0 to do, rc 1 done, rc 2 the context is gone.
# That last one must not read as "done": it is the case where someone edited exactly this block.
upd_cond_file_patch_pending() {
	local pf="$UPDATE_ROOT/$1" tgt="$2"
	[ -n "$1" ] && [ -n "$2" ] || {
		echo "update: file_patch_pending needs a tree-relative patch and a target" >&2
		return 2
	}
	[ -f "$pf" ] || {
		echo "update: $1 is not a file in this tree" >&2
		return 2
	}
	command -v patch > /dev/null 2>&1 || {
		echo "update: patch(1) is missing, so no patch entry can decide anything" >&2
		return 2
	}
	# Not rc 1, and not file_differs' rc 0 either: a patch cannot create the file the way a copy
	# can, so an absent target is a state this cannot decide, not one it can repair or dismiss.
	# An entry for an optional component gates that with its own condition instead.
	[ -f "$tgt" ] || {
		echo "update: $tgt does not exist, so $1 can neither apply nor be shown to have applied" >&2
		return 2
	}
	# -F0: no fuzz. A hunk that only roughly matches is drift, not a hit.
	patch --dry-run -F0 -s "$tgt" < "$pf" > /dev/null 2>&1 && return 0
	patch --dry-run -F0 -s -R "$tgt" < "$pf" > /dev/null 2>&1 && return 1
	echo "update: neither $1 nor its reverse applies to $tgt - the file changed where the patch touches it" >&2
	return 2
}

# Files that sit one per account and domain, so the path is a pattern; true when one of them carries a bit outside
# the mode. Expanded with compgen, not a for-loop, so a pattern that matches nothing is simply no match.
upd_cond_file_mode_wider() {
	local f m
	[ -n "$1" ] && [[ "$2" =~ ^[0-7]{3,4}$ ]] || {
		echo "update: file_mode_wider needs a path pattern and an octal mode" >&2
		return 2
	}
	while read -r f; do
		[ -n "$f" ] || continue
		m=$(stat -L -c '%a' "$f" 2> /dev/null) || continue
		(((8#$m & ~8#$2) != 0)) && return 0
	done < <(compgen -G "$1")
	return 1
}

# Same pattern rule; true when one of the files belongs to another group. For a writer that left root:root
# behind, which the mode alone does not show.
upd_cond_file_group_differs() {
	local f g
	[ -n "$1" ] && [[ "$2" =~ ^[a-z_][-a-z0-9_]*$ ]] || {
		echo "update: file_group_differs needs a path pattern and a group name" >&2
		return 2
	}
	while read -r f; do
		[ -n "$f" ] || continue
		g=$(stat -L -c '%G' "$f" 2> /dev/null) || continue
		[ "$g" != "$2" ] && return 0
	done < <(compgen -G "$1")
	return 1
}

# Same pattern rule; true when one of the files belongs to another owner, which the group alone does not show.
upd_cond_file_owner_differs() {
	local f o
	# Upper case allowed: Debian-exim is a real owner.
	[ -n "$1" ] && [[ "$2" =~ ^[A-Za-z_][-A-Za-z0-9_]*$ ]] || {
		echo "update: file_owner_differs needs a path pattern and a user name" >&2
		return 2
	}
	while read -r f; do
		[ -n "$f" ] || continue
		o=$(stat -L -c '%U' "$f" 2> /dev/null) || continue
		[ "$o" != "$2" ] && return 0
	done < <(compgen -G "$1")
	return 1
}

# For a file the box generates: no tree source to compare against, so the marker is what the OLD
# version wrote. That is what makes this false once the file has been rewritten. The path may be a
# pattern, for a file that sits once per PHP version; true when one of the matches carries the marker.
upd_cond_file_contains() {
	local f
	[ -n "$1" ] && [ -n "$2" ] || {
		echo "update: file_contains needs a path and a value" >&2
		return 2
	}
	while read -r f; do
		[ -f "$f" ] || continue
		[ -r "$f" ] || {
			echo "update: $f exists but cannot be read, so file_contains cannot decide" >&2
			return 2
		}
		grep -qF -- "$2" "$f" && return 0
	done < <(compgen -G "$1")
	return 1
}

# The complement of file_contains, for an entry that has to ADD a marker rather than replace one.
# A missing file reads as false, as it does there: no content, nothing to be asked about.
upd_cond_file_lacks() {
	[ -n "$1" ] && [ -n "$2" ] || {
		echo "update: file_lacks needs a path and a value" >&2
		return 2
	}
	[ -f "$1" ] || return 1
	[ -r "$1" ] || {
		echo "update: $1 exists but cannot be read, so file_lacks cannot decide" >&2
		return 2
	}
	grep -qF -- "$2" "$1" && return 1
	return 0
}

# Absent marker is false: not installed here, and an update installs nothing. An empty pin is the
# tree being wrong, never a box fact, so it must not read as "nothing to do".
upd_cond_pin_differs() {
	local pin
	[ -n "$1" ] && [ -n "$2" ] || {
		echo "update: pin_differs needs a manifest key and a marker path" >&2
		return 2
	}
	pin=$(manifest_get ".software_versions.$1")
	[ -n "$pin" ] && [ "$pin" != null ] || {
		echo "update: share/manifest.json carries no software_versions.$1" >&2
		return 2
	}
	[ -f "$2" ] || return 1
	[ "$(cat "$2" 2> /dev/null)" != "$pin" ]
}

# Versions from h-list-sys-php, not from /etc/php, which also holds versions no customer runs. A
# comma list because the action repairs a set, and a lister that cannot answer is rc 2, not a zero.
upd_cond_php_ext_missing() {
	local v e out rc exts=()
	[ -n "$1" ] || {
		echo "update: php_ext_missing needs one extension name or a comma list" >&2
		return 2
	}
	IFS=, read -ra exts <<< "$1"
	out=$("$UPDATE_ROOT/bin/h-list-sys-php" plain 2> /dev/null)
	rc=$?
	[ "$rc" -eq 0 ] || {
		echo "update: php_ext_missing could not ask h-list-sys-php (rc $rc)" >&2
		return 2
	}
	while read -r v; do
		[ -n "$v" ] || continue
		for e in "${exts[@]}"; do
			[ -n "$e" ] || continue
			upd_cond_package_installed "php$v-$e" || return 0
		done
	done <<< "$out"
	return 1
}

# True when a file in the directory still carries a registry-secret with a real value. The mask and an
# empty value do not count, so a store the masking emitter filled reads as clean and the entry stops
# firing on a box that has nothing to purge. Key names come from the registry, never a list here; an
# unreadable registry is rc 2, because "found no secret" must not stand in for "could not look".
upd_cond_dir_has_secret_value() {
	local k keys
	[ -n "$1" ] || {
		echo "update: dir_has_secret_value needs a path" >&2
		return 2
	}
	keys=$(sysreg_secret_keys) || {
		echo "update: dir_has_secret_value cannot read the key registry" >&2
		return 2
	}
	[ -n "$keys" ] || {
		echo "update: the registry marks no key secret - dir_has_secret_value has nothing to look for" >&2
		return 2
	}
	[ -d "$1" ] || return 1
	while read -r k; do
		[ -n "$k" ] || continue
		# A quoted value holding at least one character that is neither a quote nor an asterisk:
		# that rules out both the mask and the empty string in one expression.
		grep -rqE "$k\|s:[0-9]+:\"[^\"]*[^*\"][^\"]*\"" "$1" 2> /dev/null && return 0
	done <<< "$keys"
	return 1
}

#----------------------------------------------------------#
# Actions #
#----------------------------------------------------------#
# rc 0 done or already so, rc 1 could not. Validated once by upd_action; a failure stops.
# Already right means do not write: a needless rewrite restarts a service and moves an mtime a guard reads.
# Abort-safe: temp beside the target then rename; `dpkg --configure -a` first.

# Can this be taken back by putting files back. "no" is where rollback becomes "restore the tarball".
upd_action_reversible() {
	case "$1" in
		key_set | key_clear | token_add | token_remove | file_copy | package_install) echo yes ;;
		# dir_clear sits with path_delete: both make a path cease to exist.
		path_delete | dir_clear | package_remove | service_restart | function_call) echo no ;;
		*) return 1 ;;
	esac
}

# The line between a vocabulary and arbitrary code. deploy_hestia_sudoers is deliberately absent (#948): its target
# is not a copy of a tree file, so no condition could go false after it. The smoke reports its drift and names the
# command instead. login_defs_guard is here for an entry whose file_lacks names a line it writes.
UPDATE_CALLABLE=(proc_hardening_apply customer_php_limit_apply panel_session_cleanup_apply tachyon_pin_apply
	system_repair_cron_write php_modules_apply ioncube_pin_apply language_fallback_apply panel_locale_apply
	filemanager_refresh_apply ptr_check_cron_apply crowdsec_whitelist_apply sieve_reject_off_apply pgsql_hba_local_password
	quota_dracut_apply templates_etc_apply login_defs_guard docker_companion_map_apply
	exim_authresults_apply mysql_grants_escape_apply filemanager_route_apply
	nginx_early_data_off_apply exim_null_sender_domain_apply dovecot_mail_compress_apply
	php_meta_off_apply backup_export_protect_apply opcache_isolation_apply web_isolation_apply fpm_per_customer_apply
	apache_cgi_off_apply apache_nocgi_apply apache_dotfiles_apply docker_vhost_dotfiles_apply exim_local_delivery_off_apply
	sieve_lda_conf_apply light_green_theme_off_apply
	panel_logo_csp_apply pma_accent_apply customer_fpm_unit_apply suspended_user_lock_apply mail_conf_perms_apply
	exim_local_submission_apply suspend_vhost_apply nginx_limits_apply firewall_render_apply
	exim_relay_source_apply mail_relay_pin_apply exim_sieve_forward_direct_apply)

upd_act_key_set() {
	[ "$(upd_key_value "$1")" = "$2" ] && return 0
	change_sys_value "$1" "$2"
}

upd_act_key_clear() {
	[ -z "$(upd_key_value "$1")" ] && return 0
	clear_sys_value "$1"
}

upd_act_token_add() {
	upd_cond_key_has_token "$1" "$2" && return 0
	"$(sysreg_token_fn "$1")" "$1" add "$2" > /dev/null
}

upd_act_token_remove() {
	upd_cond_key_has_token "$1" "$2" || return 0
	"$(sysreg_token_fn "$1")" "$1" remove "$2" > /dev/null
}

# Mode and owner before the rename, never briefly world-readable.
upd_act_file_copy() {
	local src="$UPDATE_ROOT/$1" dst="$2" mode="${3:-}" tmp prev
	cmp -s "$src" "$dst" 2> /dev/null && return 0
	# SIGKILL skips the trap; five minutes separates a dead run's temp from a live writer's.
	find -H "$(dirname "$dst")" -maxdepth 1 -name "$(basename "$dst").??????" -mmin +5 -delete 2> /dev/null
	tmp=$(mktemp "$dst.XXXXXX") || return 1
	prev=$(trap -p EXIT)
	# shellcheck disable=SC2064 # expand now: tmp is local and gone when the trap fires
	trap "rm -f '$tmp'" EXIT
	if cat "$src" > "$tmp" \
		&& { [ -z "$mode" ] || chmod "$mode" "$tmp"; } \
		&& { [ -n "$mode" ] || ! [ -f "$dst" ] || chmod --reference="$dst" "$tmp"; } \
		&& { ! [ -f "$dst" ] || chown --reference="$dst" "$tmp"; } \
		&& mv -f "$tmp" "$dst"; then
		eval "${prev:-trap - EXIT}"
		return 0
	fi
	rm -f "$tmp"
	eval "${prev:-trap - EXIT}"
	return 1
}

upd_act_path_delete() {
	[ -e "$1" ] || [ -L "$1" ] || return 0
	rm -rf -- "$1"
}

# The directory stays with its owner and mode: deleting it locks the panel out, nobody recreates it.
# The rc reads the result, not find's opinion of a file that vanished under it.
upd_act_dir_clear() {
	[ -d "$1" ] || return 0
	find "$1" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} + 2> /dev/null
	[ -z "$(find "$1" -mindepth 1 -maxdepth 1 -print -quit 2> /dev/null)" ]
}

# File found, not listed: a second list goes stale.
upd_act_function_call() {
	local fn="$1" src
	if ! declare -F "$fn" > /dev/null 2>&1; then
		# Newest first: a file a release dropped stays on the box (the overlay never deletes) and may define it too.
		src=$(grep -lE "^${fn}\(\) \{" "$UPDATE_ROOT"/include/*.sh 2> /dev/null | xargs -r ls -t 2> /dev/null | head -1)
		[ -n "$src" ] || return 1
		# shellcheck disable=SC1090 # the file is the one that defines the allow-listed name
		source "$src" || return 1
		declare -F "$fn" > /dev/null 2>&1 || return 1
	fi
	"$fn"
}

# A halfway-killed apt makes the next one refuse, for a reason two runs old.
upd_act_package_install() {
	upd_cond_package_installed "$1" && return 0
	dpkg --configure -a > /dev/null 2>&1
	DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::="--force-confold" install "$1" > /dev/null 2>&1
}

upd_act_package_remove() {
	upd_cond_package_installed "$1" || return 0
	dpkg --configure -a > /dev/null 2>&1
	DEBIAN_FRONTEND=noninteractive apt-get -y purge "$1" > /dev/null 2>&1
}

upd_act_service_restart() {
	systemctl restart "$1" > /dev/null 2>&1
}

#----------------------------------------------------------#
# Dispatcher #
#----------------------------------------------------------#
# Unknown type is an error, never a skip: a skip is indistinguishable from a false condition.

# rc 0 true, rc 1 false, rc 2 the entry is wrong.
upd_condition() {
	local t="$1"
	shift
	case "$t" in
		key_missing)
			echo "update: there is no condition 'key_missing' - absent and empty are one state, use key_empty" >&2
			return 2
			;;
		key_empty | key_is | key_has_token | path_exists | path_absent | command_exists | package_installed | file_differs)
			"upd_cond_$t" "$@"
			;;
		# A second arm, not a wrapped first one: check_update_dispatcher reads an arm as ONE line ending
		# in ")", so a continuation drops every name before it out of the set it compares.
		file_contains | file_lacks | pin_differs | php_ext_missing | dir_has_secret_value | file_patch_pending | file_mode_wider)
			"upd_cond_$t" "$@"
			;;
		language_unlisted | locale_missing | file_group_differs | file_owner_differs | path_not_link)
			"upd_cond_$t" "$@"
			;;
		docker_map_drift | mysql_wildcard_grants | backup_export_adopted | web_isolation_behind | php_ini_missing)
			"upd_cond_$t" "$@"
			;;
		fpm_per_customer_behind | apache_cgi_present | customer_fpm_unit_behind | suspended_user_open)
			"upd_cond_$t" "$@"
			;;
		docker_vhost_dotfiles_open | mail_conf_open | suspend_vhost_behind | mail_relay_pin_missing)
			"upd_cond_$t" "$@"
			;;
		*)
			echo "update: unknown condition type '$t'" >&2
			return 2
			;;
	esac
}

# rc 0 done, rc 1 action failed, rc 2 the entry is wrong.
upd_action() {
	local t="$1"
	upd_action_check "$@" || return 2
	shift
	"upd_act_$t" "$@"
}

# Absolute, not only slashes, ".." as a component: a glob let "/..", "//" and relative paths through.
# "/etc/foo..bar" stays allowed. One home, because every deleting action needs the same rule.
_upd_abs_path_ok() {
	local t="$1" _p="$2"
	case "$_p" in /*) ;; *)
		echo "update: $t needs an absolute path, got '$_p'" >&2
		return 1
		;;
	esac
	while [ "${_p%/}" != "$_p" ]; do _p="${_p%/}"; done
	[ -n "$_p" ] || {
		echo "update: $t refuses '$2' - that is the root" >&2
		return 1
	}
	case "/${_p#/}/" in */../*)
		echo "update: $t refuses '$2' - '..' as a path component" >&2
		return 1
		;;
	esac
}

# The one place an entry is validated, and the only one that may run without writing: the derivation
# checks a manifest it must not execute. rc 0 sound, rc 2 the entry is wrong.
upd_action_check() {
	local t="$1" fn
	shift
	case "$t" in
		key_set)
			[ $# -eq 2 ] || {
				echo "update: key_set needs a key and a value" >&2
				return 2
			}
			upd_key_known "$1" || return 2
			# System keys only: the daily repair overwrites an operator key overnight.
			[ "$(sysreg_class "$1")" = system ] || {
				echo "update: $1 is an operator key - an update may not set it (the daily repair owns it)" >&2
				return 2
			}
			sysreg_value_ok "$1" "$2" || {
				echo "update: '$2' is not a value $1 may carry" >&2
				return 2
			}
			;;
		key_clear)
			[ $# -eq 1 ] || {
				echo "update: key_clear needs a key" >&2
				return 2
			}
			upd_key_known "$1" || return 2
			[ "$(sysreg_class "$1")" = system ] || {
				echo "update: $1 is an operator key - an update may not clear it" >&2
				return 2
			}
			;;
		token_add | token_remove)
			[ $# -eq 2 ] || {
				echo "update: $t needs a key and a token" >&2
				return 2
			}
			upd_key_known "$1" || return 2
			[ "$(sysreg_tokens "$1")" = yes ] || {
				echo "update: $1 is not a token list" >&2
				return 2
			}
			;;
		file_copy)
			[ $# -ge 2 ] && [ -n "$1" ] && [ -n "$2" ] || {
				echo "update: file_copy needs a tree-relative source and a target" >&2
				return 2
			}
			[ -f "$UPDATE_ROOT/$1" ] || {
				echo "update: $1 is not a file in this tree" >&2
				return 2
			}
			;;
		path_delete | dir_clear)
			_upd_abs_path_ok "$t" "${1:-}" || return 2
			;;
		function_call)
			# One name, no arguments: every callable takes none, and a path that looks like it
			# could pass some is worse than one that says it cannot.
			[ $# -eq 1 ] && [ -n "$1" ] || {
				echo "update: function_call needs a name and nothing else" >&2
				return 2
			}
			for fn in "${UPDATE_CALLABLE[@]}"; do [ "$fn" = "$1" ] && break; done
			[ "$fn" = "$1" ] || {
				echo "update: '$1' is not a function a manifest may call" >&2
				return 2
			}
			;;
		package_install | package_remove | service_restart)
			[ -n "${1:-}" ] || {
				echo "update: $t needs a name" >&2
				return 2
			}
			;;
		*)
			echo "update: unknown action type '$t'" >&2
			return 2
			;;
	esac
}

#----------------------------------------------------------#
# Manifests #
#----------------------------------------------------------#
# An entry carries exactly ONE action, so its reversibility IS its action's. "Erst A, dann B" are two
# entries with `after`; a bundle would drag a reversible part behind the line for its irreversible half.
# An entry may declare itself less reversible than its action, never more: only the upper bound is a lie.
# Identity is version/id. Nothing here writes: the derivation reads the tree and the box.

UPDATE_DIR="$UPDATE_ROOT/share/updates"

# Entries of the last scan, one JSON object per line. Global so scan, check and plan share one read.
UPD_ENTRIES=()

# The tag carries the v, the manifest never does.
upd_version_norm() { printf '%s\n' "${1#v}"; }

# By version, never by string: 0.10 sorts before 0.9 alphabetically.
upd_version_le() {
	local a b
	a=$(upd_version_norm "$1")
	b=$(upd_version_norm "$2")
	[ "$a" = "$b" ] && return 0
	[ "$(printf '%s\n%s\n' "$a" "$b" | LC_ALL=C sort -V | head -1)" = "$a" ]
}

# No directory means no manifests. That is the state until the first release ships one, not an error.
# A name that is not a version is refused, never skipped: sort -V would quietly sort it out of range
# and the file would be missing from every plan without a word.
# The bound is read from update.sh and not repeated here: it travels in the tarball, so the tree
# being derived from is the one whose bound decides, and two literals would drift.
upd_min_version() {
	local b
	b=$(sed -n 's/^UPDATE_MIN_VERSION=//p' "$UPDATE_ROOT/update.sh" 2> /dev/null | head -1 | tr -d "\"'")
	[ -n "$b" ] || return 1
	printf '%s\n' "$b"
}

upd_manifest_files() {
	local target="$1" f v out="" bound
	[ -d "$UPDATE_DIR" ] || return 0
	# Unreadable is an error, never "read everything": without the bound there is no saying what is
	# still in scope, and guessing would be the wrong half of the question either way.
	bound=$(upd_min_version) || {
		echo "update: no UPDATE_MIN_VERSION in $UPDATE_ROOT/update.sh, so the scope cannot be decided" >&2
		return 2
	}
	for f in "$UPDATE_DIR"/*.json; do
		[ -f "$f" ] || continue
		v=$(basename "$f" .json)
		case "$v" in [0-9]*.[0-9]*) ;; *)
			echo "update: $f is not named after a version" >&2
			return 2
			;;
		esac
		# At or below the bound it can never apply, because no box below the bound is accepted. Not
		# read at all, so a copy left on a box by an earlier release cannot reach the plan either:
		# the overlay of an update never deletes, and this discovery is a glob (#1093).
		upd_version_le "$v" "$bound" && continue
		upd_version_le "$v" "$target" && out="$out$v	$f"$'\n'
	done
	printf '%s' "$out" | LC_ALL=C sort -V | cut -f2
}

# JSON fields to the argv each building block takes. One place, so a renamed field is one edit.
# A missing field becomes an empty argument and the block itself names what it wanted.
UPD_ARGS_JQ='
def argv(t):
  if t=="key_empty" or t=="command_exists" or t=="package_installed" or t=="key_clear"
     or t=="package_install" or t=="package_remove" or t=="service_restart"
     or t=="php_ext_missing" or t=="locale_missing" then [.name // ""]
  elif t=="key_is" or t=="key_has_token" or t=="key_set" or t=="token_add" or t=="token_remove"
    then [.name // "", .value // ""]
  elif t=="path_exists" or t=="path_absent" or t=="path_not_link" or t=="path_delete" or t=="dir_clear"
    or t=="dir_has_secret_value" then [.path // ""]
  elif t=="file_contains" or t=="file_lacks" or t=="file_mode_wider" or t=="file_group_differs"
    or t=="file_owner_differs" then [.path // "", .value // ""]
  elif t=="pin_differs" then [.name // "", .path // ""]
  elif t=="php_ini_missing" then [.source // ""]
  elif t=="file_differs" or t=="file_patch_pending"
    then [.source // "", .target // ""]
  elif t=="file_copy" then [.source // "", .target // ""] + (if has("mode") then [.mode] else [] end)
  elif t=="function_call" then [.function // ""]
  else [] end;
argv(.type // "")[]
'

# Evaluating a condition is read-only, and every rc 2 in one comes from the tree (unknown key, value
# outside the vocabulary), never from the box. So this one call serves the CI tree check and the derivation.
# The argv a building block takes, one per line. $2 is a jq selector from our own code, never data.
upd_argv() { jq -r "$2 | $UPD_ARGS_JQ" <<< "$1"; }

upd_entry_check() {
	local entry="$1" ident="$2" msg rc t n i _argv=()
	ident="${ident:-<unnamed>}"
	[ "$(jq -r '.action | type' <<< "$entry")" = object ] || {
		echo "update: $ident: action must be one object with a type" >&2
		return 2
	}
	t=$(jq -r '.action.type // ""' <<< "$entry")
	mapfile -t _argv < <(upd_argv "$entry" .action)
	msg=$(upd_action_check "$t" "${_argv[@]}" 2>&1)
	rc=$?
	[ "$rc" -eq 0 ] || {
		echo "update: $ident: ${msg#update: }" >&2
		return 2
	}
	case "$(jq -r '.reversible | type' <<< "$entry")" in
		boolean) ;;
		*)
			echo "update: $ident: reversible must be true or false" >&2
			return 2
			;;
	esac
	# The upper bound. Claiming less than the action can do is an author's choice, claiming more is a lie.
	if [ "$(jq -r '.reversible' <<< "$entry")" = true ] && [ "$(upd_action_reversible "$t")" != yes ]; then
		echo "update: $ident: reversible is true, but $t can never be taken back by putting files back" >&2
		return 2
	fi
	# Shape before length: jq's length answers for a string and a number too, so a misspelled entry
	# would pass here and die at the first index with a raw jq message instead of a sentence.
	[ "$(jq -r '.conditions | type' <<< "$entry")" = array ] || {
		echo "update: $ident: conditions must be a list" >&2
		return 2
	}
	n=$(jq -r '.conditions | length' <<< "$entry")
	[ "$n" -gt 0 ] || {
		echo "update: $ident: needs at least one condition, so a second run can see it is done" >&2
		return 2
	}
	# Stops at the first false one, as upd_entry_applies does: a gate (key_is MAIL_SYSTEM) is what keeps a
	# patch condition off a box where the file is not ours, the stock exim template of a nomail box (#1132).
	# Not covered: a condition behind a false gate is checked only on the boxes where the gate holds.
	for ((i = 0; i < n; i++)); do
		t=$(jq -r ".conditions[$i].type // \"\"" <<< "$entry")
		mapfile -t _argv < <(upd_argv "$entry" ".conditions[$i]")
		msg=$(upd_condition "$t" "${_argv[@]}" 2>&1)
		rc=$?
		[ "$rc" -eq 2 ] && {
			echo "update: $ident: ${msg#update: }" >&2
			return 2
		}
		[ "$rc" -eq 1 ] && break
	done
	return 0
}

# Reads every manifest up to the target into UPD_ENTRIES. A half-read set is not a plan, so a wrong
# file aborts instead of being skipped.
upd_scan() {
	local target="$1" f v dup files
	UPD_ENTRIES=()
	files=$(upd_manifest_files "$target") || return 2
	while read -r f; do
		[ -n "$f" ] || continue
		v=$(basename "$f" .json)
		jq -e . "$f" > /dev/null 2>&1 || {
			echo "update: $f is not valid JSON" >&2
			return 2
		}
		[ "$(jq -r '.version // ""' "$f")" = "$v" ] || {
			echo "update: $f and its version field '$(jq -r '.version // ""' "$f")' must agree" >&2
			return 2
		}
		jq -e '.entries | type == "array"' "$f" > /dev/null 2>&1 || {
			echo "update: $f has no 'entries' array" >&2
			return 2
		}
		jq -e 'all(.entries[]; (.id? // "") | test("^[A-Za-z0-9][A-Za-z0-9._-]*$"))' "$f" > /dev/null 2>&1 || {
			echo "update: $f has an entry without a usable id (letters, digits, . _ -)" >&2
			return 2
		}
		dup=$(jq -r '.entries[].id' "$f" | LC_ALL=C sort | uniq -d | tr '\n' ' ')
		dup="${dup% }"
		[ -z "$dup" ] || {
			echo "update: $f uses an id twice: $dup" >&2
			return 2
		}
		mapfile -t -O "${#UPD_ENTRIES[@]}" UPD_ENTRIES \
			< <(jq -c --arg v "$v" '.entries[] | . + {version: $v, identity: ($v + "/" + .id)}' "$f")
	done <<< "$files"
	return 0
}

# Every entry once, then the graph. Identities are global, so an id may repeat across files only by a
# rewrite the author cannot make: an entry never moves between files.
upd_check_entries() {
	local e ident dep bad known=" " rc=0
	# No duplicate check here: the identity carries the version, which is the file name, and a
	# directory holds a name once. Inside a file upd_scan already refuses a repeated id.
	for e in "${UPD_ENTRIES[@]}"; do known="$known$(jq -r '.identity' <<< "$e") "; done
	for e in "${UPD_ENTRIES[@]}"; do
		ident=$(jq -r '.identity' <<< "$e")
		upd_entry_check "$e" "$ident" || rc=2
		dep=$(jq -r '.after // ""' <<< "$e")
		[ -n "$dep" ] || continue
		case "$known" in *" $dep "*) ;; *)
			echo "update: $ident: 'after' points at $dep, which no manifest defines" >&2
			rc=2
			continue
			;;
		esac
		# A reversible entry behind an irreversible one would sit after the line and lose its rollback.
		if [ "$(jq -r '.reversible' <<< "$e")" = true ] \
			&& [ "$(upd_entry_field "$dep" .reversible)" != true ]; then
			echo "update: $ident: is reversible but waits for $dep, which is not" >&2
			rc=2
		fi
	done
	[ "$rc" -eq 0 ] || return 2
	bad=$(upd_cycle_find)
	[ -z "$bad" ] || {
		echo "update: 'after' runs in a circle: $bad" >&2
		return 2
	}
	return 0
}

upd_entry_field() {
	local e
	for e in "${UPD_ENTRIES[@]}"; do
		[ "$(jq -r '.identity' <<< "$e")" = "$1" ] && jq -r "$2" <<< "$e" && return 0
	done
	return 1
}

# Peel off what has no unmet dependency; whatever is left is in a circle or waits on one.
upd_cycle_find() {
	local e ident dep left=() next=() done_=" " moved=1
	for e in "${UPD_ENTRIES[@]}"; do left+=("$(jq -r '.identity + "\t" + (.after // "")' <<< "$e")"); done
	while [ "$moved" -eq 1 ] && [ "${#left[@]}" -gt 0 ]; do
		moved=0
		next=()
		for e in "${left[@]}"; do
			ident="${e%%$'\t'*}"
			dep="${e#*$'\t'}"
			if [ -z "$dep" ] || [[ "$done_" == *" $dep "* ]]; then
				done_="$done_$ident "
				moved=1
			else
				next+=("$e")
			fi
		done
		left=("${next[@]}")
	done
	local out=""
	for e in "${left[@]}"; do out="$out${e%%$'\t'*} "; done
	printf '%s\n' "${out% }"
}

# True only when every condition holds. A false condition is the normal case: it says already done.
upd_entry_applies() {
	local entry="$1" n i t _argv=()
	n=$(jq -r '.conditions | length' <<< "$entry")
	for ((i = 0; i < n; i++)); do
		t=$(jq -r ".conditions[$i].type // \"\"" <<< "$entry")
		mapfile -t _argv < <(upd_argv "$entry" ".conditions[$i]")
		upd_condition "$t" "${_argv[@]}" > /dev/null 2>&1 || return 1
	done
	return 0
}

# Reversible first so the line falls as late as it can, then dependencies, then version, then id.
# A dependency outside this run counts as met: it either ran in an earlier update, or its condition
# says it is unnecessary. The list is derived once, before the run, so an entry whose condition only
# becomes true through another entry is not in it at all; that is an authoring error, see the README.
upd_order() {
	local pending=("$@") next=() open="" done_=" " pick e ident dep cand
	while [ "${#pending[@]}" -gt 0 ]; do
		open=" "
		for e in "${pending[@]}"; do open="$open$(jq -r '.identity' <<< "$e") "; done
		cand=""
		for e in "${pending[@]}"; do
			dep=$(jq -r '.after // ""' <<< "$e")
			# Still waiting only if the entry it waits for is in this run and has not been picked yet.
			[ -n "$dep" ] && [[ "$done_" != *" $dep "* ]] && [[ "$open" == *" $dep "* ]] && continue
			cand="$cand$(jq -r '(if .reversible then "0" else "1" end) + "\t" + .version + "\t" + .id' <<< "$e")"$'\n'
		done
		[ -n "$cand" ] || {
			echo "update: 'after' cannot be satisfied for the remaining entries:${open% }" >&2
			return 2
		}
		pick=$(printf '%s' "$cand" | LC_ALL=C sort -t$'\t' -k1,1 -k2,2V -k3,3 | head -1 | cut -f2,3 | tr '\t' '/')
		next=()
		for e in "${pending[@]}"; do
			ident=$(jq -r '.identity' <<< "$e")
			if [ "$ident" = "$pick" ]; then
				printf '%s\n' "$e"
				done_="$done_$ident "
			else
				next+=("$e")
			fi
		done
		pending=("${next[@]}")
	done
	return 0
}

# The derivation: reads the tree, evaluates against the box, writes nothing.
upd_plan() {
	local target="$1" from e sel=() ordered
	from=$(upd_version_norm "$(upd_key_value VERSION)")
	target=$(upd_version_norm "$target")
	upd_scan "$target" || return 2
	upd_check_entries || return 2
	for e in "${UPD_ENTRIES[@]}"; do
		upd_entry_applies "$e" && sel+=("$e")
	done
	if [ "${#sel[@]}" -eq 0 ]; then
		ordered=""
	else
		ordered=$(upd_order "${sel[@]}") || return 2
	fi
	printf '%s' "${ordered:+$ordered$'\n'}" | jq -s --arg von "$from" --arg bis "$target" '{
		version_from: $von,
		version_to: $bis,
		count: length,
		irreversible: [.[] | select(.reversible != true) | .identity],
		entries: .
	}'
}

# Structure of every manifest in the tree, whatever the box carries. rc 0 sound, rc 2 something is wrong.
upd_manifest_check() {
	upd_scan "$UPD_VERSION_MAX" || return 2
	upd_check_entries || return 2
	printf '%s\n' "${#UPD_ENTRIES[@]}"
	return 0
}

# templates_etc_apply: the template tree under $HESTIA/templates and the both-model proxy templates in share/web/nginx
# move to /etc/hestia/templates (#1411). A file as a release since the lower bound shipped it is dropped: the seed
# brings the current copy, default and panel stay shipped. Anything else is the operator's and moves as it is, an
# edited default or panel as an override; what has no place any more (docker, apache) goes to unplaced/. On a failure
# the old tree stays, so the entry stays open and runs again with the next update.
templates_etc_apply() {
	local known="$HESTIA/share/updates/patches/0.37/templates-shipped.sha256" f rel to
	if [ ! -f "$known" ] || ! mkdir -p "$TPL_OWN"; then
		echo "Warning: templates not moved to $TPL_OWN: $known or the directory is missing" >&2
		return 0
	fi
	while IFS= read -r f; do
		[ -n "$f" ] || continue
		rel=${f#"$HESTIA"/}
		grep -qxF "$(sha256sum < "$f" | cut -d ' ' -f 1)  $rel" "$known" && continue
		# Generated per PHP version before the version became a field of its own: nothing to keep.
		[[ "$rel" == templates/php/PHP-* ]] && continue
		case $rel in
			templates/nginx/* | templates/php/* | templates/email/*) to=${rel#templates/} ;;
			share/web/nginx/*) to=proxy/${rel#share/web/nginx/} ;;
			*) to=unplaced/$rel ;;
		esac
		if ! { mkdir -p "$TPL_OWN/${to%/*}" && cp -pP "$f" "$TPL_OWN/$to"; }; then
			echo "Warning: templates not moved, $rel could not be copied to $TPL_OWN/$to" >&2
			return 0
		fi
		echo "kept as the operator's: $rel -> $TPL_OWN/$to"
	done <<< "$(find "$HESTIA/templates" "$HESTIA/share/web/nginx" "$HESTIA/share/web/apache2" \( -type f -o -type l \) \
		! -path "$HESTIA/share/web/nginx/proxy_ip.tpl" 2> /dev/null | sort)"
	if ! f=$(tpl_seed); then
		echo "Warning: templates not moved, the shipped ones could not all be copied to $TPL_OWN" >&2
		return 0
	fi
	[ -z "$f" ] || sed 's/^/copied: /' <<< "$f"
	find "$HESTIA/share/web/nginx" -mindepth 1 ! -name proxy_ip.tpl -exec rm -rf -- {} + 2> /dev/null
	rm -rf "${HESTIA:?}/templates" "${HESTIA:?}/share/web/apache2"
	return 0
}

# web_isolation_apply: a PHP profile under TPL_OWN that is still as 0.40 shipped it takes the new one; an edited one with
# /tmp in its open_basedir is named and stays as it is. Then every customer's web domains are rendered again, for the
# catch-all worker in the apache vhosts and the pools without /tmp. apache and nginx reload only after their config test.
web_isolation_apply() {
	local known="$HESTIA/share/updates/patches/0.41/php-templates-shipped.sha256" f u failed='' web proxy
	web=$(upd_key_value WEB_SYSTEM)
	proxy=$(upd_key_value PROXY_SYSTEM)
	for f in "$TPL_OWN"/php/*.tpl; do
		[ -e "$f" ] || continue
		if grep -qxF "$(sha256sum < "$f" | cut -d ' ' -f 1)  templates/php/${f##*/}" "$known" 2> /dev/null; then
			cat "$TPL_SHIP/php/${f##*/}" > "$f" || echo "Warning: $f could not take the shipped profile" >&2
		elif grep -qE '^php_admin_value\[open_basedir\] *=(.*:)? */tmp/?(:|$)' "$f"; then
			echo "[ ! ] $f is the operator's and keeps /tmp in open_basedir: remove it there by hand"
		fi
	done
	# The vhost is always the shipped one: operator apache config lives in a domain's includes and in conf.d.
	for f in "$HOMEDIR"/*/conf/web/*/apache2.conf_* "$HOMEDIR"/*/conf/web/*/apache2.ssl.conf_* \
		/etc/apache2/conf.d/*.conf /etc/apache2/conf.d/*.inc; do
		[ -e "$f" ] || continue
		case ${f##*/} in apache2.conf_htaccess | apache2.ssl.conf_htaccess | apache2.conf_letsencrypt | apache2.ssl.conf_letsencrypt) continue ;; esac
		grep -q '^[[:space:]]*ScriptAlias' "$f" \
			&& echo "[ ! ] $f is the operator's and maps a ScriptAlias, which apache now serves as plain text: remove it there"
		[[ $f == "$HOMEDIR"/* ]] && grep -q '^[[:space:]]*Require all granted' "$f" \
			&& echo "[ i ] $f is the operator's and grants again in Require all granted, which overrides a customer's .htaccess Require"
	done
	[ -n "$web" ] || return 0
	while IFS= read -r u; do
		[ -n "$u" ] || continue
		if grep -q "^SUSPENDED='yes'" "$CONF_DIR/users/$u/user.conf" 2> /dev/null; then
			echo "$u is suspended: their web domains take this when h-unsuspend-user renders them anew"
			continue
		fi
		"$BIN/h-rebuild-web-domains" "$u" no > /dev/null 2>&1 || failed="$failed $u"
	done < <("$BIN/h-list-users" list 2> /dev/null)
	[ -z "$failed" ] || echo "Warning: the web rebuild failed for$failed, run h-rebuild-web-domains USER" >&2
	"$BIN/h-restart-web-backend" > /dev/null 2>&1 || echo "Warning: a PHP-FPM master did not restart: journalctl -u 'php*-fpm'" >&2
	if [ "$web" = 'apache2' ]; then
		if apache2ctl -t > /dev/null 2>&1; then
			systemctl reload apache2 > /dev/null 2>&1 || echo "Warning: apache2 did not reload: journalctl -u apache2" >&2
		else
			echo "[ ! ] apache2 rejects the rebuilt vhosts and keeps the old ones loaded: apache2ctl -t" >&2
		fi
	fi
	if [ "$proxy" = 'nginx' ] || [ "$web" = 'nginx' ]; then
		if nginx_test > /dev/null 2>&1; then
			systemctl reload nginx > /dev/null 2>&1 || echo "Warning: nginx did not reload: journalctl -u nginx" >&2
		else
			echo "[ ! ] nginx rejects the rebuilt vhosts and keeps the old ones loaded: nginx -t" >&2
		fi
	fi
	return 0
}

# The modules go off first and apache is tested without them: an operator include that still needs one (Action,
# SuexecUserGroup) gets them back and the packages stay, so apache keeps a config it can start with.
apache_cgi_off_apply() {
	local m p off='' failed=''
	for m in fcgid suexec actions; do
		[ -e "/etc/apache2/mods-enabled/$m.load" ] || continue
		if a2dismod -q -f "$m" > /dev/null 2>&1; then
			off="$off $m"
		else
			failed="$failed $m"
		fi
	done
	if ! apache2ctl -t > /dev/null 2>&1; then
		# shellcheck disable=SC2086  # a list of module names
		[ -z "$off" ] || a2enmod -q $off > /dev/null 2>&1
		echo "[ ! ] apache2 rejects its config without CGI, the modules stay on and the packages installed: apache2ctl -t" >&2
		return 0
	fi
	for p in libapache2-mod-fcgid apache2-suexec-custom; do
		upd_act_package_remove "$p" || failed="$failed $p"
	done
	systemctl reload apache2 > /dev/null 2>&1 || echo "Warning: apache2 did not reload: journalctl -u apache2" >&2
	[ -z "$failed" ] || echo "Warning: still in place:$failed; the next update tries again" >&2
	return 0
}

# A reload, not a restart, and only after the config test. Without a loaded deny the file goes again, so the entry stays
# open: on a config the deny breaks, and on a reload that fails.
apache_conf_d_apply() { # NAME: share/apache2/NAME into /etc/apache2/conf.d
	local t="/etc/apache2/conf.d/$1"
	cp -f "$HESTIA/share/apache2/$1" "$t" || {
		echo "Warning: $t could not be written" >&2
		return 0
	}
	if ! apache2ctl -t > /dev/null 2>&1; then
		rm -f "$t"
		echo "[ ! ] apache2 rejects its config with $t, which stays out: apache2ctl -t" >&2
		return 0
	fi
	if ! systemctl reload apache2 > /dev/null 2>&1; then
		rm -f "$t"
		echo "Warning: apache2 did not reload, $t stays out until the next update: journalctl -u apache2" >&2
	fi
	return 0
}

apache_nocgi_apply() { apache_conf_d_apply hestia-nocgi.conf; }
apache_dotfiles_apply() { apache_conf_d_apply hestia-dotfiles.conf; }

# docker_vhost_dotfiles_apply: the web domains of every customer docker_vhost_dotfiles_open names rendered anew, then
# apache reloaded once it accepts them.
docker_vhost_dotfiles_apply() {
	local u failed=''
	while IFS= read -r u; do
		[ -n "$u" ] || continue
		"$BIN/h-rebuild-web-domains" "$u" no > /dev/null 2>&1 || failed="$failed $u"
	done < <(_upd_docker_vhosts_open)
	[ -z "$failed" ] || echo "Warning: the web rebuild failed for$failed, run h-rebuild-web-domains USER" >&2
	if apache2ctl -t > /dev/null 2>&1; then
		systemctl reload apache2 > /dev/null 2>&1 || echo "Warning: apache2 did not reload: journalctl -u apache2" >&2
	else
		echo "[ ! ] apache2 rejects the rebuilt vhosts and keeps the old ones loaded: apache2ctl -t" >&2
	fi
	return 0
}

# mail_conf_perms_apply: every mail domain directory as h-add-mail-domain leaves it (mail_conf_dir_secure). Found from
# the directories, as mail_conf_open finds them; a user whose name is no account is left alone.
mail_conf_perms_apply() {
	local d u failed=''
	if [ -z "$(declare -F mail_conf_dir_secure)" ] && ! source "$UPDATE_ROOT/include/domain.sh"; then
		echo "Warning: include/domain.sh could not be read, mail domain permissions stay as they are" >&2
		return 0
	fi
	for d in "$HOMEDIR"/*/conf/mail/*; do
		[ -e "$d" ] || continue
		[ -d "$d" ] && [ ! -L "$d" ] || continue
		u=${d#"$HOMEDIR"/}
		u=${u%%/*}
		[ -d "$CONF_DIR/users/$u" ] || continue
		mail_conf_dir_secure "$u" "${d##*/}" || failed="$failed ${d#"$HOMEDIR"/}"
	done
	[ -z "$failed" ] || echo "Warning: permissions not set on$failed" >&2
	return 0
}

# mail_relay_pin_apply: the pins mail_relay_pin_missing names, by the rule the rebuild follows for a domain without one.
# Only once exim runs the transport that keeps a domain's own relay off the pin, or that relay would change its source.
mail_relay_pin_apply() {
	local u d failed=''
	if ! grep -q '^smtp_relay_noauth_smtp:' /var/lib/exim4/config.autogenerated 2> /dev/null; then
		echo "Warning: exim does not run the relay transport yet; run update-exim4.conf, restart exim4, then the update again" >&2
		return 0
	fi
	if [ -z "$(declare -F mail_outgoing_ip_write)" ] && ! source "$UPDATE_ROOT/include/domain.sh"; then
		echo "Warning: include/domain.sh could not be read, the relay domains keep no address" >&2
		return 0
	fi
	# shellcheck source=/usr/local/hestia/include/ip.sh
	declare -F get_user_ips > /dev/null || source "$UPDATE_ROOT/include/ip.sh"
	while read -r u d; do
		(
			user="$u"
			USER_DATA="$CONF_DIR/users/$u"
			mail_outgoing_ip_write "$u" "$d"
		) || failed="$failed $d"
	done < <(_upd_relay_pins_missing)
	[ -z "$failed" ] || echo "Warning: no address written for$failed" >&2
	return 0
}

# suspend_vhost_apply: the customers suspend_vhost_behind names get their web domains rendered anew.
suspend_vhost_apply() {
	local u failed='' web proxy
	web=$(upd_key_value WEB_SYSTEM)
	proxy=$(upd_key_value PROXY_SYSTEM)
	while IFS= read -r u; do
		"$BIN/h-rebuild-web-domains" "$u" no > /dev/null 2>&1 || failed="$failed $u"
	done < <(_upd_suspend_vhosts_behind)
	[ -z "$failed" ] || echo "Warning: the web rebuild failed for$failed, run h-rebuild-web-domains USER" >&2
	if [ "$web" = 'apache2' ]; then
		apache2ctl -t > /dev/null 2>&1 && systemctl reload apache2 > /dev/null 2>&1 \
			|| echo "[ ! ] apache2 did not take the rebuilt vhosts: apache2ctl -t" >&2
	fi
	if [ "$proxy" = 'nginx' ] || [ "$web" = 'nginx' ]; then
		nginx_test > /dev/null 2>&1 && systemctl reload nginx > /dev/null 2>&1 \
			|| echo "[ ! ] nginx did not take the rebuilt vhosts: nginx -t" >&2
	fi
	return 0
}

# suspended_user_lock_apply: every suspended account and its second accounts expired, and locked unless the policy lets
# them look, as h-suspend-user does.
suspended_user_lock_apply() {
	local f n user USER_DATA lock=(--lock)
	[ "$(upd_key_value POLICY_USER_VIEW_SUSPENDED)" = 'yes' ] && lock=()
	for f in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$f" ] || continue
		grep -qx "SUSPENDED='yes'" "$f" || continue
		USER_DATA=${f%/user.conf}
		user=${USER_DATA##*/}
		getent passwd "$user" > /dev/null || continue
		/usr/sbin/usermod "${lock[@]}" --expiredate 1 "$user"
		while IFS= read -r n; do
			/usr/sbin/usermod "${lock[@]}" --expiredate 1 "$n" 2> /dev/null
		done < <(user_second_accounts)
	done
	return 0
}

# customer_fpm_unit_apply: every version's template unit as the tree has it, and every running master of a version whose
# unit changed restarted: a reload keeps the environment of the old start. One failure does not stop the others.
customer_fpm_unit_apply() {
	# shellcheck source=/usr/local/hestia/include/php.sh
	declare -F customer_fpm_sync > /dev/null 2>&1 || source "$HESTIA/include/php.sh"
	local v u changed='' units='' failed=''
	for v in $("$BIN/h-list-sys-php" plain 2> /dev/null); do
		[ -f "/etc/systemd/system/hestia-php$v-fpm@.service" ] || continue
		customer_fpm_unit_write "$v"
		case $? in
			0) changed="$changed $v" ;;
			2) echo "Warning: PHP $v: the customer master unit could not be written, the next update tries again" >&2 ;;
		esac
	done
	[ -n "$changed" ] || return 0
	systemctl daemon-reload
	for v in $changed; do
		for u in $(customer_fpm_users "$v"); do
			systemctl is-active --quiet "$(customer_fpm_unit "$v" "$u")" && units="$units $(customer_fpm_unit "$v" "$u")"
		done
	done
	for u in $units; do
		systemctl restart "$u" > /dev/null 2>&1 || failed="$failed $u"
	done
	[ -z "$failed" ] || echo "Warning: did not come back after the unit change:$failed, journalctl -u <unit>" >&2
	return 0
}

# fpm_per_customer_apply: every customer's pools move from the version master's pool.d to their own master, suspended
# customers' as well (their rebuild would exit early). Every master is tested and enabled first, then the version
# masters let go of the sockets, and all start in one systemctl call: a customer master refuses its whole start over a
# socket still held, and one after the other the last customer would wait for all the others. A pool.d file no record
# names stays and is listed.
fpm_per_customer_apply() {
	# shellcheck source=/usr/local/hestia/include/php.sh
	declare -F customer_fpm_sync > /dev/null 2>&1 || source "$HESTIA/include/php.sh"
	local v f u dom p pv moved_v='' moved_d=' ' owners='' units='' running='' failed='' stray='' held _
	for v in $("$BIN/h-list-sys-php" plain 2> /dev/null); do
		mkdir -p "/etc/php/$v/fpm/users"
		customer_fpm_unit_write "$v"
	done
	systemctl daemon-reload
	for f in "$CONF_DIR"/users/*/user.conf; do
		[ -e "$f" ] || continue
		u=${f%/user.conf}
		u=${u##*/}
		for p in /etc/php/*/fpm/pool.d/fm-"$u".conf; do
			[ -e "$p" ] || continue
			pv=${p#/etc/php/}
			pv=${pv%%/*}
			mkdir -p "/etc/php/$pv/fpm/users/$u" && mv -f "$p" "/etc/php/$pv/fpm/users/$u/" && moved_v="$moved_v $pv" \
				&& moved_d="$moved_d$pv:$u "
		done
		[ -f "${f%/user.conf}/web.conf" ] || continue
		for dom in $(sed -n "s/^DOMAIN='\([^']*\)'.*/\1/p" "${f%/user.conf}/web.conf"); do
			for p in /etc/php/*/fpm/pool.d/"$dom".conf; do
				[ -e "$p" ] || continue
				pv=${p#/etc/php/}
				pv=${pv%%/*}
				mkdir -p "/etc/php/$pv/fpm/users/$u" && mv -f "$p" "/etc/php/$pv/fpm/users/$u/" && moved_v="$moved_v $pv" \
					&& moved_d="$moved_d$pv:$u "
			done
		done
	done
	for f in /etc/php/*/fpm/users/*/; do
		[ -e "$f" ] || continue
		compgen -G "$f*.conf" > /dev/null || continue
		u=${f%/}
		v=${u#/etc/php/}
		v=${v%%/*}
		u=${u##*/}
		owners="$owners $u"
		if systemctl is-active --quiet "$(customer_fpm_unit "$v" "$u")"; then
			# A pool moved into a running master is loaded by its reload once the version master let go.
			[[ $moved_d == *" $v:$u "* ]] && running="$running $v:$u"
			continue
		fi
		if customer_fpm_test "$u" "$v" && systemctl enable --quiet "$(customer_fpm_unit "$v" "$u")" > /dev/null 2>&1; then
			units="$units $(customer_fpm_unit "$v" "$u")"
		else
			failed="$failed $u($v)"
		fi
	done
	for v in $(tr ' ' '\n' <<< "$moved_v" | sort -u); do
		systemctl reload "php$v-fpm" > /dev/null 2>&1 || systemctl restart "php$v-fpm" > /dev/null 2>&1 \
			|| echo "Warning: php$v-fpm did not reload and may still hold customer sockets: journalctl -u php$v-fpm" >&2
	done
	# The reload signals and returns; the version master lets go a moment later.
	for _ in $(seq 1 50); do
		held=''
		for u in $units; do
			v=${u#hestia-php}
			v=${v%%-fpm@*}
			pv=${u##*@}
			held="$held$(customer_fpm_foreign_sockets "$u" "$(customer_fpm_dir "$v" "${pv%.service}")")"
		done
		[ -z "$held" ] && break
		sleep 0.1
	done
	# shellcheck disable=SC2086 # one unit name per word, ours
	[ -z "$units" ] || systemctl start $units > /dev/null 2>&1
	for p in $running; do
		customer_fpm_sync "${p#*:}" "${p%%:*}" || failed="$failed ${p#*:}(${p%%:*})"
	done
	for u in $(tr ' ' '\n' <<< "$owners" | sort -u); do
		customer_fpm_sync_user "$u" '' ensure 2>&1 || failed="$failed $u"
	done
	[ -z "$failed" ] || echo "[ ! ] PHP-FPM of$failed did not come up in its own master: journalctl -u 'hestia-php*-fpm@*'" >&2
	for p in /etc/php/[0-9]*/fpm/pool.d/*.conf; do
		[ -e "$p" ] || continue
		[ "${p##*/}" = 'dummy.conf' ] && continue
		stray="$stray ${p#/etc/php/}"
	done
	[ -z "$stray" ] || echo "[ i ] left in a version master, no record names them:$stray"
	return 0
}
