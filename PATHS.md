# HestiaRE — Install Path Reference

> This file is the authoritative reference for all filesystem paths used by HestiaRE.
> Generated as part of Issue #21. Update when paths change.

---

## 1. Install Paths

| Purpose | Path | Notes |
|---------|------|-------|
| Install root | `/usr/local/hestia` | Same as HestiaCP — intentional, no rename |
| Instance config | `/etc/hestia` | Changed from `/etc/hestiacp` — only relevant path change |
| Shell profile | `/etc/profile.d/hestia.sh` | Exports `$HESTIA`, adds `$HESTIA/bin` to `$PATH` |
| Sudo rules | `/etc/sudoers.d/hestia` | `hestia ALL=NOPASSWD:/usr/local/hestia/bin/*` |
| Log dir | `/var/log/hestia` | Symlinked as `$HESTIA/log` |
| Update runs | `/root/hestiare-update/<time>_<from>_<to>/` | One directory per run: backup, plan, log, `rollback.sh`. Nothing prunes it, see `docs/update.md` |

### Install root subdirectory layout

```
/usr/local/hestia/
├── bin/               CLI commands (h-*)
├── conf -> /etc/hestia/conf   Symlink — instance config lives in /etc/hestia (§5a)
├── docs/              Operator docs: backup, update, troubleshooting, docker (#1390)
├── share/             Shipped install-time assets: manifest.json, panel-caddy/,
│                      panel-php/, dovecot/, firewall/ (consumed by the installer)
├── templates/         Selectable only: nginx/ vhosts, php/ pool profiles, docker/ (#219)
│                      (data/ fully dissolved — see /etc/hestia below; the panel session
│                      store left the tree with #974 and lives in /var/lib/hestia/sessions/)
├── include/           Shared bash function libraries
├── log -> /var/log/hestia   Symlink
├── ssl/               Panel SSL certificate and key
└── web/               Panel PHP UI
    └── rrd/           RRD graph data files
```

### Instance config layout (`/etc/hestia/`) — target state

This shows the **final target** after migrations planned for later issues.
Current state and migration steps are documented in Section 5.

```
/etc/hestia/
├── hestia.env         Bootstrap file — sets $HESTIA, sources local.conf
│                      Do not edit directly, overwritten on upgrade
├── local.conf         User overrides — survives upgrades, outside git
├── limits.conf        CUSTOMER_PHP_CPU_PERCENT — seeded once, hand-edited, never rewritten
├── source.conf        Optional, hand-written: HESTIARE_MIRROR='' turns the release mirror off
├── conf/              Panel instance config (moved from $HESTIA/conf/)
│   ├── hestia.conf    Active panel config (key=value pairs, generated)
│   └── defaults/      Known-good baseline
├── public_suffix_list.dat  TLD-validation cache (downloaded by domain.sh, refreshed weekly)
├── docker-host-packages    OS packages h-add-sys-docker installed; h-delete-sys-docker removes these
├── firewall/          Firewall rules and ipset data (moved from $HESTIA/data/firewall/)
├── ips/               IP address entries (moved from $HESTIA/data/ips/)
├── queue/             Runtime named pipes (moved from $HESTIA/data/queue/)
├── users/             Per-user config tree (moved from $HESTIA/data/users/)
└── hooks/             Optional lifecycle hooks (LE + mail-domain; moved from /etc/hestiacp/hooks/)
    ├── le_pre.sh           Example: LetsEncrypt pre-hook (optional, usually absent)
    └── add-mail-domain.sh  Example: post-add-mail-domain hook (optional)
```

---

## 2. Service-Specific Paths

### Panel webserver — Caddy (replaces hestia-nginx)

| Item | Path |
|------|------|
| Binary | `/usr/sbin/caddy` (OS repo) |
| Config dir | `/etc/caddy/` |
| Global config | `/etc/caddy/Caddyfile` (global options + `import /etc/caddy/*.conf`) |
| Panel site config | `/etc/caddy/hestia.conf` |
| Port | `8083` (HTTPS) |
| Access log | `/var/log/hestia/caddy-access.log` |
| Error log | `/var/log/hestia/caddy-error.log` |
| Systemd unit | `caddy.service` |
| Install source | `share/panel-caddy/` |

### Panel PHP — OS-coupled reference version FPM (replaces hestia-php)

Since #191 the panel PHP version is not a fixed pin: it is the OS default `php` meta
version (deb12: 8.2, deb13: 8.4, ub24: 8.3, ub26: 8.5), derived at install and recorded
in `/etc/php/hestia/php-version` — the single runtime source of truth, read by the
`hestia-php*` wrappers. In sury_multi mode the packages still come from Sury. h-add-sys-roundcube
names this version's `phpX.Y` package as roundcube's `php`, so Sury's `php` meta and its apache module never come in
(#1487).

| Item | Path |
|------|------|
| Binary | `/usr/sbin/php-fpm<ref>` (`<ref>` from `/etc/php/hestia/php-version`) |
| FPM config | `/etc/php/hestia/fpm/php-fpm.conf` (version-independent) |
| Panel pool | `/etc/php/hestia/fpm/pool.d/panel.conf` |
| Pool socket | `/run/hestia-php.sock` (unchanged — interface contract with Caddy) |
| PID file | `/run/hestia-php.pid` |
| Error log | `/var/log/hestia/php-fpm.log` |
| Systemd unit | `hestia-php.service` (independent of the standard php<ref>-fpm.service) |
| Install source | `share/panel-php/` |
| Required packages | `php<ref>-fpm -mysql -curl -zip -gmp -mbstring -opcache -xml -gd -bz2 -pgsql -intl -exif -sqlite3` |

### Customer PHP — one FPM master per customer and version (#1501, #1503)

| Item | Path |
|------|------|
| Customer master | systemd instance `hestia-php<ver>-fpm@<user>.service` of `/etc/systemd/system/hestia-php<ver>-fpm@.service` (source `share/php-fpm/hestia-php-fpm@.service`), enabled into `php<ver>-fpm.service.wants/` |
| Its [global] | `/etc/php/<ver>/fpm/users/<user>.conf` (source `share/php-fpm/php-fpm-user.conf`), logs to the journal as `php<ver>-fpm-<user>` |
| Domain pool | `/etc/php/<ver>/fpm/users/<user>/<domain>.conf`, socket `/run/php/php<ver>-fpm-<domain>.sock` |
| File manager pool | `/etc/php/<default>/fpm/users/<user>/fm-<user>.conf`, socket `/run/hestia/fm/<user>.sock` |
| Version master | `php<ver>-fpm.service`, `/etc/php/<ver>/fpm/pool.d/dummy.conf` only; anchor for restart, reload and boot |
| Code | `include/php.sh` (`customer_fpm_sync` and friends) |
| OPcache isolation | `/etc/php/<ver>/fpm/conf.d/99-hestia-opcache-isolation.ini` (source `share/php-fpm/`) |
| Admin's ini of a customer | `/etc/hestia/users/<user>/php/*.ini` (all versions), then `php/<ver>/*.ini`, by hand; read via `PHP_INI_SCAN_DIR` in the unit, by the customer's FPM masters only (not CLI or cron). Read after conf.d, so it can also lower the OPcache validation for the customer's own domains. A tar restore parks it in `php-restored/` (#1548) |
| Temp dir | `/home/<user>/tmp` (`sys_temp_dir`, `upload_tmp_dir`, sessions); `/tmp` is not in open_basedir |
| Pool profiles | `share/templates/php/`, the operator's under `/etc/hestia/templates/php/` |
| Unclaimed `.php` on apache | `/etc/apache2/conf.d/hestia-event.conf` (source `share/apache2/`) hands it to `/run/hestia/php-unclaimed.sock`, which nobody listens on (503, #1497) |
| CGI scripts on apache | `/etc/apache2/conf.d/hestia-nocgi.conf` (source `share/apache2/`) denies `.cgi` and `.fcgi` server-wide (#1511) |
| Dot files on apache | `/etc/apache2/conf.d/hestia-dotfiles.conf` (source `share/apache2/`) refuses every dot path but `/.well-known/` server-wide, as nginx does (#1579) |

### ionCube loader (addon, #1069)

| Item | Path |
|------|------|
| Unpacked archive | `/usr/local/lib/ioncube/` (loaders, `LICENSE.txt`) |
| Pin marker | `/usr/local/lib/ioncube/hestia-pin` (read by the update entry `ioncube-pin`) |
| Per version | `<extension_dir>/ioncube.so`, `/etc/php/<v>/mods-available/ioncube.ini` (priority 10) |

### Panel translations (#1160, #1164)

| Item | Path |
|------|------|
| Catalogs | `$HESTIA/web/locale/<l>/LC_MESSAGES/hestia.po` + `hestia.mo` (gettext domain `hestia`) |
| Language list | `$HESTIA/web/locale/languages.json` |
| Template and tool | `hestia.pot` and `.gitea/tools/i18n.sh`, repository only (export-ignore) |
| System locale | `/etc/default/locale` (on Debian 13 and Ubuntu a symlink to `/etc/locale.conf`), the admin's; `h-change-sys-locale` writes it |

### nginx (frontend proxy / webserver)

| Item | Path |
|------|------|
| Config | `/etc/nginx/nginx.conf` |
| Domain configs | `/etc/nginx/conf.d/domains/` |
| Main includes | `/etc/nginx/conf.d/main/` |
| Log dir | `/var/log/nginx/domains/` |
| Systemd unit | `nginx.service` |
| Open-files limit | `/etc/systemd/system/nginx.service.d/hestia-limits.conf` (source `share/nginx/systemd-limits.conf`) |

### Mail — Exim4

| Item | Path |
|------|------|
| Config | `/etc/exim4/exim4.conf.template` |
| Filter | `/etc/exim4/system.filter` |
| Autoreply text from a restore | `/home/$user/conf/mail/$domain/autoreply.$account.msg`, HestiaCP's form; the rebuild moves it into Sieve and deletes it (#1337) |
| Supplemental | `/etc/exim4/dnsbl.conf`, `spam-blocks.conf`, `limit.conf` |

### Mail — Dovecot

| Item | Path |
|------|------|
| Config | `/etc/dovecot/dovecot.conf` |
| Quota at RCPT | `/etc/dovecot/conf.d/11-quota-status.conf`, socket `/run/dovecot/quota-status` (Debian-exim 0600), asked by exim's `acl_check_rcpt` (#1337) |
| Login aliases (2.4 only) | `/etc/dovecot/login-aliases`, root:dovecot 0640, kept by hand, not in any backup (#1238) |
| Active Sieve script | `/home/$user/mail/$domain/$account/dovecot.sieve` (symlink); holds the panel's vacation (#784) and forward (#1337) rules |
| Note | Dovecot 2.4 has breaking changes vs 2.3 — check upstream/hestiacp for Debian 13 handling |

### Mail — Rspamd

| Item | Path |
|------|------|
| Config dir | `/etc/rspamd/` |
| Systemd unit | `rspamd.service` |

### Database — MariaDB

| Item | Path |
|------|------|
| Config | `/etc/mysql/my.cnf` |
| Socket | `/var/run/mysqld/mysqld.sock` |
| Systemd unit | `mariadb.service` |

### Database admin — phpMyAdmin

| Item | Path |
|------|------|
| Web root | `/usr/share/phpmyadmin` |
| Config | `/etc/phpmyadmin/config.inc.php` |
| Temp dir | `/var/lib/phpmyadmin/tmp` |

### Fail2ban

| Item | Path |
|------|------|
| Jail config | `/etc/fail2ban/jail.d/hestia.local` (ours, re-rendered); `jail.local` stays the admin's |
| Panel ban action | `/etc/fail2ban/action.d/hestia-panel.conf` (panel port plus 80/443, #878) |
| Auth log watched | `/var/log/hestia/auth.log` |
| dovecot filter | `/etc/fail2ban/filter.d/hestia-dovecot.conf` (dovecot 2.3 and 2.4, one line per failure, #1171) |
| Mail password grace check | `/usr/local/hestia/sbin/hestia-mail-grace` (`ignorecommand` of the dovecot and exim jails, #1155) |
| Mail password grace state | `/run/hestia/mail-grace/` (root 700, one file per grace, gone at reboot) |

### Firewall

| Item | Path |
|------|------|
| Rendered ruleset | `/etc/hestia/firewall/ruleset.nft` (loaded at boot by `hestia-nftables.service`, first line `# keep-private`) |
| IP list cache | `/etc/hestia/firewall/ipset/<name>.v4.iplist` / `.v6.iplist` |
| FireHOL catalogue | `/var/cache/hestia/firehol-catalog.json` (root 644, fetched on demand by the FireHOL page, #510) |

### DNS (external providers, #863)

| Item | Path |
|------|------|
| Zone lookup cache | `/var/cache/hestia/dns-zones` (root 644, one line per name: zone and lookup time; a day, an hour for no answer; never backed up) |
| Provider accounts | `/etc/hestia/dns/<account>.conf` (dir root 700, file 600: provider, context or region, API key and, where the provider has them, secret and consumer key; never backed up, set up again after a restore, #1332) |
| Provider cache | `/var/cache/hestia/dns-provider/` (root 700, files 600: `<account>.zones`, `<account>.state`, `<account>.last`, the zone `status`, flock files, and `acme`, the `_acme-challenge` records a DNS-01 run wrote and still has to remove, #1422; recomputable, never backed up) |
| Sync log | `/var/log/hestia/dns-sync.log` (root 600: every write to a provider before it goes out, with the stored value of each removed record, #1333) |
| Exceptions and written records | `/etc/hestia/users/<user>/zones/<zone>.conf` (one line per value: an exception accepted instead of the derived value, a derived record HestiaRE wrote, or a record the user added or adopted, #1428; travels with the backup, #1333) |
| Recorded server move | `/etc/hestia/users/<user>/dns-move.conf` (which old address each new one replaces, written by a restore for `h-sync-dns USER stored`; stays on the box, #1419) |

### apt (#191, #1292)

| Item | Path |
|------|------|
| Sury repo | `/etc/apt/sources.list.d/php.list`, key `/usr/share/keyrings/sury-keyring.gpg` (`add_sury_repo`) |
| Sury origin for unattended-upgrades | `/etc/apt/apt.conf.d/60unattended-upgrades-hestia-php` (written with the repo) |
| Kept conffiles | `/etc/apt/apt.conf.d/60hestia-keep-conffiles` (`--force-confdef --force-confold` for every apt run) |
| IPv6 bind before DAD | `/etc/sysctl.d/60-hestia-ipv6.conf` (`net.ipv6.ip_nonlocal_bind = 1`, `ipv6_nonlocal_bind_apply`) |
| Panel PHP refresh hook | `/etc/apt/apt.conf.d/95hestia-php-refresh` (`DPkg::Post-Invoke`, restarts `hestia-php.service`) |

### Cron (hestia crontab)

| Item | Path |
|------|------|
| Crontab | `/var/spool/cron/crontabs/hestia` |
| Session cleanup | `/etc/cron.daily/php-session-cleanup` |

---

## 3. User Data Paths

User home structure — unchanged from HestiaCP, bidirectional backup compatibility preserved.

```
/home/$user/
├── web/                  Document roots and public_html
│   └── $domain/
│       └── public_html/
├── mail/                 Maildir storage
│   └── $domain/
│       └── $account/
├── conf/                 Generated service configs (immutable dir)
│   ├── web/
│   │   └── $domain/      nginx/apache vhost configs; `{nginx,apache2}[.ssl].conf_htaccess` + `htpasswd` when protected (#1499)
│   └── mail/
│       └── $domain/      Dovecot/Exim domain configs
├── backup/               User-level backups
└── tmp/                  PHP session temp (`/home/*/tmp/sess_*`)
```

A domain's own confs (`{nginx,apache2}[.ssl].conf_*` from a backup) that break the configtest on a restore, tar or
restic, are parked in `/etc/hestia/users/<user>/web-restored/<domain>/` (#1553): box-local, never backed up, put back
into `conf/web/<domain>/` by hand once what they need is in place.

A mail domain's `conf/mail/<domain>/` is root:mail 751 with data files Debian-exim:mail 640 (#1581): the webmail vhosts
include its `nginx.*`/`apache2.*` as root. Such a file root does not own is parked in
`/etc/hestia/users/<user>/mail-parked/<domain>/`, box-local and never backed up.

### Server-side backup storage (`/backup`) — per-customer since #789

```
/backup/                  0711 root — traversable, not listable by local users
├── $user/                0750 hestia:$user — the customer reads their own archives
│   ├── $user.<date>.tar  0640 hestia:$user (plus .meta.tgz packages in restic mode)
│   └── $user.log         backup run log
├── <hand-off spot>       a migration archive dropped flat into /backup is found and
│                         adopted in place — adoption never moves it
└── server.<stamp>.tar    box-state backups (h-backup-server); `server` is a reserved
                          login name for exactly this reason
```

`$user/` stays when the customer is deleted, unless `h-delete-user USER '' yes` takes it along with every archive
and the restic repository (#1477).

A restic restore stages beside the homes in `/home/.hestia-restore.$user.XXXXXX` (root, 0700) and hardlinks from
there into the home, so the data is not stored twice and root never unpacks into a tree the customer owns (#1348).
A leftover stage is swept by the next restore and by `h-delete-user`.

The archive records are `$CONF_DIR/users/$user/backup.conf`, one line per archive. `PROTECTED='yes'` keeps one out
of every rotation and holds a slot of the package's `BACKUPS` (#1353); `ADOPTED='yes'` marks a hand-placed archive
whose file a delete leaves in place.

The admin's notes on a user are `$CONF_DIR/users/$user/notes.txt` (#1427): never shown to the customer, but in the
user's backup, where the customer can read them.

The secondary user is `$CONF_DIR/users/$user/alias.conf` (#1518): one line of `KEY='VALUE'` fields with the account
name `<user>_<name>`, its crypt hash and, with 2FA on, its own `TWOFA` secret and `QRCODE`, so mode 660 like
`user.conf`. It travels in the user's backup, the 2FA secret with it as the user's does in `user.conf`; the account is
rebuilt from it, after the user's own so that the user stays first on the shared uid. Its SSH keys are
`/etc/ssh/hestia-alias-keys/<user>_<name>`, root's, outside the shared home.

Variables set in `include/main.sh`:

| Variable | Value |
|----------|-------|
| `HOMEDIR` | `/home` |
| `USER_DATA` | `$CONF_DIR/users/$user` |
| `TPL_OWN` | `$CONF_DIR/templates` (the operator's, #1411) |
| `TPL_SHIP` | `$HESTIA/share/templates` |
| `SHARETPL` | `$HESTIA/share/web` |
| `RRD` | `$HESTIA/web/rrd` |
| `SENDMAIL` | `$HESTIA/web/inc/mail-wrapper.php` |

---

## 4. Paths Changed from HestiaCP

| Item | HestiaCP | HestiaRE | Status |
|------|----------|----------|--------|
| Instance config dir | `/etc/hestiacp/` | `/etc/hestia/` | **Decided** |
| Bootstrap config file | `/etc/hestiacp/hestia.conf` | `/etc/hestia/hestia.env` | **Decided** |
| Local overrides | `/etc/hestiacp/local.conf` | `/etc/hestia/local.conf` | **Decided** |
| Install root | `/usr/local/hestia` | `/usr/local/hestia` | Unchanged — intentional |
| `$HESTIA` variable | `/usr/local/hestia` | `/usr/local/hestia` | Unchanged — no migration needed |
| Panel webserver | `hestia-nginx` package, `/usr/local/hestia-nginx/` | Caddy (OS repo), `/etc/caddy/hestia.conf` | **Decided** — see Q1 |
| Panel PHP | `hestia-php` package, `/usr/local/hestia-php/` | `hestia-php.service` (OS-default reference version, #191), `/etc/php/hestia/fpm/` | **Decided** — Issue #25 |
| Shell profile comment | references `/etc/hestiacp/local.conf` | must reference `/etc/hestia/local.conf` | Fix in Issue #26; existence of file questioned (later issue) |
| Log dir name | `/var/log/hestia` | `/var/log/hestia` | Unchanged — OS path, no rebrand needed |
| Apt repo | `apt.hestiacp.com` | removed — no external hestia packages | **Decided** |

**Key insight:** Because the install root stays `/usr/local/hestia`, the `$HESTIA` variable and all 514 `bin/*` commands that reference it require only one change: the `source /etc/hestiacp/hestia.conf` line must become `source /etc/hestia/hestia.env`. The variable value itself is unchanged.

---

## 5. /etc/hestia/ Migration Plan

### 5a. Paths moving to /etc/hestia/ (data/-dissolution)

Migrated via the data/-dissolution PRs (#129 conf, #148 ips/queue/extensions/sessions,
#154 firewall, #156 users). Real move, no symlink bridge. Filenames preserved — no renames.
`/usr/local/hestia/data/` is fully dissolved.

| Source (current) | Target | Notes |
|------------------|--------|-------|
| `/usr/local/hestia/conf/` | `/etc/hestia/conf/` | Panel instance config — **DONE (#129)**: `/usr/local/hestia/conf` is now a directory symlink → `/etc/hestia/conf`; the ~466 `$HESTIA/conf/hestia.conf` refs keep working and `sed -i` stays safe. Shipped assets (manifest/panel-*/dovecot) moved to `$HESTIA/share/`. |
| `/usr/local/hestia/conf/defaults/` | `/etc/hestia/conf/defaults/` | Stays under `conf/` (not flattened — matches §1 target); follows the conf symlink. **DONE (#129)** |
| `/usr/local/hestia/data/firewall/` | `/etc/hestia/firewall/` | Rules + ipset data — **DONE (#154)**: default `rules.conf` ships in `share/firewall/`; the `../../../` object-path traversal resolved via the `_object_conf` guard |
| `/usr/local/hestia/data/ips/` | `/etc/hestia/ips/` | IP address entries — **DONE (#148)** |
| `/usr/local/hestia/data/extensions/` | *dissolved* | PSL → `/etc/hestia/public_suffix_list.dat` (single file); mail-domain hooks → `/etc/hestia/hooks/` — **DONE (#148)** |
| `/usr/local/hestia/data/queue/` | `/etc/hestia/queue/` | Runtime named pipes (recreated fresh, never copied) — **DONE (#148)** |
| `/usr/local/hestia/data/sessions/` | `/var/lib/hestia/sessions/` | PHP panel sessions — **DONE (#148, moved again in #974)**: first to `.sessions/` under the install root, then out of it entirely. An update tars the install root to roll the overlay back, and live sessions have no place in that snapshot; keeping them outside also spares `check_install_root_owner` a group-writable exception. Owner `hestia:hestia`, mode 0770, swept by `/etc/cron.daily/php-session-cleanup` |
| `/usr/local/hestia/data/users/` | `/etc/hestia/users/` | Per-user config tree — **DONE (#156)**: backup format is location-agnostic (relative archive paths), so old archives restore unchanged |
| `/usr/local/hestia/data/packages/` | `/etc/hestia/packages/` | Hosting plans — **DONE (#150/#663)**: instance state under `CONF_DIR`, seeded from `share/hestia/packages/` samples only when absent |
| `/usr/local/hestia/data/templates/` | `/etc/hestia/templates/` + `/usr/local/hestia/share/templates/` | vhost/php-fpm/mail templates — **DONE (#150, #1411)**: first a repo-root tarball asset under the install root, which every update overwrote; now the shipped set in `share/templates/` and the operator's copies, own ones and overrides in `/etc/hestia/templates/` |
| `/etc/hestiacp/hooks/` | `/etc/hestia/hooks/` | Lifecycle scripts (usually empty) |

### 5b. Deliberately not moved

`/usr/local/hestia/data/` is fully dissolved — there is nothing left under it.
All former residents were migrated (see §5a) or removed.

### 5c. Known conflicts / open issues

**Two files named `hestia.conf` — resolved in Issue #81**

The naming conflict between the two `hestia.conf` files has been resolved:

1. **`/etc/hestia/hestia.env`** — Bootstrap file (renamed from `/etc/hestia/hestia.conf`).
   Sourced as the very first action by every `h-*` command. Sets `$HESTIA` and `$PATH`.
   Content: `export HESTIA='/usr/local/hestia'` + sources `local.conf`.

2. **`/usr/local/hestia/conf/hestia.conf`** — Panel instance config. Contains all
   active panel settings as `KEY='value'` pairs (WEB_SYSTEM, MAIL_SYSTEM, etc.).
   Unchanged — only file #1 was renamed.

hestia/admin user consolidation remains a separate, future topic.

### 5d. Deferred to later issues

_None remaining for the `data/` dissolution — complete as of #156._

---

## 6. Open Questions

| # | Topic | Status |
|---|-------|--------|
| Q1 | Caddy config structure | **DONE** — Issue #24 |
| Q2 | PHP FPM panel pool | **DECIDED** — Issue #25 |
| Q3 | `/etc/profile.d/hestia.sh` comment | **DECIDED** + cleanup deferred |
| Q4 | `hestia` sudo wildcard scope | **OPEN** — too early, technical debt |
| Q5 | `h-add-cron-hestia-autoupdate` | **DECIDED** |

---

**Q1 — Caddy config structure: DECIDED**

- Caddy Debian package creates `/etc/caddy/` and `/etc/caddy/Caddyfile` — no `conf.d/` by default
- HestiaRE panel config: `/etc/caddy/hestia.conf`
- `/etc/caddy/Caddyfile` contains: `import /etc/caddy/*.conf`
- Caddyfile is controlled by HestiaRE — survives OS updates

---

**Q2 — PHP FPM panel pool: DECIDED — Issue #25**

- Dedicated `hestia-php.service` unit using `/usr/sbin/php-fpm<ref>`, independent of `php<ref>-fpm.service`; `<ref>` = OS default since #191
- Config dir: `/etc/php/hestia/fpm/` (version-independent — survives PHP version bumps)
- Pool socket: `/run/hestia-php.sock` (unchanged from hestia-php — no Caddy config change needed)
- Pool name: `panel`, user/group: `hestia`
- `pm=ondemand`, 4 children max (panel has low concurrent load)
- opcache enabled (Sury ships it; old hestia-php had none)
- Installer integration deferred to Issue #26a

---

**Q3 — `/etc/profile.d/hestia.sh` comment: DECIDED**

- Comment in the generated file must reference `/etc/hestia/local.conf` instead of `/etc/hestiacp/local.conf`
- Fix tracked in Issue #26 (installer rebuild)
- Additionally: the existence of `/etc/profile.d/hestia.sh` as a system-wide profile file is questioned — why does HestiaRE need this? Deferred as a separate later issue.

---

**Q4 — `hestia` sudo wildcard scope: OPEN — technical debt**

`/etc/sudoers.d/hestia` currently allows:
```
hestia ALL=NOPASSWD:/usr/local/hestia/bin/*
```
The entire internal user setup (`hestia`, `admin`, roles) is going on the audit list as its own issue. Wildcard stays for now, marked as technical debt.

---

**Q5 — `h-add-cron-hestia-autoupdate`: ANSWERED (#949)**

- The command is gone; the HestiaRE-native mechanism is `update.sh`, reached as `hestia update`
- Auto-update stays out by design: a daily `--check` sets the panel flag, installing is a human
  decision at a shell. See `docs/update.md`
