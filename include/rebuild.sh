#!/bin/bash

#===========================================================================#
#                                                                           #
# Hestia Control Panel - Rebuild Function Library                           #
#                                                                           #
#===========================================================================#

# shellcheck source=/usr/local/hestia/include/identity.sh
[ -f "$HESTIA/include/identity.sh" ] && source "$HESTIA/include/identity.sh"

# The secondary user from its record, after the account so that the account stays first on the uid.
rebuild_user_alias() {
	local name md5 sshd=yes
	name=$(user_alias_value NAME)
	[ -n "$name" ] || return 0
	if [[ "$name" != "${user}_"* ]]; then
		echo "Warning: the record of the secondary user of $user names $name, which is not its own; left out" >&2
		return 0
	fi
	# Before the account: useradd needs the group, and without the block the customer's keys would open it.
	if ! user_alias_sshd_ensure; then
		echo "Warning: the sshd block for secondary users is missing, $name stays locked; run h-add-sys-sftp-jail" >&2
		sshd=no
	fi
	getent passwd "$name" > /dev/null 2>&1 || user_alias_account_add "$name"
	if [ "$(user_alias_account)" != "$name" ]; then
		echo "Warning: the account $name is not on the uid and home of $user; the secondary user is left out" >&2
		return 0
	fi
	md5=$(user_alias_value MD5)
	if [[ "$md5" =~ ^!?[$./A-Za-z0-9]+$ ]]; then
		echo "$name:$md5" | /usr/sbin/chpasswd -e
	else
		echo "Warning: the record of $name carries no usable password hash, the account is locked" >&2
		/usr/sbin/usermod --lock "$name"
	fi
	if [ "$SUSPENDED" = 'yes' ] && [ "$POLICY_USER_VIEW_SUSPENDED" = 'yes' ]; then
		/usr/sbin/usermod --expiredate 1 "$name"
	elif [ "$SUSPENDED" = 'yes' ]; then
		/usr/sbin/usermod --lock --expiredate 1 "$name"
	else
		/usr/sbin/usermod --expiredate '' "$name"
	fi
	usermod -a -G hestia-alias "$name" > /dev/null 2>&1
	if [ "$sshd" = no ]; then
		/usr/sbin/usermod --lock --expiredate 1 "$name"
		return 0
	fi
	add_chroot_jail "$name"
	manage_sshd_allowusers add "$name"
}

# User account rebuild
rebuild_user_conf() {

	sanitize_config_file "user"

	# Get user variables
	source_conf "$USER_DATA/user.conf"

	# Creating user data files
	chmod 770 $USER_DATA
	chmod 660 $USER_DATA/user.conf
	touch $USER_DATA/backup.conf
	chmod 660 $USER_DATA/backup.conf
	touch $USER_DATA/history.log
	chmod 660 $USER_DATA/history.log
	touch $USER_DATA/stats.log
	chmod 660 $USER_DATA/stats.log

	# Update FNAME LNAME to NAME
	if [ -z "$NAME" ]; then
		NAME="$FNAME $LNAME"
		if [ -z $FNAME ]; then NAME=""; fi

		sed -i "s/FNAME='$FNAME'/NAME='$NAME'/g" $USER_DATA/user.conf
		sed -i "/LNAME='$LNAME'/d" $USER_DATA/user.conf
	fi
	# One repair, not a hand list in front of a generic sweep: the defaults live with the sweep,
	# which also covers the package block.
	syshealth_repair_user_config
	# Run template trigger
	if [ -x "$CONF_DIR/packages/$PACKAGE.sh" ]; then
		$CONF_DIR/packages/$PACKAGE.sh "$user" "$CONTACT" "$NAME"
	fi

	# Rebuild user. Every caller is a rebuild or restore path, so the account usually exists and
	# useradd only fails - silently here, but it still writes a failure line to syslog per user.
	# Creating for real (restore onto a fresh host) allocates a free slot in the panel
	# band (#388). The archived uid is deliberately ignored: tar resolves ownership by
	# name on extract, and this runs BEFORE the unpack, so the files land here by
	# themselves. An existing account keeps its uid.
	# From the record, never the caller's environment: SHELL is a registry key that
	# sanitize_config_file unsets.
	shell=$(resolve_login_shell "$(sed -n "s/^SHELL='\(.*\)'$/\1/p" "$USER_DATA/user.conf" | head -n1)")
	if ! id "$user" > /dev/null 2>&1; then
		local user_uid alias_name
		# A secondary user left behind keeps the old uid taken and would come first on the new one.
		alias_name=$(user_alias_value NAME)
		if [[ "$alias_name" == "${user}_"* ]] && [ "$(getent passwd "$alias_name" | cut -d : -f 6)" = "$HOMEDIR/$user" ]; then
			/usr/sbin/userdel -f "$alias_name" > /dev/null 2>&1
		fi
		read -r user_uid _ < <(identity_allocate "$user")
		if [ -z "$user_uid" ]; then
			echo "Error: no free uid slot in the panel band for '$user'"
			return 1
		fi
		getent group "$user" > /dev/null 2>&1 || /usr/sbin/groupadd -g "$user_uid" "$user"
		# No subordinate range, as in h-add-user: handing one out sorts /etc/subuid under the docker companions.
		if ! /usr/sbin/useradd -K "UID_MAX=$IDENTITY_BAND_END" -K SUB_UID_COUNT=0 -K SUB_GID_COUNT=0 "$user" \
			-u "$user_uid" -g "$user_uid" -s "$shell" -c "$CONTACT" -m -d "$HOMEDIR/$user" > /dev/null 2>&1; then
			echo "Error: the account $user could not be created"
			return 1
		fi
	fi

	# Add a general group for normal users created by Hestia
	if [ -z "$(grep "^hestia-users:" /etc/group)" ]; then
		groupadd --system "hestia-users"
	fi

	# Add membership to hestia-users group to non-admin users
	if [ "$user" = "$ROOT_USER" ]; then
		setfacl -m "g:$ROOT_USER:r-x" "$HOMEDIR/$user"
	else
		usermod -a -G "hestia-users" "$user"
		setfacl -m "u:$user:r-x" "$HOMEDIR/$user"
	fi
	setfacl -m "g:hestia-users:---" "$HOMEDIR/$user"

	# Update user shell
	/usr/bin/chsh -s "$shell" "$user" &> /dev/null

	# Keep the user on the SSH AllowUsers allowlist - restore/rebuild bypasses
	# h-add-user, so without this a restored user is missing from an active AllowUsers
	# line and silently locked out of SSH/SFTP after the restore (#412)
	manage_sshd_allowusers add "$user"

	# The record may come from an archive: only a crypt hash is set, anything else locks the account.
	if [[ "$MD5" =~ ^!?[$./A-Za-z0-9]+$ ]]; then
		echo "$user:$MD5" | /usr/sbin/chpasswd -e
	else
		echo "Warning: the record of $user carries no usable password hash, the account is locked" >&2
		/usr/sbin/usermod --lock "$user"
	fi
	# Setting the hash unlocks; a suspended record stays expired as h-suspend-user left it, and locked unless the policy
	# lets it look.
	if [ "$SUSPENDED" = 'yes' ] && [ "$POLICY_USER_VIEW_SUSPENDED" = 'yes' ]; then
		/usr/sbin/usermod --expiredate 1 "$user"
	elif [ "$SUSPENDED" = 'yes' ]; then
		/usr/sbin/usermod --lock --expiredate 1 "$user"
	else
		/usr/sbin/usermod --expiredate '' "$user"
	fi
	rebuild_user_alias

	# conf is immutable, so neither it nor an entry in it can be renamed. It is lifted only when conf, conf/web or
	# conf/mail has to be made or set right, and none is ever taken over; a swap in that window shows as another inode.
	local cdir="$HOMEDIR/$user/conf" cino='' cok=yes cflags='' csub
	local -a csubs=()
	if [ -n "$WEB_SYSTEM" ] && [ "$WEB_SYSTEM" != 'no' ]; then
		csubs+=(web)
	fi
	if [ -n "$MAIL_SYSTEM" ] && [ "$MAIL_SYSTEM" != 'no' ]; then
		csubs+=(mail)
	fi
	if [ -L "$cdir" ] || { [ -e "$cdir" ] && [ "$(stat -c %u "$cdir")" != 0 ]; }; then
		echo "Error: $cdir is a link or not root's, nothing rebuilt" >&2
		return 1
	fi
	read -r cflags _ < <(lsattr -d "$cdir" 2> /dev/null)
	if [[ "$cflags" != *i* ]] || ! (home_cd "$user" conf root); then
		cok=repair
	fi
	for csub in "${csubs[@]}"; do
		[ "$cok" = repair ] || (home_cd "$user" "conf/$csub" root) || cok=repair
	done
	if [ "$cok" = repair ]; then
		cok=yes
		[ ! -e "$cdir" ] || cino=$(stat -c %i "$cdir")
		chattr -i "$cdir" > /dev/null 2>&1
		home_dir_root "$user" conf 755 || cok=no
		[ -n "$cino" ] || cino=$(stat -c %i "$cdir" 2> /dev/null)
		for csub in "${csubs[@]}"; do
			home_dir_root "$user" "conf/$csub" 751 || cok=no
		done
		chattr +i "$cdir" > /dev/null 2>&1
		if [ "$cok" != yes ] || [ -L "$cdir" ] || [ "$(stat -c %u:%i "$cdir" 2> /dev/null)" != "0:$cino" ]; then
			echo "Error: $cdir could not be set up or changed meanwhile, nothing rebuilt" >&2
			return 1
		fi
	fi

	# Create default writeable folders
	mkdir -p \
		$HOMEDIR/$user/.config \
		$HOMEDIR/$user/.cache \
		$HOMEDIR/$user/.local \
		$HOMEDIR/$user/.composer \
		$HOMEDIR/$user/.vscode-server \
		$HOMEDIR/$user/.ssh \
		$HOMEDIR/$user/.npm \
		$HOMEDIR/$user/.wp-cli
	chmod a+x $HOMEDIR/$user
	chown --no-dereference $user:$user \
		$HOMEDIR/$user \
		$HOMEDIR/$user/.config \
		$HOMEDIR/$user/.cache \
		$HOMEDIR/$user/.local \
		$HOMEDIR/$user/.composer \
		$HOMEDIR/$user/.vscode-server \
		$HOMEDIR/$user/.ssh \
		$HOMEDIR/$user/.npm \
		$HOMEDIR/$user/.wp-cli

	# project id BEFORE any restore unpacks: everything created below inherits;
	# for a pre-arming tree this is the one-time migration (#211)
	# shellcheck source=/usr/local/hestia/include/quota.sh
	declare -F quota_project_assign > /dev/null 2>&1 || source "$HESTIA/include/quota.sh"
	quota_project_assign "$user"

	$BIN/h-add-user-sftp-jail "$user"

	# Rebuild the file manager pool + vhost if the user had it enabled (#419). Restore
	# bypasses h-add-user-filemanager, so without this a restored user keeps the flag +
	# panel menu but has no working FM - the same lockout class as AllowUsers above.
	# Guarded on the secret so it is a no-op when the module is not installed here (a
	# later h-add-sys-filemanager reactivates the saved flag).
	if [ "$FILE_MANAGER" = "yes" ] && [ -s /etc/hestia/conf/.filemanager.key ]; then
		$BIN/h-add-user-filemanager "$user" > /dev/null 2>&1 || true
	fi

	# Update disk pipe
	remove_user_queue_jobs "$CONF_DIR/queue/disk.pipe" "$user"
	echo "$BIN/h-update-user-disk $user" >> $CONF_DIR/queue/disk.pipe

	# WEB
	if [ -n "$WEB_SYSTEM" ] && [ "$WEB_SYSTEM" != 'no' ]; then
		mkdir -p $USER_DATA/ssl
		chmod 770 $USER_DATA/ssl
		touch $USER_DATA/web.conf
		chmod 660 $USER_DATA/web.conf
		remove_user_queue_jobs "$CONF_DIR/queue/traffic.pipe" "$user"
		echo "$BIN/h-update-web-domains-traff $user" >> $CONF_DIR/queue/traffic.pipe
		echo "$BIN/h-update-web-domains-disk $user" \
			>> $CONF_DIR/queue/disk.pipe

		if [[ -L "$HOMEDIR/$user/web" ]]; then
			rm $HOMEDIR/$user/web
		fi
		mkdir -p $HOMEDIR/$user/conf/web/$domain
		home_dir_own "$user" web "root:$user" 751 || return 1
		# As h-add-user: only the user's own FPM pools use it, and 771 let every local user through (#1137).
		home_dir_own "$user" tmp "$user:$user" 700 || return 1
		if [ "$create_user" = "yes" ]; then
			$BIN/h-rebuild-web-domains $user $restart
		fi
	fi

	if [ -n "$MAIL_SYSTEM" ] && [ "$MAIL_SYSTEM" != 'no' ]; then
		mkdir -p $USER_DATA/mail
		chmod 770 $USER_DATA/mail
		touch $USER_DATA/mail.conf
		chmod 660 $USER_DATA/mail.conf
		echo "$BIN/h-update-mail-domains-disk $user" \
			>> $CONF_DIR/queue/disk.pipe

		if [[ -L "$HOMEDIR/$user/mail" ]]; then
			rm $HOMEDIR/$user/mail
		fi
		mkdir -p $HOMEDIR/$user/conf/mail/$domain
		home_dir_own "$user" mail root:root 751 || return 1
		if [ "$create_user" = "yes" ]; then
			$BIN/h-rebuild-mail-domains $user
		fi
	fi

	if [ -n "$DB_SYSTEM" ] && [ "$DB_SYSTEM" != 'no' ]; then
		touch $USER_DATA/db.conf
		chmod 660 $USER_DATA/db.conf
		echo "$BIN/h-update-databases-disk $user" >> $CONF_DIR/queue/disk.pipe

		if [ "$create_user" = "yes" ]; then
			$BIN/h-rebuild-databases $user
		fi
	fi

	if [ -n "$CRON_SYSTEM" ] && [ "$CRON_SYSTEM" != 'no' ]; then
		touch $USER_DATA/cron.conf
		chmod 660 $USER_DATA/cron.conf

		if [ "$create_user" = "yes" ]; then
			$BIN/h-rebuild-cron-jobs $user $restart
		fi
	fi
}

# WEB domain rebuild
rebuild_web_domain_conf() {

	# Ensure that global domain folders are available
	if [ ! -d /etc/$WEB_SYSTEM/conf.d/domains ]; then
		mkdir -p /etc/$WEB_SYSTEM/conf.d/domains
	fi
	if [ ! -d /etc/$PROXY_SYSTEM/conf.d/domains ]; then
		mkdir -p /etc/$PROXY_SYSTEM/conf.d/domains
	fi

	syshealth_repair_web_config
	get_domain_values 'web'
	# Before the old config goes: a refused domain keeps serving what it had.
	if ! web_dir_trusted "$user" "$domain"; then
		echo "Error: $HOMEDIR/$user/web/$domain is a link or ~/web is not root's, nothing rebuilt" >&2
		web_config_skipped=$((${web_config_skipped:-0} + 1))
		return 1
	fi
	is_ip_valid $IP
	# v6 is SOFT here: empty IP6 adopts the default (auto-assign reaches existing domains
	# through rebuild), a vanished object renders without v6 plus a warning - no abort.
	local_ip6="$IP6"
	if [ "$local_ip6" = 'none' ]; then
		local_ip6=''
	elif [ -z "$local_ip6" ]; then
		if get_user_ip6; then
			local_ip6="$ip6"
			update_object_value 'web' 'DOMAIN' "$domain" '$IP6' "$ip6"
			increase_ip_value "$ip6"
		fi
	elif [ ! -e "$CONF_DIR/ips/$local_ip6" ]; then
		echo "Warning: $domain records IP6='$local_ip6' but no such IP object exists - rendering without v6" >&2
		local_ip6=''
	fi
	prepare_web_domain_values

	# Remove old web configuration files
	if [ -f /etc/$WEB_SYSTEM/conf.d/$domain.conf ]; then
		rm -f /etc/$WEB_SYSTEM/conf.d/$domain*.conf
	fi
	if [ -f /etc/$PROXY_SYSTEM/conf.d/$domain.conf ]; then
		rm -f /etc/$PROXY_SYSTEM/conf.d/$domain*.conf
	fi

	# Temporary allow write permissions to owner
	home_dir_own "$user" "web/$domain" "$user:$user" 751 || return 1

	# Rebuilding domain directories
	if [ -d "$HOMEDIR/$user/web/$domain/document_errors" ]; then
		if [ "$POLICY_SYNC_ERROR_DOCUMENTS" != "no" ]; then
			$BIN/h-delete-fs-directory "$user" "$HOMEDIR/$user/web/$domain/document_errors"
		fi
	fi

	$BIN/h-add-fs-directory "$user" "$HOMEDIR/$user/web/$domain/public_html"
	if [ ! -d "$HOMEDIR/$user/web/$domain/document_errors" ]; then
		$BIN/h-add-fs-directory "$user" "$HOMEDIR/$user/web/$domain/document_errors"
		# Propagating html skeleton
		user_exec cp -r "$SHARETPL/skel/document_errors/" "$HOMEDIR/$user/web/$domain/"
	fi
	$BIN/h-add-fs-directory "$user" "$HOMEDIR/$user/web/$domain/private"
	$BIN/h-add-fs-directory "$user" "$HOMEDIR/$user/web/$domain/stats"
	$BIN/h-add-fs-directory "$user" "$HOMEDIR/$user/web/$domain/logs"

	# Creating domain logs
	if [ ! -e "/var/log/$WEB_SYSTEM/domains" ]; then
		mkdir -p /var/log/$WEB_SYSTEM/domains
		chmod 771 /var/log/$WEB_SYSTEM/domains
	fi
	touch /var/log/$WEB_SYSTEM/domains/$domain.bytes \
		/var/log/$WEB_SYSTEM/domains/$domain.log \
		/var/log/$WEB_SYSTEM/domains/$domain.error.log

	if ! home_run "$user" "web/$domain/logs" -- ln -f -s "/var/log/$WEB_SYSTEM/domains/$domain.log" \
		"/var/log/$WEB_SYSTEM/domains/$domain.error.log" .; then
		echo "Warning: $HOMEDIR/$user/web/$domain/logs is a link or not a directory, log links not created" >&2
	fi

	# A restore or rebuild recreates the log, and fail2ban only globs at jail start. Idempotent.
	if [ -n "$FIREWALL_EXTENSION" ]; then
		# shellcheck source=/usr/local/hestia/include/fail2ban.sh
		source $HESTIA/include/fail2ban.sh
		fail2ban_watch_domain add "$domain"
	fi

	# Set ownership
	home_run "$user" "web/$domain" -- chown -h "$user:$user" . private public_html
	# Only domains made before cgi-bin went still have one; nothing serves it.
	[ -d "$HOMEDIR/$user/web/$domain/cgi-bin" ] && home_run "$user" "web/$domain" -- chown -h "$user:$user" cgi-bin
	home_run "$user" "web/$domain/document_errors" -- chown -R "$user:$user" .
	web_domain_logs "$domain" | while IFS= read -r f; do chown root:"$user" "$f"; done

	# Adding vhost configuration
	conf="$HOMEDIR/$user/conf/web/$domain/$WEB_SYSTEM.conf"
	add_web_config "$WEB_SYSTEM" "$TPL.tpl"

	# Adding SSL vhost configuration
	if [ "$SSL" = 'yes' ]; then
		ssl_file_dir="$HOMEDIR/$user/conf/web/$domain/ssl"
		conf="$HOMEDIR/$user/conf/web/$domain/$WEB_SYSTEM.ssl.conf"
		if [ ! -d "$ssl_file_dir" ]; then
			mkdir -p $ssl_file_dir
		fi
		# SSL vhost comes from the merged template's SSL block, rendered by the .tpl call above
		# when SSL='yes' (#593) - no separate .stpl render
		cp -f $USER_DATA/ssl/$domain.crt \
			$HOMEDIR/$user/conf/web/$domain/ssl/$domain.crt
		cp -f $USER_DATA/ssl/$domain.key \
			$HOMEDIR/$user/conf/web/$domain/ssl/$domain.key
		cp -f $USER_DATA/ssl/$domain.pem \
			$HOMEDIR/$user/conf/web/$domain/ssl/$domain.pem
		if [ -e "$USER_DATA/ssl/$domain.ca" ]; then
			cp -f $USER_DATA/ssl/$domain.ca \
				$HOMEDIR/$user/conf/web/$domain/ssl/$domain.ca
		fi
	fi

	# The switches below re-render their fragment by calling delete and then add. Every add half
	# refuses on a suspended domain (is_object_unsuspended) while the delete half has ALREADY
	# written 'no' into the record - so suspending a domain silently turned its forced HTTPS and
	# its HSTS off, printed "is suspended", and unsuspending did not bring either back. A suspended
	# domain renders the suspend template, which includes the fragments that are there unchanged
	# (IncludeOptional .../forcessl.conf*), so the correct move is to leave them alone until the
	# domain is unsuspended - the unsuspend rebuild re-renders them with the record intact.
	if [ "$SUSPENDED" != 'yes' ]; then
		# Refresh HTTPS redirection if previously enabled
		if [ "$SSL_FORCE" = 'yes' ]; then
			$BIN/h-delete-web-domain-ssl-force $user $domain no yes
			$BIN/h-add-web-domain-ssl-force $user $domain no yes
		fi

		if [ "$SSL_HSTS" = 'yes' ]; then
			$BIN/h-delete-web-domain-ssl-hsts $user $domain no yes
			$BIN/h-add-web-domain-ssl-hsts $user $domain no yes
		fi

		# Only where nginx is the web server; elsewhere the delete would clear the flag and the add refuse.
		if [ "$FASTCGI_CACHE" = 'yes' ] && [ "$WEB_SYSTEM" = 'nginx' ]; then
			$BIN/h-delete-fastcgi-cache $user $domain
			$BIN/h-add-fastcgi-cache $user $domain "$FASTCGI_DURATION"
		fi
		# gated on the proxy role: in a proxyless model the flag stays recorded but inert
		if [ "$PROXY_CACHE" = 'yes' ] && [ "$PROXY_SYSTEM" = 'nginx' ]; then
			$BIN/h-delete-web-domain-cache $user $domain
			$BIN/h-add-web-domain-cache $user $domain "$PROXY_CACHE_DURATION"
		fi

		# Re-apply directory listing (apache Options -Indexes flip lives only in the
		# regenerated vhost, so without this the rebuild resets it to the template default).
		# The suspend template hardcodes -Indexes, so there is nothing to re-apply there either.
		if [ "$DIR_LIST" = 'yes' ]; then
			$BIN/h-change-web-domain-dirlist $user $domain on no yes
		fi
	fi

	# THREE writers run while suspended too, and they are outside the block above on purpose. What
	# separates them from the switches inside it: each derives its fragment from the record and
	# writes or removes it, so none can refuse and none can leave the record saying something the
	# disk does not. http3 is additionally capability-gated (#613), which is why it reconciles here
	# rather than through a delete+add of the loudly-refusing command.
	#
	# The suspend templates take part: they include the bot-limit and CrowdSec fragments and the
	# forced-SSL one. The http3 fragment they do NOT include, so while suspended it is kept in step
	# but unused, and the normal template picks it up again on unsuspend.
	apply_web_http3_config

	# CrowdSec Layer A (ban -> 403, nginx-only) + the server-native Layer-B bot rate-limit
	# (nginx.botlimit.conf / botlimit.apache2.conf). Both self-guard and write nothing when unset.
	type crowdsec_render_domain_fragment > /dev/null 2>&1 || source $HESTIA/include/crowdsec.sh
	crowdsec_render_domain_fragment "$user" "$domain"
	type botpolicy_render_domain_fragment > /dev/null 2>&1 || source $HESTIA/include/botpolicy.sh
	botpolicy_render_domain_fragment "$user" "$domain"

	# Adding proxy configuration (merged template renders both blocks into one .conf, #593)
	if [ -n "$PROXY_SYSTEM" ] && [ -n "$PROXY" ]; then
		conf="$HOMEDIR/$user/conf/web/$domain/$PROXY_SYSTEM.conf"
		add_web_config "$PROXY_SYSTEM" "$PROXY.tpl"
	fi

	# Adding web stats parser
	if [ -n "$STATS" ]; then
		domain_idn=$domain
		format_domain_idn
		local _r_ip="$local_ip" _r_ip6='' _r_domain="$domain" _r_domain_idn="$domain_idn" \
			_r_root_domain="$domain" _r_alias="${aliases//,/ }" _r_alias_idn="${aliases_idn//,/ }" \
			_r_web_system="$WEB_SYSTEM" _r_vhost='' _r_vhost_ssl='' _r_backend_addr=
		web_render_template < $SHARETPL/$STATS/$STATS.tpl \
			> $HOMEDIR/$user/conf/web/$domain/$STATS.conf
		if [ "$STATS" == 'awstats' ]; then
			if [ -e "/etc/awstats/$STATS.$domain_idn.conf" ]; then
				rm -f "/etc/awstats/$STATS.$domain_idn.conf"
			fi
			ln -f -s $HOMEDIR/$user/conf/web/$domain/$STATS.conf \
				/etc/awstats/$STATS.$domain_idn.conf
		fi

		webstats="$BIN/h-update-web-domain-stat $user $domain"
		check_webstats=$(grep -F -x -- "$webstats" $CONF_DIR/queue/webstats.pipe)
		if [ -z "$check_webstats" ]; then
			echo "$webstats" >> $CONF_DIR/queue/webstats.pipe
		fi

		if [ -n "$STATS_USER" ]; then
			web_stats_auth_write "$STATS_USER" "$STATS_CRYPT"
		fi
	fi

	# Adding ftp users
	if [ -z "$FTP_SHELL" ]; then
		shell=$(which nologin)
	else
		shell=$FTP_SHELL
	fi
	# Same delete-then-add shape as the switches above, and the same outcome while suspended:
	# h-delete-web-domain-ftp strips the account from the record and h-add-web-domain-ftp then
	# refuses, so a restored suspended domain came back with FTP_USER empty and no account. Skipped
	# here, the record keeps the account and the unsuspend rebuild creates it (the loop fires on
	# absence from /etc/passwd, which is exactly the state it is in).
	local -a _ftp_user_list
	local _ftp_i=0 _ftp_i_now _ftp_users="$FTP_USER" _ftp_md5s="$FTP_MD5" _ftp_paths="$FTP_PATH" _ftp_hash
	IFS=: read -ra _ftp_user_list <<< "$_ftp_users"
	for ftp_user in "${_ftp_user_list[@]}"; do
		_ftp_i=$((_ftp_i + 1))
		[ -n "$ftp_user" ] || continue
		if [ "$SUSPENDED" != 'yes' ] && ! getent passwd "$ftp_user" > /dev/null; then
			ftp_path=$(ftp_list_get "$_ftp_paths" "$_ftp_i")
			ftp_md5=$(ftp_list_get "$_ftp_md5s" "$_ftp_i")
			# A path stored before the character check would be refused after the delete, and the account would leave
			# the record as well. Kept, so the customer can give it a new path.
			if ! record_path_ok "$(readlink -f "$HOMEDIR/$user/web/$domain/$ftp_path")" "$HOMEDIR/$user/web/$domain"; then
				echo "Warning!: FTP account $ftp_user of $domain is not re-created, its path is not accepted any more"
				continue
			fi
			$BIN/h-delete-web-domain-ftp "$user" "$domain" "$ftp_user"
			# The stored name, prefix included: stripping up to the last _ renamed alice_web_dev to alice_dev.
			if ! $BIN/h-add-web-domain-ftp "$user" "$domain" "$ftp_user" "$(generate_password)" "$ftp_path" > /dev/null; then
				echo "Warning!: FTP account $ftp_user of $domain could not be re-created"
				continue
			fi
			# The hash comes from the record, possibly an archive: only a crypt string goes in, else the account
			# keeps the random password and the customer sets a new one.
			if ftp_hash_usable "$ftp_md5"; then
				echo "$ftp_user:$ftp_md5" | /usr/sbin/chpasswd -e
			else
				echo "Warning!: FTP account $ftp_user of $domain has no usable password hash, set a new password"
			fi
			_ftp_hash=$(getent shadow "$ftp_user" | cut -f 2 -d :)
			_ftp_i_now=$(ftp_list_index "$(get_object_value 'web' 'DOMAIN' "$domain" '$FTP_USER')" "$ftp_user")
			update_object_value 'web' 'DOMAIN' "$domain" '$FTP_MD5' \
				"$(ftp_list_edit "$(get_object_value 'web' 'DOMAIN' "$domain" '$FTP_MD5')" "$_ftp_i_now" "$_ftp_hash")"
		fi
	done

	# Http auth, derived from the record on every rebuild. The archive carries both files with an
	# absolute path inside them, so keeping one points the protection at whatever home made it.
	htpasswd="$HOMEDIR/$user/conf/web/$domain/htpasswd"
	if [ -n "$AUTH_USER" ]; then
		# The record's accounts and only those: appending keeps one the panel cannot show.
		htpasswd_want=''
		auth_nohash=''
		local -a _auth_user_list
		IFS=: read -ra _auth_user_list <<< "$AUTH_USER"
		for auth_user in "${_auth_user_list[@]}"; do
			[ -n "$auth_user" ] || continue
			position=$(tr ':' '\n' <<< "$AUTH_USER" | grep -nxF -- "$auth_user" | head -n1 | cut -d: -f1)
			auth_hash=$(echo $AUTH_HASH | tr ':' '\n' | grep -n '' \
				| grep "^$position:" | cut -f 2 -d :)
			# The two lists are joined by position and can arrive out of step. A line with no hash
			# never matches, and this file is the only source - writing it shuts the domain.
			if [ -z "$auth_hash" ]; then
				auth_nohash="$auth_nohash $auth_user"
				continue
			fi
			htpasswd_want="${htpasswd_want:+$htpasswd_want$'\n'}$auth_user:$auth_hash"
		done
		[ -n "$auth_nohash" ] \
			&& echo "Warning!: $domain: the record names http auth account(s)$auth_nohash with no password hash - left out of the password file, which is otherwise kept as it is"

		# Paths only, so it is safe to correct even when no account can be written - the archive
		# delivers a usable password file at the right place.
		web_httpauth_fragments "$user" "$domain" && restart_required='yes'
		# Only where the record can fill it. Compared first, so an idle rebuild causes no restart.
		if [ -n "$htpasswd_want" ] && [ "$htpasswd_want" != "$(cat "$htpasswd" 2> /dev/null)" ]; then
			printf '%s\n' "$htpasswd_want" > "$htpasswd"
			restart_required='yes'
		fi
		[ -e "$htpasswd" ] && chmod 644 "$htpasswd" && chgrp "$user" "$htpasswd"
	else
		# The record names no account, so no file belongs to this domain.
		web_httpauth_fragments "$user" "$domain" remove && restart_required='yes'
		if [ -e "$htpasswd" ]; then
			rm -f "$htpasswd"
			restart_required='yes'
		fi
	fi

	# Set folder permissions
	local sub
	for sub in . stats logs private cgi-bin public_html document_errors; do
		[ "$sub" != cgi-bin ] || [ -d "$HOMEDIR/$user/web/$domain/cgi-bin" ] || continue
		home_run "$user" "web/$domain/$sub" -- chmod 751 .
	done
	web_domain_logs "$domain" | while IFS= read -r f; do chmod 640 "$f"; done

	home_run "$user" "web/$domain" -- chown -h "$user:www-data" public_html
}
# MAIL domain rebuild
rebuild_mail_domain_conf() {
	syshealth_repair_mail_config

	# get_domain_values leaves keys absent on a domain's line untouched, so a
	# value parsed for a previous domain in the rebuild loop would leak over
	unset -v U_SMTP_RELAY_EXCLUDE U_SPAM_SCORE U_SPAM_REJECT_SCORE U_SPAM_SUBJECT_TAG \
		U_SPAM_WHITELIST U_SPAM_BLACKLIST DKIM_SELECTOR
	get_domain_values 'mail'
	if [[ "$domain" = *[![:ascii:]]* ]]; then
		domain_idn=$(idn2 --quiet $domain)
	else
		domain_idn=$domain
	fi

	# Inherit web domain local ip address
	unset -v nat ip local_ip local_ip6 domain_ip
	local domain_ip=$(get_object_value 'web' 'DOMAIN' "$domain" '$IP')
	if [ -n "$domain_ip" ]; then
		local local_ip=$(get_real_ip "$domain_ip")
		is_ip_valid "$local_ip" "$user"
	else
		get_mail_domain_ip "$domain"
	fi
	# v6 mirror: web domain's IP6, else default v6, else none
	local local_ip6=$(get_object_value 'web' 'DOMAIN' "$domain" '$IP6')
	if [ -z "$local_ip6" ] && get_mail_domain_ip6 "$domain"; then
		local_ip6="$ip6"
	fi
	if [ -n "$local_ip6" ] && [ ! -e "$CONF_DIR/ips/$local_ip6" ]; then
		local_ip6=''
	fi

	if [ "$SUSPENDED" = 'yes' ]; then
		SUSPENDED_MAIL=$((SUSPENDED_MAIL + 1))
	fi

	if [ ! -d "$USER_DATA/mail" ]; then
		rm -f $USER_DATA/mail
		mkdir $USER_DATA/mail
	fi

	# Rebuilding exim config structure
	if [[ "$MAIL_SYSTEM" =~ exim ]]; then
		rm -f "/etc/$MAIL_SYSTEM/domains/$domain_idn" "/etc/$MAIL_SYSTEM/domains/$domain"
		mkdir -p $HOMEDIR/$user/conf/mail/$domain
		ln -s $HOMEDIR/$user/conf/mail/$domain \
			/etc/$MAIL_SYSTEM/domains/$domain_idn
		rm -f $HOMEDIR/$user/conf/mail/$domain/accounts
		# Which record may still write its forward's Sieve rule (forward_rebuild): one exim held, or all of a domain
		# that arrives without this file, by a restore.
		local fwd_record='' fwd_prior fwd_wins
		[ -e $HOMEDIR/$user/conf/mail/$domain/aliases ] || fwd_record=yes
		fwd_prior=$(cat $HOMEDIR/$user/conf/mail/$domain/aliases 2> /dev/null)
		rm -f $HOMEDIR/$user/conf/mail/$domain/aliases
		rm -f $HOMEDIR/$user/conf/mail/$domain/antispam
		rm -f $HOMEDIR/$user/conf/mail/$domain/reject_spam
		rm -f $HOMEDIR/$user/conf/mail/$domain/antivirus
		rm -f $HOMEDIR/$user/conf/mail/$domain/protection
		rm -f $HOMEDIR/$user/conf/mail/$domain/passwd
		rm -f $HOMEDIR/$user/conf/mail/$domain/fwd_only
		rm -f $HOMEDIR/$user/conf/mail/$domain/ip
		rm -f $HOMEDIR/$user/conf/mail/$domain/ipv6
		rm -fr $HOMEDIR/$user/conf/mail/$domain/limits
		# Written as root from the record below; a link exim's user planted in their place must not be followed.
		rm -f $HOMEDIR/$user/conf/mail/$domain/{smtp_relay_exclude,spam_score,spam_reject_score,spam_subject_tag}
		touch $HOMEDIR/$user/conf/mail/$domain/accounts
		touch $HOMEDIR/$user/conf/mail/$domain/aliases
		touch $HOMEDIR/$user/conf/mail/$domain/passwd
		touch $HOMEDIR/$user/conf/mail/$domain/fwd_only
		touch $HOMEDIR/$user/conf/mail/$domain/limits

		# Setting outgoing ip address
		if [ -n "$local_ip" ] && [ "$U_SMTP_RELAY" != 'true' ]; then
			echo "$local_ip" > $HOMEDIR/$user/conf/mail/$domain/ip
		fi
		if [ -n "$local_ip6" ] && [ "$U_SMTP_RELAY" != 'true' ]; then
			echo "$local_ip6" > $HOMEDIR/$user/conf/mail/$domain/ipv6
		fi

		# Adding antispam protection
		if [ "$ANTISPAM" = 'yes' ]; then
			touch $HOMEDIR/$user/conf/mail/$domain/antispam
		fi

		# Adding antivirus protection
		if [ "$ANTIVIRUS" = 'yes' ]; then
			touch $HOMEDIR/$user/conf/mail/$domain/antivirus
		fi

		# Adding reject spam protection
		if [ "$REJECT" = 'yes' ]; then
			touch $HOMEDIR/$user/conf/mail/$domain/reject_spam
		fi

		# Adding dkim. The missing key is a NAMED failure, not a stderr line: the record says the
		# domain signs, exim finds no dkim.pem and signs nothing, and the DNS TXT record - which
		# lives on a nameserver we do not run and nobody edits during a restore - keeps announcing
		# a key. Every message then fails DKIM instead of merely being unsigned. There is also no
		# generating a replacement here: a new key would not match the published one either.
		#
		# check_result ENDS the calling script, so what this costs depends on the caller, measured:
		# h-rebuild-mail-domain returns non-zero for that one domain; h-rebuild-mail-domains runs
		# each domain as its own process, so the loop continues and only the broken one is skipped
		# (that command now reports the failure instead of exiting 0); h-restore-user collects it
		# and finishes the rest. Nothing aborts a run halfway - deliberately, because on a live box
		# the drift is one domain and the other domains still need their rebuild.
		if [ "$DKIM" = 'yes' ]; then
			if [ ! -f "$USER_DATA/mail/$domain.pem" ]; then
				check_result "$E_NOTEXIST" "$domain has DKIM='yes' but no private key ($USER_DATA/mail/$domain.pem); the published TXT record would announce a key nothing signs with"
			fi
			rm -f $HOMEDIR/$user/conf/mail/$domain/dkim.pem
			cp $USER_DATA/mail/$domain.pem \
				$HOMEDIR/$user/conf/mail/$domain/dkim.pem
			# The record may come from a backup; a selector that is no DNS label signs as mail instead of reaching exim.
			if [ -n "$DKIM_SELECTOR" ] && ! dkim_selector_ok "$DKIM_SELECTOR"; then
				echo "Warning: $domain has an invalid DKIM_SELECTOR, signing as mail" >&2
				mail_dkim_selector_write "$user" "$domain"
			else
				mail_dkim_selector_write "$user" "$domain" "$DKIM_SELECTOR"
			fi
		else
			mail_dkim_selector_write "$user" "$domain"
		fi

		# Rebuild SMTP Relay configuration
		if [ "$U_SMTP_RELAY" = 'true' ]; then
			# Written here, not through h-add-mail-domain-smtp-relay: its arguments would show the password in ps.
			smtp_relay_write "$HOMEDIR/$user/conf/mail/$domain/smtp_relay.conf" 'Debian-exim:mail' 640 "$U_SMTP_RELAY_HOST" \
				"$U_SMTP_RELAY_PORT" "$(record_value_decode "$U_SMTP_RELAY_USERNAME")" "$(record_value_decode "$U_SMTP_RELAY_PASSWORD")"
		fi

		# Rebuild SMTP relay exclude list (recipient domains delivered
		# directly via DNS/MX - exim router bypass_smtp_relay)
		if [ -n "$U_SMTP_RELAY_EXCLUDE" ]; then
			echo "$U_SMTP_RELAY_EXCLUDE" | tr ',' '\n' \
				> $HOMEDIR/$user/conf/mail/$domain/smtp_relay_exclude
		fi

		# rebuild per-domain spam score files (integer tenths, no newline);
		# empty key removes the file so the global default applies
		if [ -n "$U_SPAM_SCORE" ]; then
			awk -v s="$U_SPAM_SCORE" 'BEGIN{printf "%d", s * 10 + 0.5}' \
				> $HOMEDIR/$user/conf/mail/$domain/spam_score
		else
			rm -f $HOMEDIR/$user/conf/mail/$domain/spam_score
		fi
		if [ -n "$U_SPAM_REJECT_SCORE" ]; then
			awk -v s="$U_SPAM_REJECT_SCORE" 'BEGIN{printf "%d", s * 10 + 0.5}' \
				> $HOMEDIR/$user/conf/mail/$domain/spam_reject_score
		else
			rm -f $HOMEDIR/$user/conf/mail/$domain/spam_reject_score
		fi
		if [ -n "$U_SPAM_SUBJECT_TAG" ]; then
			printf '%s' "$U_SPAM_SUBJECT_TAG" \
				> $HOMEDIR/$user/conf/mail/$domain/spam_subject_tag
		else
			rm -f $HOMEDIR/$user/conf/mail/$domain/spam_subject_tag
		fi
		spam_list_write "$HOMEDIR/$user/conf/mail/$domain/spam_whitelist" "$U_SPAM_WHITELIST"
		spam_list_write "$HOMEDIR/$user/conf/mail/$domain/spam_blacklist" "$U_SPAM_BLACKLIST"

		# Removing configuration files if domain is suspended
		if [ "$SUSPENDED" = 'yes' ]; then
			rm -f /etc/$MAIL_SYSTEM/domains/$domain_idn
			rm -f /etc/dovecot/conf.d/domains/$domain_idn.conf
		fi

		# Adding mail directory
		home_run "$user" mail root -- mkdir -p -- "$domain_idn" 2> /dev/null

		# pass '' so the default-picker uses the last installed client (or 'disabled'),
		# not a hardcoded roundcube that fails when roundcube is absent
		if [ "$WEBMAIL" = '' ]; then
			$BIN/h-add-mail-domain-webmail $user $domain '' 'no'
		fi

		# Adding catchall email
		dom_aliases=$HOMEDIR/$user/conf/mail/$domain/aliases
		if [ -n "$CATCHALL" ]; then
			echo "*@$domain_idn:$CATCHALL" >> $dom_aliases
		fi
	fi

	# Rebuild domain accounts
	accs=0
	dom_disk=0
	if [ -e "$USER_DATA/mail/$domain.conf" ]; then
		# Suspended ones too: suspension swaps the hash and keeps the mail coming, as h-suspend-mail-account does.
		accounts=$(sed -n "s/^ACCOUNT='\([^']*\)'.*/\1/p" "$USER_DATA/mail/$domain.conf")
	else
		accounts=''
	fi
	for account in $accounts; do
		((++accs))
		object=$(grep -F "ACCOUNT='$account'" $USER_DATA/mail/$domain.conf)
		ALIAS='' FWD='' FWD_ONLY='no' RATE_LIMIT='' SUSPENDED='no' MD5='' QUOTA=''
		parse_object_kv_list "$object"
		# A record without a hash locks the account rather than writing an empty passwd field.
		if [ "$SUSPENDED" = 'yes' ] || [ -z "$MD5" ]; then
			MD5='SUSPENDED'
		fi

		if [[ "$MAIL_SYSTEM" =~ exim ]]; then
			if [ "$QUOTA" = 'unlimited' ]; then
				QUOTA=0
			fi
			mail_account_maildir_ensure "$user" "$domain_idn" "$account"
			mail_passwd_line "$user" "$account" "$MD5" "$QUOTA" >> $HOMEDIR/$user/conf/mail/$domain/passwd
			echo "$account:$account:$user:mail:$HOMEDIR/$user" >> $HOMEDIR/$user/conf/mail/$domain/accounts
			local -a _malias_list
			IFS=, read -ra _malias_list <<< "$ALIAS"
			for malias in "${_malias_list[@]}"; do
				[ -n "$malias" ] || continue
				echo "$malias@$domain_idn:$account@$domain_idn" >> $dom_aliases
			done
			fwd_wins=$fwd_record
			[[ $'\n'$fwd_prior == *$'\n'"$account@$domain_idn:"* ]] && fwd_wins=yes
			forward_rebuild "$user" "$domain" "$domain_idn" "$account" "$FWD" "$FWD_ONLY" "$fwd_wins"
			user_rate_limit=$(get_object_value 'mail' 'DOMAIN' "$domain" '$RATE_LIMIT')
			if [ -n "$RATE_LIMIT" ]; then
				#user value
				remove_line_by_prefix $HOMEDIR/$user/conf/mail/$domain/limits "$account@$domain_idn:"
				echo "$account@$domain_idn:$RATE_LIMIT" >> $HOMEDIR/$user/conf/mail/$domain/limits
			elif [ -n "$user_rate_limit" ]; then
				#revert to account value
				remove_line_by_prefix $HOMEDIR/$user/conf/mail/$domain/limits "$account@$domain_idn:"
				echo "$account@$domain_idn:$user_rate_limit" >> $HOMEDIR/$user/conf/mail/$domain/limits
			else
				#revert to system value
				system=$(cat /etc/exim4/limit.conf)
				remove_line_by_prefix $HOMEDIR/$user/conf/mail/$domain/limits "$account@$domain_idn:"
				echo "$account@$domain_idn:$system" >> $HOMEDIR/$user/conf/mail/$domain/limits
			fi
		fi
	done

	# Set permissions and ownership
	if [[ "$MAIL_SYSTEM" =~ exim ]]; then
		chmod 660 $USER_DATA/mail/$domain.*
		mail_conf_dir_secure "$user" "$domain" \
			|| echo "Warning: cannot set the permissions of $HOMEDIR/$user/conf/mail/$domain" >&2
		home_run "$user" "mail/$domain_idn" -- chmod 770 . && home_run "$user" "mail/$domain_idn" -- chown -h "$user:mail" .
	fi

	# Add missing SSL configuration flags to existing domains
	# for per-domain SSL migration
	# -F + full DOMAIN='..' anchor: a wildcard dot would find aXb.com's flags and skip its
	# own, and an unanchored pattern could match inside another record's CATCHALL value
	sslcheck=$(grep -F "DOMAIN='$domain'" $USER_DATA/mail.conf | grep SSL)
	if [ -z "$sslcheck" ]; then
		sed -i "s|DOMAIN='${domain//./\\.}'|DOMAIN='$domain' SSL='no' LETSENCRYPT='no'|" $USER_DATA/mail.conf
	fi

	# Remove and recreate SSL configuration
	if [ -f "$HOMEDIR/$user/conf/mail/$domain/ssl/$domain.crt" ]; then
		del_mail_ssl_config
		add_mail_ssl_config
		update_object_value 'mail' 'DOMAIN' "$domain" '$SSL' "yes"
	else
		update_object_value 'mail' 'DOMAIN' "$domain" '$SSL' "no"
	fi

	dom_disk=0
	for account in $accounts; do
		home_dir=$HOMEDIR/$user/mail/$domain_idn/$account
		if [ -e "$home_dir" ]; then
			udisk=$(nice -n 19 du -shm $home_dir | cut -f 1)
		else
			udisk=0
		fi
		update_object_value "mail/$domain" 'ACCOUNT' "$account" '$U_DISK' "$udisk"
		dom_disk=$((dom_disk + udisk))
	done

	update_object_value 'mail' 'DOMAIN' "$domain" '$ACCOUNTS' "$accs"
	update_object_value 'mail' 'DOMAIN' "$domain" '$U_DISK' "$dom_disk"

	# Update usage counters
	U_MAIL_ACCOUNTS=$((U_MAIL_ACCOUNTS + accs))
	U_MAIL_DOMAINS=$((U_MAIL_DOMAINS + 1))
	recalc_user_disk_usage
}

rebuild_mysql_database() {
	mysql_connect $HOST
	mysql_query "CREATE DATABASE \`$DB\` CHARACTER SET $CHARSET" > /dev/null
	rebuild_mysql_database_user
}

# rebuild_mysql_database_user [SLOT]: the user half, per slot. REBUILD_DB_DEFER (restore): a hashless slot whose user
# is not here yet waits in REBUILD_DB_DEFERRED as DB:SLOT. REBUILD_DB_RUN_SET: that run's databases, not "elsewhere".
# shellcheck disable=SC2120  # the slot argument comes from h-restore-user
rebuild_mysql_database_user() {
	mysql_connect $HOST
	if [ -n "${1:-}" ]; then
		rebuild_mysql_slot "$1"
	else
		rebuild_mysql_slot 1
		[ -z "${DBUSER_SECOND:-}" ] || rebuild_mysql_slot 2
	fi
	mysql_query "FLUSH PRIVILEGES" > /dev/null
}

rebuild_mysql_slot() {
	local slot="$1" u="$DBUSER" hash="$MD5" key='MD5' ro='' existed shared_outside='' auth='' ident query query2=''
	if [ "$slot" = 2 ]; then
		u="$DBUSER_SECOND"
		hash="${MD5_SECOND:-}"
		key='MD5_SECOND'
		ro="${DBUSER_SECOND_RO:-}"
	fi
	# Before the CREATE USERs: only "was this user already here" tells a kept credential from one that never arrived.
	existed=$(mysql_query "SELECT COUNT(*) FROM mysql.user WHERE User='$u'" 2> /dev/null | tail -n1)
	[ "$existed" = '0' ] && existed=''
	if [ -n "${REBUILD_DB_DEFER:-}" ] && [ -z "$hash" ] && [ -z "$existed" ]; then
		REBUILD_DB_DEFERRED="${REBUILD_DB_DEFERRED:-} $DB:$slot"
		return 0
	fi
	# A record outside this run holds the user's password: that one is live, this record only points at it.
	if [ -n "$hash" ] && [ -n "$existed" ] \
		&& db_user_hash_elsewhere "$u" mysql "$HOST" "$DB" "${REBUILD_DB_RUN_SET:-}"; then
		shared_outside=yes
	fi
	# An empty hash is a user without a password, so a new one without a hash gets one nobody knows.
	if [ -z "$hash" ] && [ -z "$existed" ]; then
		auth=" IDENTIFIED BY '$(generate_password)'"
	fi
	ident="IDENTIFIED BY PASSWORD '$hash'"
	[ -n "$hash" ] || ident="${auth# }"
	if [ "$mysql_fork" = "mysql" ]; then
		if [ "$mysql_ver_sub" -ge 8 ] || { [ "$mysql_ver_sub" -eq 5 ] && [ "$mysql_ver_sub_sub" -ge 7 ]; }; then
			mysql_query "CREATE USER IF NOT EXISTS \`$u\`$auth" > /dev/null
			mysql_query "CREATE USER IF NOT EXISTS \`$u\`@localhost$auth" > /dev/null
			# mysql_read_md5 reads mysql 8 hashes with print_identified_with_as_hex.
			if [[ "$mysql_ver_sub" -ge 8 && "$hash" =~ ^0x.* ]]; then
				query="UPDATE mysql.user SET authentication_string=UNHEX('${hash:2}')"
			else
				query="UPDATE mysql.user SET authentication_string='$hash'"
			fi
			query="$query WHERE User='$u'"
		else
			query="UPDATE mysql.user SET Password='$hash' WHERE User='$u'"
		fi
	else
		if [ "$mysql_ver_sub" -eq 5 ]; then
			mysql_query "CREATE USER \`$u\`$auth" > /dev/null
			mysql_query "CREATE USER \`$u\`@localhost$auth" > /dev/null
			query="UPDATE mysql.user SET Password='$hash' WHERE User='$u'"
		else
			mysql_query "CREATE USER IF NOT EXISTS \`$u\` $ident" > /dev/null
			mysql_query "CREATE USER IF NOT EXISTS \`$u\`@localhost $ident" > /dev/null
			if [ "$mysql_ver_sub" -gt 10 ] || [ "$mysql_ver_sub_sub" -ge 4 ]; then
				query="SET PASSWORD FOR '$u'@'%' = '$hash';"
				query2="SET PASSWORD FOR '$u'@'localhost' = '$hash';"
			else
				query="UPDATE mysql.user SET Password='$hash' WHERE User='$u'"
			fi
		fi
	fi
	# A suspended database stays revoked. Read from the record: mysql_connect overwrites SUSPENDED with the host's.
	if [ "$(db_record_field "$(grep -F "DB='$DB'" "$USER_DATA/db.conf")" SUSPENDED)" != 'yes' ]; then
		mysql_grant_slot "$u" "$DB" "$ro" || echo "Warning!: $u did not get its rights on $DB"
	fi
	if [ -n "$shared_outside" ]; then
		echo "Info: another database of $user holds the password of $u - it is kept, $DB now points at it"
		update_object_value 'db' 'DB' "$DB" "\$$key" ''
		printf -v "$key" '%s' ''
	# Only with a hash: an empty one would blank the working password of a user that already existed.
	elif [ -n "$hash" ]; then
		mysql_query "$query" > /dev/null
		if [ -n "$query2" ]; then
			mysql_query "$query2" > /dev/null
		fi
	elif [ -n "$existed" ]; then
		# A slot on a user whose password another record holds is the shared case, not a lost password.
		db_user_canonical "$u" mysql "$HOST" > /dev/null \
			|| echo "Warning!: $DB carries no password for $u - the one on this host is kept unchanged"
	# REBUILD_DB_PASS_FOLLOWS: the caller sets a slot-1 password right after, so this one is not lost.
	elif [ "$slot" = 2 ] || [ -z "${REBUILD_DB_PASS_FOLLOWS:-}" ]; then
		echo "Warning!: $DB has no password for $u on this host - the data is back, but nothing can connect to it until a password is set"
		REBUILD_DB_UNUSABLE="${REBUILD_DB_UNUSABLE:-} $DB"
	fi
}

rebuild_pgsql_database() {

	unset PORT TLS
	host_str=$(grep -F "HOST='$HOST'" $HESTIA/conf/pgsql.conf)
	parse_object_kv_list "$host_str"
	export PGPASSWORD="$PASSWORD"
	psql_env "$HOST" "$TLS"

	if [ -z "$PORT" ]; then PORT=5432; fi
	if [ -z $HOST ] || [ -z $USER ] || [ -z $PASSWORD ] || [ -z $TPL ]; then
		echo "Error: postgresql config parsing failed"
		if [ -n "$SENDMAIL" ]; then
			echo "Can't parse PostgreSQL config" | $SENDMAIL -s "$subj" $email
		fi
		log_event "$E_PARSING" "$ARGUMENTS"
		exit "$E_PARSING"
	fi

	query='SELECT VERSION()'
	psql -h $HOST -U $USER -p $PORT -c "$query" > /dev/null 2>&1
	if [ '0' -ne "$?" ]; then
		echo "Error: Connection failed"
		if [ -n "$SENDMAIL" ]; then
			echo "Database connection to PostgreSQL host $HOST failed" \
				| $SENDMAIL -s "$subj" $email
		fi
		log_event "$E_CONNECT" "$ARGUMENTS"
		exit "$E_CONNECT"
	fi

	# Asked before the CREATE ROLE: afterwards a kept credential and a role just made look identical.
	role_existed=$(psql_value "SELECT 1 FROM pg_authid WHERE rolname='$DBUSER'")

	if [ -n "$MD5" ]; then
		# Bare CREATE ROLE is NOLOGIN; the ALTER covers a role that exists without it. LOGIN only with a password:
		# a passwordless login role is open wherever pg_hba.conf has a trust line, which nothing here can read.
		query="CREATE ROLE $DBUSER WITH LOGIN"
		psql -h $HOST -U $USER -p $PORT -c "$query" > /dev/null 2>&1
		query="ALTER ROLE $DBUSER WITH LOGIN"
		psql -h $HOST -U $USER -p $PORT -c "$query" > /dev/null 2>&1
		# psql_query's temp file, never -c: a SCRAM verifier is credential-equivalent and argv is readable in /proc.
		psql_query "UPDATE pg_authid SET rolpassword='$MD5' WHERE rolname='$DBUSER'" > /dev/null
	else
		# An empty hash is the absence of a password: it may neither replace a working one nor pose as one.
		query="CREATE ROLE $DBUSER"
		psql -h $HOST -U $USER -p $PORT -c "$query" > /dev/null 2>&1
		if [ -n "$role_existed" ]; then
			echo "Warning!: $DB carries no password for $DBUSER - the one on this host is kept unchanged"
		else
			echo "Warning!: $DB has no password for $DBUSER on this host - the data is back, but nothing can connect to it until a password is set"
			REBUILD_DB_UNUSABLE="$REBUILD_DB_UNUSABLE $DB"
		fi
	fi

	query="CREATE DATABASE $DB OWNER $DBUSER"
	if [ "$TPL" = 'template0' ]; then
		query="$query ENCODING '$CHARSET' TEMPLATE $TPL"
	else
		query="$query TEMPLATE $TPL"
	fi
	psql -h $HOST -U $USER -p $PORT -c "$query" > /dev/null 2>&1

	query="GRANT ALL PRIVILEGES ON DATABASE $DB TO $DBUSER"
	psql -h $HOST -U $USER -p $PORT -c "$query" > /dev/null 2>&1

	query="GRANT CONNECT ON DATABASE template1 to $DBUSER"
	psql -h $HOST -U $USER -p $PORT -c "$query" > /dev/null 2>&1

	# Also for a database that already exists (h-change-database-user, h-rebuild-databases as the repair).
	# Only a warning, or one bad database would stop the whole run.
	psql_owner_apply "$DB" "$DBUSER" || true
}

import_mysql_database() {

	unset PORT
	host_str=$(grep -F "HOST='$HOST'" $HESTIA/conf/mysql.conf)
	parse_object_kv_list "$host_str"
	if [ -z $HOST ] || [ -z $USER ] || [ -z $PASSWORD ]; then
		echo "Error: mysql config parsing failed"
		log_event "$E_PARSING" "$ARGUMENTS"
		exit "$E_PARSING"
	fi
	# Through a pipe: -p is on argv, and a file would outlive an abort, as the callers own the EXIT trap.
	# Not mysql_connect: it exits on a failed connection, and the callers need the return code.
	_import_mysql_cnf() { printf "[client]\nhost='%s'\nuser='%s'\npassword='%s'\nport='%s'\n" "$HOST" "$USER" "$PASSWORD" "${PORT:-3306}"; }
	# --sandbox: an archive is foreign input, and a client command in it (\!) would run as root.
	mariadb --defaults-file=<(_import_mysql_cnf) --sandbox "$DB" < "$1" > /dev/null 2>&1
}

import_pgsql_database() {

	local _rc _ps
	unset PORT TLS
	host_str=$(grep -F "HOST='$HOST'" $HESTIA/conf/pgsql.conf)
	parse_object_kv_list "$host_str"
	export PGPASSWORD="$PASSWORD"
	psql_env "$HOST" "$TLS"

	if [ -z "$PORT" ]; then PORT=5432; fi
	if [ -z $HOST ] || [ -z $USER ] || [ -z $PASSWORD ] || [ -z $TPL ]; then
		echo "Error: postgresql config parsing failed"
		log_event "$E_PARSING" "$ARGUMENTS"
		exit "$E_PARSING"
	fi

	# \restrict with a key the dump cannot know: no client command in it (\!) runs as root.
	{
		printf '\\restrict %s\n' "$(generate_password 'A-Za-z0-9' 32)"
		cat "$1"
	} | psql -h $HOST -U $USER -p $PORT "$DB" > /dev/null 2>&1
	# An unreadable dump fails as the redirect did, not as an import of the key line alone.
	_ps=("${PIPESTATUS[@]}")
	_rc=${_ps[1]}
	[ "${_ps[0]}" = 0 ] || _rc=1

	# Only a warning: the rows are there, and a failed import would make h-change-database-owner roll it back.
	[ "$_rc" -eq 0 ] && psql_owner_apply "$DB" "$DBUSER"
	return "$_rc"
}
