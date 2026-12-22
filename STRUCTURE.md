# STRUCTURE.md - structural divergence from HestiaCP

> Read `CLAUDE.md` for the rules, `CODEMAP.json` for component-to-file mapping, and
> `PATHS.md` for the filesystem layout. **This file is the layer underneath those:**
> *why* HestiaRE's structure diverges from HestiaCP and *what each divergence forces*.

The interesting fact about `hestia-nginx -> Caddy` is not the swap itself; it is that
it forced the protected-download path to change, the panel to run as a different user,
and app serving to move to loopback listeners. Those cascades are easy to re-derive
wrong. This document records them once, per delta, in a uniform shape:

**Upstream** (what HestiaCP does) -> **HestiaRE** (what we do) -> **Why** -> **Follow-on**
(what else this forced, with `file:line` anchors).

Baselines: upstream = git branch `origin/upstream/hestiacp`; HestiaRE = `origin/dev`.
Anchors are on `origin/dev` unless prefixed `upstream:`.

**Living doc.** When a structural decision lands (a service swap, a user/isolation
change, a new config location, a removal), add or update the entry here in the same PR.
A point-in-time line-count/churn snapshot lives separately on the `docs` branch
(`codebase-divergence-analysis.md`); this file is the durable, shipped reference.

---

## System-user model (the spine of deltas 1-6)

Several deltas below are consequences of one decision: **who a process runs as**. And
there are always **two** users per concern - the **webserver** user (serves/proxies)
and the **PHP-pool** user (executes PHP). Conflating them hides the actual isolation.

Upstream already split these: the bundled `hestia-nginx` webserver ran as `hestiaweb`,
the panel UI's own PHP pool ran as `hestiaweb` (`upstream:src/deb/php/php-fpm.conf:13`,
socket `/run/hestia-php.sock`), but the **phpMyAdmin / webmail PHP pool ran as a
distinct `hestiamail`** (`upstream:install/deb/php-fpm/www.conf:9`, socket
`/run/php/www.sock`) precisely to keep an app compromise off panel-owned files.
HestiaRE keeps two users too, but **moves the axis of separation**: the privileged
thing held apart is now the **panel PHP** (`hestia`), while the webserver and the app
PHP pools all run as `caddy` - because app state (`/var/lib/roundcube` etc.) is
`caddy`-owned, so pool-user == data-owner (fixes #234).

| Concern | Upstream: web / PHP-pool | HestiaRE: web / PHP-pool | Access boundary |
|---|---|---|---|
| Panel UI | `hestiaweb` / `hestiaweb` | `caddy` / **`hestia`** | `hestia` owns `/etc/hestia`, `/backup`; may `exec` h-* |
| phpMyAdmin / Adminer | `hestiaweb` / **`hestiamail`** | `caddy` / `caddy` | app-login gated |
| Roundcube / Tachyon (upstream: SnappyMail) | `hestiaweb` / **`hestiamail`** | `caddy` / `caddy` | pool-user == `caddy:caddy` app state (#234) |
| Customer domains | nginx/apache / **the customer** | nginx/apache / **the customer** | kernel UID |
| File Manager | `hestiaweb` / `hestiaweb` (FileGator in-panel, `ROOT_USER` ctx) | loopback nginx/apache + `caddy` forward_auth / **the customer** | kernel UID (#419) |

The two upstream PHP users (`hestiaweb` panel, `hestiamail` apps) map onto HestiaRE's
two (`hestia` panel, `caddy` apps); what changed is which side the webserver shares a
user with (upstream: webserver == panel PHP; HestiaRE: webserver == app PHP).

Rule of thumb for future work: **the panel FPM pool is `hestia`, the webserver and
everything Caddy proxies for apps are `caddy`, and anything touching a customer's files
runs as that customer.** Ownership mismatches against this table are the source of
several past bugs (#234, #441).

**Consequence for panel PHP: it cannot see inside `/home/<customer>`.** Upstream ships
`setfacl -m "g:hestia-users:---"` on every customer home, and HestiaRE puts the panel
account into that group (`sbin/h-install-hestia`), which upstream does not do for its own
panel user - only for `hestiamail`. So the deny entry applies here and every PHP
filesystem call on a customer path fails: `realpath()` returns `false`, and `is_dir()`,
`file_exists()`, `scandir()` return false or nothing, each reading like "does not exist".
That is the intended boundary, not a defect - the panel asks an `h-*` command over sudo
instead. But inherited upstream code does not know it: `realpath()` on `CUSTOM_DOCROOT`
was silently false, so the form showed empty fields and every save reset a customer's
custom document root. **Never stat a customer path from panel PHP; take the value from
the record or from a command.**

---

## 1. Panel webserver: bundled `hestia-nginx` -> OS-repo Caddy

**Upstream.** A purpose-compiled `hestia-nginx` binary, shipped as a `.deb`. Server
block `upstream:src/deb/nginx/nginx.conf`: master runs `user hestiaweb`, panel on
`8083 ssl`, protected assets served via nginx `internal;` locations (`/backup/`,
`/rrd/`, `/error/`).

**HestiaRE.** Caddy from the OS repo, configured by static files under
`share/panel-caddy/` deployed to `/etc/caddy/`:
- `share/panel-caddy/Caddyfile` - global `admin off`, `auto_https disable_redirects`,
  then `import /etc/caddy/*.conf`.
- `share/panel-caddy/hestia.conf` - panel vhost `https://:8083`, explicit `tls`
  cert / no ACME, `root /usr/local/hestia/web`, a `route` block doing
  path canonicalisation + `reverse_proxy @php unix//run/hestia-php.sock`.
- Apps pulled in via `import /etc/caddy/apps/*.conf` in the same file; templates in
  `share/panel-caddy/apps/*.tpl`.

**Why.** Drop the maintenance burden of a forked/compiled `hestia-nginx` in favour of
a stock OS Caddy (the HestiaRE OS-repo-first principle). See also
`webserver-model-switch-plan.md` on the `docs` branch for the customer-webserver model.

**Follow-on.**
- `auto_https disable_redirects` is **required** so Caddy does not bind `:80` and grab
  the port the customer-facing nginx needs (`Caddyfile`, comment).
- The panel now depends on a separate FPM service over `/run/hestia-php.sock`
  (delta 2), not an in-binary PHP.
- Upstream update tooling keyed on the `hestia-nginx` deb name
  (`v-update-sys-hestia`) does not apply.
- Protected downloads had to change because Caddy's `file_server` runs as `caddy`
  (delta 3).
- A web domain can carry the panel (#878): the `panel` template (`share/templates/nginx/panel.tpl`,
  `share/templates/proxy/panel.tpl`) proxies the domain's https side to the panel on loopback, so the port can
  be closed. The panel still sees the real client address, and the login jail's action
  (`share/fail2ban/action.d/hestia-panel.conf`) bans on 80/443 as well as on the panel port.

---

## 2. Panel PHP backend: bundled `hestia-php` -> Sury FPM + a pool per concern

**Premise correction.** Upstream does **not** compile customer PHP - it installs
customer multi-version PHP from **Sury apt** too (`upstream:install/hst-install-debian.sh:865-868`,
`upstream:bin/v-add-web-php`). What upstream compiles/bundles is the single **panel
backend**: the `hestia-php` + `hestia-nginx` debs. So the real divergence is (a) the
panel backend, and (b) the pool topology - not the customer PHP source.

**Upstream.** Two panel-plane pools, already split by trust: the panel UI pool `[www]`
as `hestiaweb` (`upstream:src/deb/php/php-fpm.conf:13`, socket `/run/hestia-php.sock`),
and a **separate** phpMyAdmin/webmail pool `[www]` as `hestiamail`
(`upstream:install/deb/php-fpm/www.conf:9`, socket `/run/php/www.sock`) - so an app
compromise cannot reach panel-owned files. Customer domains get per-domain Sury pools
as the customer.

**HestiaRE.** Sury repo factored into one idempotent helper `add_sury_repo <codename>`
(`include/helper.sh`), called by both wizard-discovery (`include/wizard.sh`) and
installer (`sbin/h-install-hestia`) so only one Sury stanza is ever written (avoids
apt's "Conflicting Signed-By"). The panel runs on a **dedicated PHP tree**
`/etc/php/hestia/` (Sury reference version), not a deb, launched by the wrapper
`sbin/hestia-php-fpm` (reads `/etc/php/hestia/php-version`, `exec`s the right
`php-fpm<ver>`) under `share/panel-php/hestia-php.service`. The single pool explodes
into **five** on that one `hestia` master:

| Pool (`share/panel-php/pool.d/`) | Runs as | Socket | Client |
|---|---|---|---|
| `panel.conf` | `hestia` | `/run/hestia-php.sock` | Caddy panel |
| `phpmyadmin.conf` | `caddy` | `/run/hestia-pma.sock` | Caddy `/phpmyadmin` |
| `adminer.conf` | `caddy` | `/run/hestia-adminer.sock` | Caddy `/adminer` |
| `roundcube.conf` | `caddy` | `/run/hestia-webmail-roundcube.sock` | Caddy `:8090` |
| `tachyon.conf` | `caddy` | `/run/hestia-webmail-tachyon.sock` | Caddy `:8091` |

Plus per-customer pools on the **customer** PHP (`share/templates/php/{default,small,high}.tpl`,
`user=%user%`) and the FM pool (delta 5). Unlike upstream, the customer side is separated further (#1501): each
apache vhost binds every FastCGI handler to its own pool (a catch-all `ProxyPassMatch` that never matches), the
OPcache validates permissions and root (`share/php-fpm/99-hestia-opcache-isolation.ini`),
and `/tmp` is out of the pools' open_basedir. Upstream runs every customer pool of a version in one master
(`php<ver>-fpm`, `pool.d`); here each customer has an own master per version they use, the systemd instance
`hestia-php<ver>-fpm@<user>` with its pools under `/etc/php/<ver>/fpm/users/<user>/` (#1503), so no two customers share
an OPcache or APCu, and a value a site sets for its own pool reaches only its own master. The version master keeps
only the dummy pool and stays the anchor (`PartOf`, `ReloadPropagatedFrom`, `WantedBy`): apt, ionCube and
`h-restart-web-backend` reach the customer masters through it. Socket paths are upstream's, so vhosts are unchanged.

**Why.** Isolate by trust boundary (see the system-user table). Upstream already
separated the app PHP pool (`hestiamail`) from the panel; HestiaRE keeps the split but
draws the line around the **panel** pool: `panel` runs as `hestia` and keeps `exec`
(its php.ini disables only `pcntl_*`, `share/panel-php/fpm/php.ini`), while apps and
webmail run as `caddy` to match `caddy:caddy` data ownership (fixes #234). The panel
gets `env[HESTIA]=/usr/local/hestia` as a **literal** because php-fpm wipes the master
env (a bare `$HESTIA` expands empty -> 502).

**Follow-on.**
- One `hestia` master hosts five co-tenant pools sharing **one** curated `conf.d`
  extension set built by `sbin/hestia-php-confd` - pruning an extension can break a
  co-tenant (the Roundcube `dom` 500 regression, #402; documented in
  `sbin/hestia-php-confd` header).
- "PHP pools on the box" now spans three places: `/etc/php/hestia/fpm/pool.d/*`
  (hestia/caddy), `/etc/php/<ver>/fpm/users/<user>/*` (a customer's domains + `fm-<user>`, #1503) and
  `/etc/php/<ver>/fpm/pool.d/dummy.conf`.
- Panel PHP version is switchable with rollback (`bin/h-change-sys-panel-php`);
  upstream had no analogue (fixed by the deb).
- `WEB_BACKEND=php-fpm` + `%backend_lsnr%` wiring is otherwise unchanged
  (`prepare_web_backend` in `include/domain.sh`).

---

## 3. Protected downloads: nginx `X-Accel-Redirect` -> PHP byte-streaming

**Premise correction.** It is **not** that Caddy lacks an X-Accel equivalent -
HestiaRE implements one (`@accel` in `share/panel-caddy/hestia.conf`, still used by
`web/list/rrd/image.php`). The real blocker is the **user**: Caddy's `file_server`
runs as `caddy`, which cannot read customer-owned `/backup` files; the panel FPM pool
runs as `hestia`, which owns them.

**Upstream.** PHP validates auth, then hands the file to nginx via
`X-Accel-Redirect`; the `internal;` `/backup/` location serves the bytes as
`hestiaweb`. PHP never streams (`upstream:web/download/backup/index.php` etc.).

**HestiaRE.** A shared helper `serve_download($file, $ctype, $allow_range=false)`
(`web/inc/download.php`) clears buffers and streams via an
`fopen`/`fread(8192)`/`echo`/`flush` loop guarded by `connection_aborted()`,
with optional **single**-range support (hard cap of one range, comma guard against
multi-range amplification, #443). The three handlers include it:
`backup/index.php` (range allowed - static archive), `database/index.php` and
`site/index.php` (no range - regenerated per request). X-Accel is retained **only**
for caddy-readable panel files under the web root (rrd).

**Why.** Serving customer-owned files through Caddy would require granting `caddy`
read access to customer files - the exact capability HestiaRE avoids (same rationale
as the File Manager). Streaming from the `hestia`-owned pool keeps it contained
(#441; comment at the top of `web/inc/download.php`).

**Follow-on.**
- **Backup chown flipped**: `bin/h-download-backup` gives fetched backups to `hestia` with
  the customer's group (upstream `hestiaweb:hestiaweb`) so the panel pool can read them.
- **Gzip disabled on `/download/*`** (`hestia.conf` `@encodable not path /download/*`,
  #443) - re-gzipping GB archives wastes CPU and breaks ranges.
- Panel pool `pm.max_children = 8` headroom: each download now pins a worker for the
  whole transfer (`share/panel-php/pool.d/panel.conf`, comment).
- Range/416/comma-guard logic is new panel surface that nginx previously owned.
- Traversal + impersonation hardening rides along: `basename()` guard and scoping on
  the impersonated user, not raw `$_SESSION["user"]` (#438).

---

## 4. Webmail / apps: `hestiaweb`/`hestiamail` www-data vhosts -> Caddy loopback listeners

**Premise correction.** There is **no** discrete `hestia-mail` systemd service in
either tree (`git grep hestia-mail` is empty upstream). The removed artifact is the
`hestiamail`/`hestiaweb` **system-user** model (#214) - state
it as user-model + serving-model, not a service.

**Upstream.** Webmail vhosts with a docroot at `/var/lib/roundcube` etc.; the PHP runs
on the dedicated **`hestiamail`** pool (`upstream:install/deb/php-fpm/www.conf:9`,
socket `/run/php/www.sock`), a distinct user from the `hestiaweb` panel - not a
customer `www-data` pool. (`v-add-sys-roundcube` chowns the app tree
`hestiamail:www-data`.)

**HestiaRE.** Two Caddy **loopback listeners**, each backed by a `caddy` FPM pool:
Roundcube `http://:8090 bind 127.0.0.1` -> `/run/hestia-webmail-roundcube.sock`
(`share/panel-caddy/webmail-roundcube.conf`), Tachyon `:8091`. Customer
`webmail.<domain>` vhosts become **thin reverse proxies with no docroot** that
`proxy_pass` to the loopback listener (`share/nginx/webmail/default.tpl`,
`share/apache2/webmail/default.tpl`), TLS terminating at the vhost with the
customer LE cert. Admin panel access without a customer domain is the `:8083/webmail`
route (`share/panel-caddy/apps/webmail.tpl`).

Two load-bearing Caddy subtleties: the site address is `http://:8090` + `bind
127.0.0.1` (a Host in the address would make a proxied `Host: webmail.<domain>` match
no site -> empty 200); and it is a loopback **port, not a unix socket** (OS Caddy
2.6.x can't set socket mode for the www-data proxy workers). **Tachyon is
root-mount-only** (assets hard-wired to `/tachyon/...`), so it has no `:8083`
sub-path route - only the `webmail.<domain>` path.

**Why.** App state (`/var/lib/roundcube`) is `caddy`-owned; a `www-data` pool
rendering caddy-owned state was the #234 permission bug. Running the pool as `caddy`
aligns pool user <-> data ownership <-> log dir. Ports 8090/8091 sit above the fixed
web-stack ports and below the customer FPM backend range (from 9000), so they can
never collide.

**Follow-on.**
- Customer-webserver hardening (open_basedir etc.) no longer applies to webmail - the
  trust boundary moved to the `caddy` pool.
- Webmail availability now depends on Caddy + hestia-php; if Caddy is down, all
  `webmail.<domain>` vhosts 502 even with nginx up.
- Backporting upstream `templates/mail/` changes is structurally incompatible: upstream
  `.tpl` carry docroot+fastcgi, HestiaRE `.tpl` carry `proxy_pass`. Backports
  conflict by design.

---

## 5. File Manager: FileGator (in-panel) -> TinyFileManager (per-customer process)

**Upstream.** FileGator (`upstream:bin/v-add-sys-filemanager`): a Composer/Vue app in
`$HESTIA/web/fm` running **inside the panel** as `ROOT_USER`; file access rides the
panel process, not the kernel UID. System-wide, no per-customer isolation.

**HestiaRE.** A vendored, forked single-file TinyFileManager with app-auth disabled,
in a three-layer model (#218/#419):
1. **Shared code**, one root-owned copy: `/usr/share/filemanager/fm`
   (`fm_code_install` in `include/php.sh`).
2. **Per-customer FPM pool run AS the customer**: `fm-<user>` on the customer PHP,
   `user=%user%`, `listen=/run/hestia/fm/<user>.sock`,
   `open_basedir=/usr/share/filemanager/fm:/home/%user%`, `env[FM_ROOT]=/home/%user%`
   (`share/filemanager/fpm-pool.tpl`, deployed by `bin/h-add-user-filemanager`). The
   kernel UID is the file-access boundary.
3. **Caddy `forward_auth` gate** (`share/panel-caddy/apps/filemanager.tpl`): strips
   inbound `X-Hestia-*`, calls `/fm-auth.php` on the `hestia` pool to resolve identity
   (honouring impersonation), then reverse-proxies to a secret-gated per-user loopback
   vhost on `FILE_MANAGER_PORT` (default **8092**), overwriting `Host
   fm-<user>.local` and injecting the shared `X-Hestia-FM-Auth` secret. The listener
   403s without the secret (`share/filemanager/nginx.tpl`; apache re-asserts the
   `Require expr` in both `<Directory>` and `<FilesMatch php>`, #429/#397).

**Why.** Per-customer UID isolation: a path-traversal in the app can only reach files
the customer already owns. No Composer/Node dependency. Identity is decided **only**
by `fm-auth.php`, never the client (the "§7.2 invariant").

**Follow-on.**
- Spawns **one php-fpm pool per enabled customer** (`pm=ondemand, max_children=4`);
  cost scales with enabled users, and enabling races the socket (mitigated by a 5s
  socket-wait that fails closed before writing the flag).
- The runtime enable-gate is **socket existence** (`/run/hestia/fm/<user>.sock`), not
  the `FILE_MANAGER` flag, because the low-priv `hestia` pool cannot read
  `/etc/hestia` (700). See `web/fm-auth.php` and delta 8.
- Two-flag lifecycle: system module (`h-add-sys-filemanager`, provides
  `FILE_MANAGER_PORT`) must exist before per-user enable; the edit-user toggle and the
  `/fm/` menu both gate on `FILE_MANAGER_PORT` **and** per-user `FILE_MANAGER=yes`
  (`web/templates/includes/panel.php`).
- DirectLink sharing removed (a direct URL bypasses forward_auth). Backporting upstream
  FM changes is a non-starter (different app entirely); re-vendoring is controlled via
  `share/upstream/update-web-vendor.sh`.

---

## 6. SFTP jail: static `/srv/jail` bind-mounts -> per-session `pam_namespace` tmpfs

**Upstream.** `add_chroot_jail()` (`upstream:include/main.sh:1986`) creates
`/srv/jail/$user`, `chown 0:0`, and writes a **persistent systemd `.mount` unit**
bind-mounting the real home into the jail; `v-add-user-sftp-jail` appends the user to a
growing `Match User a|b|c` sshd list and does `chown root:root /home/$user` (ownership
flip so the chroot component is root-owned). A `@reboot` cron re-seeds the dummy block.

**HestiaRE.** Group-scoped, per-session, zero persistent on-disk jail state (#413):
- `add_chroot_jail()` (`include/main.sh`) reduces to `groupadd sftp-jailed` +
  `usermod -aG sftp-jailed`; delete is `gpasswd -d`. No mounts, no sshd edits per user.
- `bin/h-add-sys-sftp-jail` installs the machinery once: a tmpfiles mountpoint
  (`/run/hestia/jail` 0755 root:root - sshd's `safely_chroot()` refuses a writable
  one), a per-session builder `share/security/hestia-jail.init` wired via
  `/etc/security/namespace.conf`, a PAM gate in `/etc/pam.d/sshd` that runs
  `pam_namespace` **only** for `sftp-jailed` members, and one static `Match Group
  sftp-jailed -> ChrootDirectory /run/hestia/jail/%u` block. Validated with `sshd -t`,
  restores sshd_config on failure.
- The init script builds the jail at `/run/hestia/jail/<user>/<real-home>` mirroring
  the **actual** passwd home (path fidelity), so one generic rule serves FTP
  sub-accounts whose home is deep under `web/<domain>` - a case native
  `ChrootDirectory` cannot handle. **Fail-closed**: `chmod 755` on the jail root is the
  last action, so any earlier failure leaves it world-writable and sshd rejects the
  session.

**Why.** Eliminate persistent jail state and the `chown root:root /home/$user`
ownership flip; rebuild the jail per login on tmpfs, leaving the real home untouched (#413).

**Follow-on.**
- **No migration** from `/srv/jail` (explicit): an in-place upgrade orphans
  `/srv/jail/*`, `.mount` units and `/etc/cron.d/hestia-sftp` - not cleaned up.
- Requires `pam_namespace` + per-session mount-namespace propagation (verified OpenSSH
  9.2-10.2 across the four distros incl. ub26 userns restriction).
- O(1) group membership replaces the O(n) `Match User` regex rewrite - no sshd restart
  per user.
- `jailbash` (interactive shell sandbox) is **shared** with upstream, only relocated
  `install/common/bubblewrap` -> `share/bubblewrap/` (#119); the shell allowlist was
  trimmed to `nologin jailbash bash sh` (`HESTIA_SHELL_ALLOWLIST` in `include/main.sh`, #412).

---

## 7. SSH `AllowUsers` co-maintenance - NEW subsystem (#412)

**Upstream.** No `AllowUsers` handling at all (`git grep AllowUsers` empty upstream).

**HestiaRE.** The installer seeds a **commented, inert** `#AllowUsers` directive plus
guidance (`sbin/h-install-hestia`); nothing is enforced until the operator
uncomments it. `manage_sshd_allowusers(add|del, user)` (`include/main.sh`)
edits only the `$user` token (comparing `${t%%@*}` so `root@ip` operator entries
survive), preserves commented/active state, applies a **lockout guard** (re-comments
rather than leave an active line with zero tokens), validates on a temp copy with
`sshd -t -f`, and reloads ssh **only if the line is active**. Hooked from
`h-add-user`, `h-delete-user`, `rebuild_user_conf` in `include/rebuild.sh` (restore path - bypasses
`h-add-user`, so without this a restored user is silently locked out), and the FTP
sub-account add/delete hooks.

**Why.** Give operators a maintained SSH allowlist without changing default behaviour
(opt-in). The `rebuild.sh` hook closes the restore gap.

**Follow-on.**
- Opt-in: no behaviour change until uncommented; once active, any account-creating path
  that bypasses these hooks locks the account out.
- **#416 seed/regex bug**: the original regex matched the guidance comment, appending
  usernames to prose. Fixed to sshd's `#?AllowUsers` form + reworded seed
  (`manage_sshd_allowusers`). Existing installs carry the mangled comment; remediation
  is to re-seed (inert, no access impact).
- **Secondary user (#1518)**: a second Linux name on a customer's uid and home, also hooked into `AllowUsers`.
  Sharing the home means sharing `~/.ssh`, so `sshd_config` carries a second managed block, `Match Group
  hestia-alias` with `AuthorizedKeysFile /etc/ssh/hestia-alias-keys/%u` (root-owned), written by
  `h-add-sys-sftp-jail` and on a box from before by `user_alias_sshd_ensure`.

---

## 8. Config locations: `$HESTIA/data` + `/etc/hestiacp` -> `/etc/hestia` (`CONF_DIR`)

**Upstream.** Mutable state lives inside the install root (`$HESTIA/data/`,
`$HESTIA/conf/`); bootstrap is `/etc/hestiacp/hestia.conf`. Update overwrites the tree.

**HestiaRE.** A single instance-config dir `/etc/hestia`, outside git, surviving
updates. `CONF_DIR="${CONF_DIR:-/etc/hestia}"` (`include/main.sh`), exported via
`seed_hestia_etc` in `include/helper.sh`. New residents that upstream lacks:

| Path | Role |
|---|---|
| `/etc/hestia/hestia.env` | bootstrap file (renamed from `hestia.conf`, #81) |
| `/etc/hestia/local.conf` | operator overrides, survive upgrades |
| `/etc/hestia/limits.conf` | `CUSTOMER_PHP_CPU_PERCENT`, seeded once and never rewritten (#212) |
| `/etc/hestia/source.conf` | hand-written and optional since #1045; the one key still read is `HESTIARE_MIRROR`, which switches the release mirror off. Nothing writes the file |
| `/etc/hestia/install.conf` | wizard recipe only, frozen after the wizard writes it (#945); live state is `hestia.conf` |
| `/etc/hestia/conf/` | panel config; `$HESTIA/conf` is now a **symlink** here (#129) |
| `/etc/hestia/{firewall,ips,queue,users}/` | moved out of `$HESTIA/data/` (#148/#154/#156) |
| `/etc/hestia/packages/` | hosting packages: instance state, panel-created; seeded from `share/hestia/packages/` at install (#663) |
| `/etc/hestia/templates/` | the operator's templates: copies of the shipped ready-made ones, own ones, overrides (#1411) |
| `/etc/hestia/.done.*` | installer idempotency sentinels |

The `$HESTIA/data/` tree is **fully dissolved**. `install/` (build-time tree) was split
into `share/` (shipped runtime assets, templates under `share/templates/`); `HESTIA_INSTALL_DIR`/
`HESTIA_COMMON_DIR` no longer exist. The `packages/` split of #119/#150 was revised in #663:
hosting packages are instance state (panel-created, restore-writable), so they live in
`/etc/hestia/packages/`, and the shipped `default`/`system.pkg` seed there from
`share/hestia/packages/` at install.

### The system key registry is read from `share/` at runtime, on purpose (#932)

`share/` ships templates and assets that are copied or rendered at install time; nothing under it
is an include path for running code - except `share/hestia/sys-keys.json`. It is the one registry of
every `hestia.conf` key with its class (`system` | `betreiber`) and default, and the repair
(`include/syshealth.sh`), the panel's config emitter (`bin/h-list-sys-config`, feeding `$_SESSION` at
every login) and the smoke read it in place through the `sysreg_*` readers in `include/main.sh`. Deliberately no copy on the
box: the copy is what drifted (`conf/defaults/system.conf` described a configuration the product had
stopped having, 43 keys behind). The condition under which a file with login-wide effect may live in
the tree is the gate: `sysreg_check` runs through `.gitea/tools/check-tree.sh` in CI on every PR, and
every reader fails loudly on a registry it cannot use, so the login refuses (503) instead of gating on
an empty set. Do not copy this pattern
for other `share/` files without the same gate.

### The model is the install scope (#639)

`WEB_SYSTEM`/`PROXY_SYSTEM` decide who serves **and** what is installed. apache-only means no
nginx package on the box - not a running nginx with no vhosts, which is what it used to be. The one
shape that needs an nginx without customer web domains is **mail-only**, and it gets one through
the model: the wizard fixes that preset to `WEB_SERVER=NGINX` for the webmail vhost and ACME
termination (`share/manifest.json`). Upstream has no equivalent - it installs both servers and
decides at render time.

### Template tree: the operator's under /etc, the shipped set under share (#219, #1411)

The templates an operator chooses and edits live in **`/etc/hestia/templates/`**, which no update writes; the shipped
set lives in `share/templates/` under the same directory names, and an update overwrites it:

| Directory | Shipped (`$TPL_SHIP`) | Operator (`$TPL_OWN`) |
|---|---|---|
| `nginx/` | nginx serves the domain itself (nginx-only): default, panel, the selection (wordpress, laravel, …) | copies of the selection, own ones, overrides |
| `proxy/` | nginx in front of apache (both): default, panel | own ones, e.g. an app proxied past apache; overrides |
| `php/` | FPM pool profiles default, small, high - nothing generated per version since #591 | copies of small and high, own ones, overrides |
| `email/` | README and samples of the notification mails (#393) | copies of both, the overrides themselves (`<name>.html`, `<lang>/<name>.html`) |
| `apache/` | the one apache vhost (both, apache-only) | none |
| `docker/<front>/` | vhosts for a docker domain, per front system (#566/#592) | none |

`share/web/` keeps what is rendered or copied but never chosen: `suspend/` (admin suspension, customer offline, per
role), `skel/`, `awstats/`, `unassigned/`, `nginx/proxy_ip.tpl`.

- **Resolution by name:** `tpl_path` (include/main.sh) takes the operator's file before the shipped one, so a file in
  `/etc` with a shipped name is an override. `default` and `panel` stay shipped and are only overridden.
- **Copies:** `tpl_seed` copies a shipped ready-made template that is missing in `/etc`, at install and after every
  update, and never overwrites. A later fix to a shipped template reaches a copy as a patch entry
  (`file_patch_pending`, see `share/updates/README.md`), which leaves the operator's edits alone.
- **The panel cannot read `/etc/hestia`** (0700): the mail overrides go through `h-open-sys-email-template`.
- **Selectable web templates exist where nginx itself serves the content.** Wherever apache serves, apache decides
  the shape - there is one apache vhost - and per-domain variance runs through switches instead (cache, http3, hsts,
  offline, docker). In the both model the choice is the proxy template. A form renders the select only where
  something is selectable (#644).
- **The role picks the directory, not the service name.** In the both model nginx is the proxy and renders
  `proxy/default.tpl`; in nginx-only the same service is the web role and renders `nginx/default.tpl`. Both files
  are called `default` and are not interchangeable - `web_template_file` in `include/domain.sh` is the only place
  that decides, and validators and renderer both go through it.

Upstream keeps one flat `templates/web/<service>/<backend>/` tree with every variant
selectable, including the mod_php-era apache ones.

**Why.** Separate mutable instance state from the git-managed code tree so a tarball
extraction into `/usr/local/hestia` never clobbers config or user data. The install
root stays `/usr/local/hestia`; the only per-command change was
`source /etc/hestiacp/hestia.conf` -> `source /etc/hestia/hestia.env`.

**Follow-on.**
- `/etc/hestia` is `700 root:root`: the unprivileged `hestia` user **cannot read it**,
  so any gate that must be visible to `hestia` uses structural truth (e.g. FM socket
  existence), not a config flag (delta 5).
- `$HESTIA/conf` is a **symlink**: code that stats/replaces the dir itself must respect
  it; `sed -i` on files within is safe.
- Nothing may assume `$HESTIA/data/...`, `HESTIA_INSTALL_DIR`, or `HESTIA_COMMON_DIR`
  exists. Version/upgrade pins live in `share/manifest.json`, not
  `install/upgrade/versions/`.

---

## 9. Permanent removals as structural gaps

These are settled decisions (README "Deliberate omissions", registry `CODEMAP.json` `removed`),
**never** to be reintroduced. Each leaves a plumbing gap future work must respect.

| Removed | Was | Gap to respect |
|---|---|---|
| **bind9 / DNS** (#58/#283) | ~50 `*-dns-*` commands, `templates/dns`, `edit_dns` page | No DNS zone-management code path. DNS is external/managed. Only `h-list-mail-domain-dkim-dns` kept - it formats mail-stack data for somebody else's DNS. Since #1307/#1308 the DNS tab and `h-list-dns-zones`/`h-list-dns-zone` list the records HestiaRE needs per zone at an external provider; since #1332/#1333 a provider account (InterNetX AutoDNS, Porkbun since #1447) compares a zone against them and writes one section after a preview (`include/dns-provider.sh`, drivers in `include/dns-providers/`), still without a zone server of our own; `templates/dns` and the zone files stay gone. The last leftovers went in #619: `DNSTPL`, the package fields (`DNS_TEMPLATE`/`DNS_DOMAINS`/`DNS_RECORDS`/`NS`), the `U_DNS_*` counters and `h-list-user-ns`. The firewall seed keeps the original rule ids, so **6 and 7 are absent** where upstream opens port 53 - a gap, not a missing rule. Renumbering would move every later rule, and a firewall rule id is its precedence. |
| **REST API** (#146) | `v-*-api-*`, web API endpoint, key auth | No programmatic surface. Entry points are the panel UI and `h-*` CLI only; integrations shell out to `h-*`. |
| **Web Terminal** (#59) | node sidecar service, `list_terminal` page, `/_shell/` | No browser->shell bridge; `/_shell/` absent by design. Operators use SSH. Closed GHSA-gh6f. |
| **`v-*` command names** (#22/#1176) | the HestiaCP CLI, kept as 421 symlinks to `h-*` | Every command is `h-*` only, with HestiaCP's arguments. Scripts written against HestiaCP call `h-*` or bring their own aliases. A HestiaCP archive from before 1.9 can carry the old system cron jobs (`sudo /usr/local/hestia/bin/v-...`); the restore names them in its log and leaves them failing rather than rewriting them into a second set of system jobs. |
| **vsftpd** (#213) | `install/deb/vsftpd` | FTP is **ProFTPd only** (`share/proftpd/`); `FTP_SYSTEM` must not branch on vsftpd. |
| **SpamAssassin / spamd** (#284) | spamd config + panel spam-editor | **rspamd is the sole filter**; `ANTISPAM_SYSTEM` has no spamassassin branch. Config targets `/etc/rspamd/`. |
| **Software Installer** (#56) | webapp catalog, Node build chain | No one-click app-install surface. wp-cli is installed system-wide and pinned, composer is a system-wide addon; there is no panel installer to extend, and no per-user copy either (#1251): `v-add-user-wp-cli`/`v-add-user-composer` have no `h-*` counterpart. |

---

## 10. Build / release: `.deb` + apt repo -> source tarball + CI

**Upstream.** Versioned Debian `.deb` packages (incl. compiled binaries) served from a
custom apt repository.

**HestiaRE.** No packages, no binaries - source only (README "A completely different build & release process"): a `v*` git
tag triggers CI (`.github/workflows/release.yml`), which compares the committed `VERSION`
against the tag and packs the tree into one `hestiare-<version>.tar.gz` plus its `.sha256`;
`install.sh` fetches + extracts it into `/usr/local/hestia` and hands off to the wizard ->
`sbin/h-install-hestia`. There are no channels (#1045): the version a box follows is
`RELEASE_BRANCH`, and the only source override is the fetch override `HESTIA_RELEASE_URL`,
which replaces the download and nothing else. The release actually runs on the public
GitHub mirror (Gitea has no release workflow); see `project-release-github-mirror` in
memory for the full Gitea-release -> mirror -> GitHub chain. No compiled artifact, no
private repo, no build toolchain on target (the earlier `just`/Make dependency was
removed - pure bash).

**Follow-on.** `VERSION` is committed in the tree before the tag, and CI only compares it. Upstream update tooling
keyed on deb package names does not apply. The panel and its PHP are OS/Sury packages + local
wrappers (deltas 1-2), so there is no `hestia-nginx`/`hestia-php` deb to update.

**Updating follows from that** (#949, delta 15 below): with no packages there is nothing for
`apt upgrade` to do, so an update is the same tarball again, unpacked over the tree, plus a list of
things a box has to catch up on beyond the files. `docs/update.md` is the operator's view.

**The docs ship with the tree** (#1390). Upstream's `docs/` is the source of its VitePress website, published on its
own. Ours holds the operator docs (backup, update, install recovery, the Docker model) and goes into the tarball, so a
box carries them under `/usr/local/hestia/docs/`. The developer references (`PATHS.md`, this file, `CODEMAP.json`)
stay in the repository root and out of the tarball.

---

## 11. Shared bash libraries: `func/` -> `include/`

**Upstream.** `func/` holds the sourced shell libraries, plus a `func/internal/`
subdirectory for the two PHP helpers it shells out to.

**HestiaRE.** One flat `include/`. The `internal/` subdirectory is gone.

**Why.** The directory holds sourced libraries - constants, path anchors, `source_conf`,
whole subsystems like the nftables renderer - not only functions, so `func/` named a
part for the whole. `internal/` promised a boundary nothing enforces: every file in
there is exactly as internal as the rest.

**Follow-on.** Two of these are easy to miss because nothing fails loudly when they are
wrong - they just make a check look at less:

| Anchor | What breaks if it still says `func/` |
|---|---|
| `is_shell()` in `.gitea/tools/lint-shell.sh` | The regex decides which paths are shell at all. Stale = 18 libraries silently drop out of both lint tiers and the gate stays green on less. |
| The shell block of `.editorconfig` | The `shfmt` formatting contract is matched by glob; stale = the libraries lose their tab/indent rules. |

Everything else is a plain path rewrite: `$HESTIA/include/*`, the `# shellcheck source=`
directives, and `install.sh`'s bootstrap `${INSTALL_DIR}/include/`. `web/` never
referenced the directory at all. No runtime migration exists or is needed - an update
unpacks the tree over the old one without removing, so an updated box would keep a stale `func/`
that nothing sources; per the no-migration-before-v1 rule the answer is a reinstall, not a shim.
Deleting is always an explicit manifest entry, never derived from a comparison with the tarball.

**By topic, not one file per helper (#1590).** 18 shell files instead of 36: the small ones went into the large ones
by topic (`mail.sh` = sieve, autoreply and forward; `php.sh` = customer FPM, the CPU cap, ionCube and the file
manager; the DNS drivers into `dns-provider.sh`). Three places load a part without `main.sh` and decide where it
sits: the command help opens `main.sh` and answers `--help` before anything root-only runs, the login-name and
port rules sit in `helper.sh` because the install wizard reads them before `main.sh` can run, and `php.sh` stays
loadable on its own for the CPU-cap unit. The old files leave a box through the `0.46` `path_delete` entries;
until those run, `upd_act_function_call` takes the newest file that defines a function, never a dropped one.

## 12. Backup storage: flat `/backup` (0755) -> per-customer folders (0711/0750)

**Upstream.** Every archive of every customer sits flat in `/backup` at 0755: any local
system user can enumerate customer names, backup dates and sizes.

**HestiaRE.** `/backup` is 0711 and holds one folder per customer
(`/backup/$user/$user.<date>.tar`, 0750 `hestia:$user`); the run log lives inside. The flat
level remains only as the hand-off spot for a migration archive an operator drops in by
hand, plus `server.<stamp>.tar` for box state (`h-backup-server`, #710) - `server` is a
reserved login name for that reason. Records keep bare basenames, so the backup FORMAT is
untouched and bidirectional compatibility holds: a HestiaCP archive placed at the hand-off
spot restores, and our archives restore there (#789). A restore that creates the account applies the
name rules of `h-add-user`, reserved names included, so an archive of an account named `server` is refused
rather than colliding (#1176).

**Why.** Path privacy and one rights picture per customer. One resolver in
`include/backup.sh` (`backup_archive_path`) carries the two-place rule and the symlink
containment for every reader, CLI and panel.

---

## 13. Resource limits: per-user cgroup switch -> one slice for customer PHP (#212)

**Upstream.** `RESOURCES_LIMIT` turns on per-package `CPU_QUOTA`, `CPU_QUOTA_PERIOD`,
`MEMORY_LIMIT` and `SWAP_LIMIT`, applied with `systemctl set-property` on
`user-<uid>.slice`. That slice holds the logind session - ssh and cron. php-fpm workers
belong to the FPM service slice and never enter it (upstream #4659), so on a hosting box
the switch limits everything except the load it exists for.

**HestiaRE.** The switch, the four package fields and the three `*-cgroups` commands are
gone. In their place one system protection: every customer php-fpm master runs in
`hestia-customer-php.slice`, capped at `CUSTOMER_PHP_CPU_PERCENT` of the whole machine
(`/etc/hestia/limits.conf`, default 75). It caps the customers TOGETHER against the rest of
the box - panel, mail, database and ssh keep their share; it does not separate customers
from each other. The panel PHP is a separate master and stays outside; the per-user
filemanager pools live in the customer master and are inside. The docker cap
(`DOCKER_LIMIT` on the companion slice) is unaffected and does work, because rootless
docker really does live in that user's manager.

**Why the value is computed at boot.** systemd counts `CPUQuota` per core, so a share of
the machine has to be multiplied by `nproc --all`; a unit file can neither compute nor read
a value from an arbitrary path. `hestia-customer-php-limit.service` does the arithmetic and
applies it with `set-property --runtime`, so nothing absolute is left on disk and a box that
gains cores grows its cap on the next boot.

**A failure of the boot step is not "fail-open".** The script never blocks a boot, but what
survives is the slice unit's fixed `CPUQuota=200%` - barely a limit on two cores, a hard sixth of
the machine on sixteen. Never uncapped, but arbitrary; `h-check-sys-smoke` therefore reports the
value read from `cpu.max`, not the one intended in the config file.

**The failure mode moves, and that is the trade.** Under overload the box stays responsive
and the customer sites answer 502 instead - which on first sight looks like an FPM fault,
not a limit doing its job. Throttled requests also take longer, so they hit
`request_terminate_timeout` sooner than before.

## 14. IPv6: a family per field, not a parallel world (#602)

**Upstream.** `IP6` sits in the web record and is never filled. One `%ip%` reaches the templates,
which concatenate `%ip%:%port%`, and the firewall keeps an ip6tables world beside the iptables one.
The open upstream PR for v6 (#5490) injects a second listen line with `sed` AFTER rendering, bakes
the brackets into `%ip%`, and gates the whole feature on an `IPV6_SUPPORT` flag.

**HestiaRE.** Each field carries one family and says so. The IP object stays one file per address:
for a v6 `NETMASK` holds the PREFIX LENGTH and `NAT` is always empty, because NAT is a v4 concept -
`h-change-sys-ip-nat` refuses a v6 object outright. The family is decided by CONTENT (`ip_family`),
never by a path or a flag, and a v6 is canonicalised at the door (`ip6_canonical`, RFC 5952) so two
spellings cannot become two objects. In the web record `IP` is the v4 and `IP6` the v6; either may
be empty, at least one is set. That is why `get_user_ip` yields the v4 SLOT or nothing: its nine
callers all write the result into an `IP` field or a `%ip%` listen line, both v4-shaped. An empty
`IP6` means "take the default v6" and a rebuild fills it in, so the per-domain opt-out is a value of
its own: `IP6='none'`, refused on a domain without a v4.

**One renderer, no post-processing.** `web_render_template` substitutes `%ip6%` RAW - the brackets
are template text (`listen [%ip6%]:443`), because that is where the reader sees them. A repeatable
line whose family placeholder is unfilled is DELETED before substitution, which is how a v4-only
domain loses its v6 lines and a v6-only domain its v4 lines. Structure-carrying lines cannot be
deleted, so they get resolved tokens instead: `%vhost%` for the apache `<VirtualHost>` tag (all
families in one tag) and `%backend_addr%` for the nginx-to-apache hop.

**No `IPV6_SUPPORT` switch.** The family lage is MEASURED, never configured: the installer derives
loopback lists from `/proc/net/if_inet6`, the resolver harvest keeps what `resolv.conf` names, and
`h-change-sys-hostname` derives the `::1` record the same way (and removes it again where the
kernel lost v6). The firewall invariant from #495 holds mirrored: nothing may REQUIRE v6 - a box
booted with `ipv6.disable=1` installs and runs, and the v4-only fleet is the regression reference.

**No migration run.** A v6 that appears on a box is adopted by NEW domains at once and by existing
ones at their next rebuild - deliberately, because a fleet-wide rewrite of live vhosts buys less
than it risks. A box therefore carries a mixed state for a while, and that is the accepted cost.

**Bootstrap is the one place a second host appears.** `github.com` has no AAAA, so a v6-only box
cannot reach a release at all; `install.sh` and the updater retry through the release mirror
(`hestiare.com`, routes `/api` and `/raw`), which serves the same repo. It is a retry of one
source, not a second trust anchor: the extracted tree is checked against the tag that was asked
for, and the foreign assets that also travel that way (wp-cli, Tachyon, the ionCube loaders under
`/ioncube`) verify against their manifest sha256.

**Deliberately v4.** The per-user docker model lives in `127.20.0.0/16` on the loopback, as do the
file manager, webmail and stub_status listeners. They work unchanged on a v6-only box, there is
nothing to reach them from outside, and a second family would only add a surface to guard.

---

## 15. Updating: apt upgrade + package migrations -> tarball + a derived list (#949)

**Upstream.** `apt update && apt upgrade` pulls new `hestia-*` packages; the packages' own
maintainer scripts carry whatever has to be migrated, and a branch name (`release`, `beta`, `main`)
selects which stream a box follows.

**HestiaRE.** There are no packages and no streams. `hestia update` runs `update.sh`, which asks the
source for the tag this box should run (`RELEASE_BRANCH`: the newest, or a `vX.Y` pin), fetches the
tarball, verifies it against the published sha256, secures the install tree into one run directory
under `/root`, unpacks the release over the tree, **derives** the list from the new tree plus this
box's state, and hands that list to `sbin/h-update-hestia`. What cannot be expressed as "the file is
simply newer" lives in `share/updates/`, one JSON per release, where an entry is data and never
shell.

Three properties carry the whole design:

- **The list is derived, not recorded.** Every run asks the conditions again, so a repetition after
  a failed run converges instead of replaying what already happened. No state file says what is done.
- **The point of no return is drawn when it is reached.** Reversible entries run first; the moment
  the first irreversible one comes up, a marker lands in the run directory and the rollback script
  refuses from there. Before it, tree, panel config and every declared path come back.
- **A stopped run is visible by construction.** The tree carries the new version before the plan
  runs, the status version only after it is done, so the difference is the signal and the smoke says
  so.
- **There is a floor and no reverse gear.** `UPDATE_MIN_VERSION` is `v0.35`: a box below it is
  reinstalled rather than updated, so the derivation never has to reason about a state it cannot
  read. A target older than the installed tree is refused too. The
  floor is compared against the tree version, never the status, because a run that unpacked but has
  not finished carries an older status on purpose and has to stay able to finish.

**Follow-on.** The self-update is part of the same question: `update.sh` ships inside the tarball, so
"is there a newer updater" is answered by the same query as "is there a newer release", and the
handover happens once, before anything on the box changes. Retention is unlimited on purpose; a
cleaner with write access to the install tree would be the opposite of what the artefact guards are
for. For the same reason the manifests at or below the floor left the tree once (#1339) without an entry
that deletes them on a box: they stay there, unread, and check-tree keeps watching what they shipped by reading
them from the history.

## 16. Local mail delivery: a `dovecot-lda` pipe -> dovecot LMTP (#596)

**Upstream.** exim hands a local message to dovecot by running `dovecot-lda` as a pipe transport.
A pipe carries a command line, and exim refuses `$local_part` in one because it is tainted, so the
envelope recipient cannot travel with the message. Plus-subaddressing can then only be faked in a
header, which sieve cannot filter on.

**HestiaRE.** With sieve, part of the mail block since #1337, exim speaks **LMTP** to dovecot over a unix socket. The protocol
carries the envelope recipient, so `local_part_suffix = +*` on the routers delivers `john+tag` to
`john` while the suffix survives all the way into sieve as `envelope :detail`. Two translation
layers fall away with the pipe: `-e` and `return_fail_output` existed only to turn an exit code into
a deferral, and LMTP answers `452` natively. Since #1337 stage 2 every clean mail goes this way; only
spam still writes `.Spam` directly, so customer rules never see it.

**Follow-on.** The template lives outside the install tree and the operator may have edited it, so an
update patches it rather than copying over it, and recompiles `config.autogenerated` afterwards
because exim reads that file and not the template. This is what `file_patch_pending` exists for
(delta 15).

A full mailbox no longer gets that far (#1337 stage 3): `acl_check_rcpt` asks dovecot's quota-status and refuses it
with `552` in the session, where upstream accepts and bounces after the retry time. An alias with one target in its
own domain is asked for that account; a list and the catch-all are not. The LMTP `452` stays for a message
that does not fit into a nearly full mailbox, and for a forward-only account, which the check leaves out.

## 17. Out-of-office notice: an exim file -> the mailbox's Sieve script (#784)

**Upstream.** The panel writes `autoreply.$account.msg` and an exim router answers from it, whatever
the mailbox's Sieve script does. With a webmail vacation rule on top, a sender gets two answers, and
the panel never shows what the customer set in the webmail.

**HestiaRE.** With sieve, the panel writes the vacation rule into the mailbox's active script
(`include/mail.sh`, the parser and writer in `include/vacation.php`), in the format of the webmail
that owns the script (Roundcube or Tachyon). A hand-written script or one with more than one vacation rule
is read and never written. exim no longer answers at all since #1337 stage 2: its router and transport
are gone, and the panel refuses an autoreply on a box without sieve.

**Follow-on.**
- Which side answers keys on the exim FILE, never on the record: the record stays `AUTOREPLY='yes'` when
  the customer switches the notice off in the webmail.
- Installing sieve (the installer with mail, the update on a box without it) moves notices across, and the
  update that drops exim's half moves any it still finds first; a restore from an older backup converts
  them, and a backup carries the notice as the exim file, the form HestiaCP reads.
- `vacation.php` mirrors the webmail's own writer (Tachyon's `sieve.js`), so a new Tachyon pin means
  checking `sieve.js` against it before the bump.


## 18. Panel translations: 42 compiled catalogs -> eight languages from text sources (#1160)

**Upstream.** 42 languages ship as compiled `hestiacp.mo` beside a `hestiacp.pot`, with no `.po` in the
tree and two helper scripts (`hst_scan_i18n.sh`, `hst_convert_po2mo.sh`) whose glob never expanded. Most
catalogs cover a third of HestiaRE's panel or less.

**HestiaRE.** Eight languages: en and de maintained, nl fr es pt da ru filled once, best effort. Each
is `web/locale/<l>/LC_MESSAGES/hestia.po` beside its `hestia.mo`, under the gettext domain `hestia`.
`.gitea/tools/i18n.sh` derives the template from the code and keeps template, sources and compiled
catalogs in step; its `check` holds German complete. It runs locally, the runner has no gettext.

**Follow-on.**
- An update deletes the dropped catalogs and those of the old domain (the overlay never deletes), and
  moves every account on a dropped language to en; a restore does the same with a note.
- glibc 2.39+ ignores `LANGUAGE` under `C.UTF-8`, so the panel asks for `en_US.UTF-8` first, and install
  and update generate it (#1157). The system locale itself belongs to the admin: the wizard offers it
  once and the panel default follows it where a catalog exists (#1164); an update never touches it.
- A translation reaches JavaScript through `json_encode()`, never inside a quoted string: an apostrophe
  ended the string and took the Alpine store with it.

## 19. Database users: one per database -> a user shared or doubled (#725)

**Upstream.** Each database record carries one `DBUSER` with its `MD5`, and the user belongs to that
database alone. Names are server-wide while the customer prefix does not keep them apart, so
customer `a` with user `b_x` and customer `a_b` with user `x` meet in `a_b_x`.

**HestiaRE.** A customer's databases may share a user, and a database may carry a second one
(`DBUSER_SECOND`, `MD5_SECOND`, `DBUSER_SECOND_RO` for `SELECT, SHOW VIEW`). The hash lives only in
the record that created the user; every other record on it has an empty hash and gets grants. An
empty DBPASS means reuse. A name another customer or the server already has is refused.

**Follow-on.**
- The record holding the hash cannot be deleted or moved while another database still uses the user.
- A restore keeps a password that a record outside the restore still holds, and fails red when a
  database's user arrives nowhere.
- Suspend, unsuspend and rebuild act per slot; the rebuild reads `SUSPENDED` from the record, since the
  host connection overwrites it.

---

## 20. Mail login: the address only -> a second login name (#1238)

**Upstream.** dovecot authenticates a mailbox by its full address against the domain's
`/etc/exim4/domains/<d>/passwd`, and exim's SMTP auth asks dovecot. There is no other name to log in with.

**HestiaRE.** On dovecot 2.4 a first passdb reads `/etc/dovecot/login-aliases`, a passwd-file the admin
keeps by hand (`share/dovecot/2.4/conf.d/auth-passwdfile.conf.ext`). It only renames an alias without `@`
to its address; the domain's passdb behind it still checks the password. exim takes the translated name,
so rate limits, fail2ban and the password grace see the address, never the alias.

**Follow-on.**
- No record, no panel, no backup: the file is box configuration. Moving a mailbox to another box leaves
  its alias behind.
- `result_success = continue-fail` is the guard: a `nopassword` line in the file would otherwise let any
  password through.
- The installer's `chown -R` over `/etc/dovecot*` would take the file's group, so
  `dovecot_login_aliases_ensure` (`include/helper.sh`) restores owner and mode; an update patches the conf
  rather than copying it, since the operator may have edited it. dovecot 2.3 gets nothing.

---

## 21. Domain names: `mail.<d>` free for anyone -> reserved for the mail domain (#1246)

**Upstream.** A web domain `mail.<d>` may sit beside the mail domain `<d>`. Both then use the
certificate name `mail.<d>` and the nginx server name `mail.<d>`: the mail certificate replaces the web
domain's, nginx answers for only one, and the mail renewal can read the web certificate.

**HestiaRE.** The pair is refused instead of mended at each site. `is_mail_web_pair_free`
(`include/domain.sh`, called from `is_domain_new`) rejects a web domain or alias `mail.<d>` or
`<WEBMAIL_ALIAS>.<d>` while the mail domain `<d>` exists on any account, and the mail domain while such a
web name exists.

**Follow-on.**
- A restore that would create the pair stops before it writes anything (`restore_pair_conflict` in
  `include/backup.sh`); the restic restores do the same, and a full restore deletes an account it created.
- The installer only warns when the hostname itself is `mail.<d>`: the default domain is the hostname.
- The smoke run reports a pair that predates the guard (`check_mail_web_pairs`).
- A HestiaCP archive carrying the pair does not restore here unchanged; that is the price of the guard.

---

## 22. Package updates of the box: whatever the image ships -> unattended-upgrades, always on (#1292)

**Upstream.** The installer relies on the base image for unattended-upgrades, so a Debian box without it gets no
automatic updates at all, and since 1.10.6 it adds origin files for every external repo it uses (hosted PHP,
nginx.org, MariaDB, Node.js, PostgreSQL, Sury's Apache). A package whose update changes an edited conffile is
skipped by unattended-upgrades in silence.

**HestiaRE.** The installer installs unattended-upgrades and switches it on, because Debian's installer stores it as
off when no update policy was picked (`unattended_upgrades_preseed`, `include/helper.sh`). The distribution's own
origins stay as shipped; the one external origin is Sury PHP (`60unattended-upgrades-hestia-php`, written by
`add_sury_repo` with the repo). The nginx.org and MariaDB repos stay manual. `60hestia-keep-conffiles` passes
`--force-confdef --force-confold` to every apt run, so an edited conffile stays and the package's version lands as
`.dpkg-dist`, the answer N, instead of the package staying behind. The v0.32 update brought all three to the boxes
installed before.

## 23. Failed forwards: a bounce to the sender -> a bounce into devnull (#1336)

**Upstream.** A forward or catch-all to an external address is an exim redirect, and when the target refuses, the
bounce goes to the envelope sender. In spam that sender is forged, so a forwarding box sends backscatter.

**HestiaRE.** A first router `forward_errors` accepts `bounce@forward-errors.invalid` into devnull, and the
`aliases` and `catchall` routers set `errors_to` to it when their target list holds an external address. Local
targets keep the real sender, which a vacation answers. Since forwards moved into Sieve (delta 24) this is the
fallback for the forwards exim still holds.

## 24. Forwards: exim's alias router -> a redirect in the mailbox's Sieve script (#1337)

**Upstream.** A forward is a line in the domain's `aliases`, and exim redirects in the routing stage, after the SMTP
session. A target that refuses bounces to the envelope sender, spam is forwarded like any other mail, and a filter
the customer sets in the webmail never sees the forward. A catch-all may point anywhere, outside the domain included.

**HestiaRE.** The panel writes the forward as one rule in the mailbox's active Sieve script, in the format of the
webmail that owns it (`include/mail.sh`, the reader and writer in `include/forward.php`, the parser it shares with
the vacation in `include/sieve-rules.php`). The redirect leaves from the mailbox, so a refusal comes back there;
spam stays in `.Spam`, or is dropped for forward-only. exim keeps a forward only where Sieve cannot hold it:
`:blackhole:`, a script the webmail does not manage, a template from before v0.35. Never both, the target would
get every mail twice. A catch-all goes to an account of its own domain only.

**Follow-on.**
- The script is the truth: `FWD` and `FWD_ONLY` in the record follow it before a backup, and the listers read it
  live (`FWD_SOURCE`), so a change in the webmail shows in the panel.
- Four targets at most; dovecot's `sieve_max_redirects` is 8, which leaves room for the customer's own filters.
- A forward-only mailbox keeps the bounces of its failed forwards, and `h-delete-mail-forward-bounces` deletes them
  daily once they are 7 days old.
- Mail from Sieve passes exim's `acl_not_smtp`: on dovecot 2.4 it comes as root and skips the websites' limit, on
  2.3 it comes as the mailbox owner and counts per customer.

## 25. PostgreSQL socket login: peer -> a password (#1391)

**Upstream.** PostgreSQL keeps Debian's `pg_hba.conf`: `local all all peer` on the socket, a password over
`127.0.0.1` only. A Hestia role (`<user>_<db>`) is never an OS user, so it can log in over TCP and nowhere else.

**HestiaRE.** The default socket line becomes `scram-sha-256` (`pgsql_hba_local_password` in `include/db.sh`, from
`h-add-sys-postgresql` and the 0.36 entry `pgsql-socket-password`), because a customer's container has no TCP path to
the host's loopback (rootlesskit `--disable-host-loopback`, see `docs/docker.md`) and mounts
`/run/postgresql` instead, as it mounts `/run/mysqld` for MariaDB. `local all postgres peer` stays above it, and the
switch requires it, so `sudo -u postgres psql` keeps working.

**Follow-on.**
- Only the exact Debian default line is replaced; a line changed by hand stays and is named.
- The switch is checked against `pg_hba_file_rules` before the reload and rolled back if the file does not parse.
  It cannot see the order of lines: someone who swapped the two Debian lines by hand locks `postgres` out (known,
  left on purpose).
- A role still carrying an md5 hash logs in over neither path; it needs a new password.

## Known inconsistencies (flagged, not yet resolved)

- Per-domain backup special-cases per-domain backend tpls (`h-backup-user`), but the FM
  pool and the panel pools are outside the per-user domain backup path (delta 2/5).
