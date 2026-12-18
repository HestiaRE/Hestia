# backup.md - backing up and restoring a customer

> `PATHS.md` has the filesystem layout, `STRUCTURE.md` why it diverges from HestiaCP,
> `CODEMAP.json` which file does what, `docs/update.md` how a box gets a new release.
> **This file is the operator's view:** what the backup subsystem promises, what it does
> not, and which command to reach for.

**Living doc.** A change to modes, retention, paths or the panel flow updates this file
in the same PR.

---

## What this is not

Two limits, stated first because everything else reads differently without them.

**No backup here is meant to survive the loss of the server.** Not full, not
differential, not restic. Archives live on the same box unless a remote target is
configured, and the restic key lives beside the repository. What these backups protect
against is a customer breaking their own site, a bad deploy, a deleted mailbox - not a
burnt datacentre. Plan disaster recovery separately.

**restic's encryption is not a promise we make.** restic cannot write an unencrypted
repository, so encryption is a property of the tool, not a feature of this product. It
is not advertised, and no threat model rests on it.

---

## One customer, one mode

`BACKUPS_MODE` in the customer's package is the single truth. Three values, mutually
exclusive:

| mode | what a run produces |
|---|---|
| `full` (default) | one tar per run, everything in it |
| `diff` | web and mail members rebuilt against the newest full archive; the rest whole |
| `restic` | a snapshot in the customer's repository, plus a metadata package beside it |

The nightly cron runs `h-backup-users` once (`10 05 * * *`), and the customer's mode
picks the runner. A customer set to `restic` on a box without the addon gets an archive
backup and a warning in the log - not a silent skip at five in the morning.

In `diff` mode a run writes a new full archive, which starts a new set, in three cases:

- no base is reachable, or its map cannot be read;
- the newest full is older than 14 days (`BACKUP_DIFF_MAX_AGE`): every diff of a set
  depends on that one file, so its age is a risk limit;
- the web and mail members as a diff would still be 50 % or more of their full size
  (`BACKUP_DIFF_RUN_PCT`), measured after building.

There is no calendar: a quiet customer gets a full every two weeks, a busy one more often.
Within a run, each member is written as a diff only if that saves at least half
(`BACKUP_DIFF_MEMBER_PCT`).

`BACKUP_INCREMENTAL` in `hestia.conf` is the server-side switch and means exactly
"restic is installed and a repository is configured". It does not select a mode.

---

## Where things live

```
/backup/                       0711 - names are not enumerable
/backup/$user/                 0750 hestia:$user - the customer's archives and run log
/backup/$user/$user.<stamp>.tar
/backup/$user/$user.log
/backup/$user/$user.<stamp>.meta.tgz    restic only: the readable metadata package
/backup/<repo>/$user/                   restic only: one repository per customer
/backup/restic-stage.$user/             restic only, during a run: meta/ and dumps/ (BACKUP_TEMP if set)
```

A hand-placed migration archive may also lie **flat in `/backup/`**. Those two places
are the only ones, `backup_archive_path` is the only resolver of them, symlinks are
refused, and every message names which of the two it found.

`/backup/$user/` stays when a customer is deleted: **by default, deleting a customer keeps
their backups.** `h-delete-user USER '' yes`, or the checkbox in the panel's delete dialog,
takes them along: every archive on every transport (a remote one best effort), the restic
repository and the folder. What stays is named in the system log. A remote restic
repository is never deleted this way; for restic there is also the explicit way out, below.

---

## Retention, and what protects a file

Rotation counts **sets**, not files: a differential archive belongs to the set of its
base, and a base is kept as long as any kept archive names it. With `BACKUPS='3'` a diff customer
keeps three sets: the oldest point lies four to six weeks back for a quiet customer, as the
oldest set goes when the fourth begins. With `BACKUPS='1'` the depth is a saw tooth between
one and fourteen days.

- The package's `BACKUPS` is what the local rotation keeps.
- Each remote target may keep more, via its own `BACKUPS_KEEP` (empty means mirror the
  package). A keep of 0 is refused by name - "retain nothing" is not a retention setting.
- The **record outlives the file**: record retention follows the longest keep anywhere,
  so a customer can still schedule a restore of something only a remote holds. The
  listers mark those `LOCAL='no'`.

Three things protect a file from the rotation:

- **It lies flat in `/backup/`.** The rotation only enumerates `/backup/$user/`, so a
  flat archive is structurally out of reach.
- **Its record says `ADOPTED='yes'`.** Adopted names are subtracted from the rotation
  list, and `h-delete-user-backup` forgets the record without deleting the file.
- **Its record says `PROTECTED='yes'`.** The customer kept it on purpose (below).

### Protected backups

A protected archive stays until it is deleted or handed back to the rotation, in every
place that holds it, local and remote. It holds one of the package's `BACKUPS` slots, so
the rotation of each place keeps that many fewer automatic sets. One slot always stays with
the automatic run: a package with `BACKUPS='3'` allows two protected archives, one with
`BACKUPS='1'` none. A restic customer's archives have no automatic run, so there all slots
count.

```
h-change-user-backup-protection $user $archive yes|no
```

- **Create Backup** in the panel protects the new archive while a slot is free; without one
  it goes into the rotation and the run log says so. `h-backup-user USER NOTIFY EXPORT
  PROTECT` takes `yes` (refuse without a slot), `no` or `auto` (the panel's behaviour).
- A protected archive is always full: a differential one needs its base, which the rotation
  may take, so protecting one is refused and a protected run never writes a diff.
- A protected archive is never the base of a differential run: deleting it on purpose would
  strand every diff built on it.
- Protecting a full that already has diffs protects the full alone. Its diffs rotate on as a
  set of their own and count as an automatic one.
- An update that turns exports into protected archives takes their slots from the automatic
  run: `BACKUPS='3'` with two exports keeps one automatic set afterwards.
- With no slot free, protecting refuses and names the protected archives. Nothing is ever
  unprotected to make room.
- Lowering a package's `BACKUPS` below what is protected keeps the protected archives; the
  rotation then keeps a single automatic set.

An archive inside `/backup/$user/` with **no record** has neither protection: it counts
as its own set, so with `BACKUPS='1'` the next run removes it.

---

## Adoption

A hand-placed archive is unknown until someone names it:

```
h-add-user-backup $user $archive
```

The archive is probed and every record field derived from its **contents** - domains,
databases, cron, user directories, web and proxy system. There is no version field and
no marker; a foreign archive is recognised by its features. Vesta archives are refused
by name.

A restore adopts by itself: `h-restore-user` calls the same command at the end whenever
no record names the archive it read. Restoring from something is the clearest statement
that it is wanted.

There is **no discovery**: nothing lists what is lying around in `/backup/` unadopted.
You need the filename.

---

## Remote targets

```
h-add-backup-host  sftp|ftp|rclone HOST USER PASS [PATH] [PORT] [KEEP]
h-delete-backup-host TYPE
h-list-backup-host
```

A remote target is a first-class source, not an emergency copy. Download and restore walk
**every** configured transport until the file has actually arrived - success is measured
on the content, never on an exit code, because the upload pipelines discard theirs.

A differential archive only needs its base to be **reachable**: locally, or on a
configured target's fresh listing. A run whose base is reachable nowhere says so and
writes a full backup instead.

---

## restic mode

An addon: `h-add-sys-restic` / `h-delete-sys-restic`. Selectable as a package value only
when the addon is present **and** a repository target is configured
(`h-add-backup-host-restic`).

**One repository per customer.** A shared repository would deduplicate across customers,
but only with a shared key - and then every customer could read every backup.

**The metadata package is readable without restic.** Beside each snapshot lies
`$user.<stamp>.meta.tgz` (0640 hestia:hestia) holding the records, SSL, PAM material, the
exclusion list and a copy of the repository key. Without restic and without the key it
stays knowable what a customer had.

**One stage per run**, `/backup/restic-stage.$user/` (root, 0700), gone when the run ends:
`meta/` becomes the package, `dumps/` holds the database dumps and goes into the repository
as the snapshot's second path beside the home. Outside the home, because the customer owns it and
could swap a directory there before restic reads it, and the restore imports a dump with the
admin account; the restore takes the dumps from the path the snapshot names. The price: the stage
sits on the disk of `/backup`, not of `/home` - `BACKUP_TEMP` moves it - and it no longer counts
against the customer's quota.

**`BACKUPS_STAGE` in the package** decides how the dumps lie there. `raw` (default) deduplicates
against the previous snapshot far better, since a compressor shifts every block boundary on each
change; on a real 8.8 GB Magento dump a later run added about 60 MB raw against 130-140 MB with
gzip. `gzip` streams the dump through `gzip --rsyncable`, so the stage needs the compressed size
only, for a repository that grows faster. The space check measures with the same codec, and the
restore goes by what the snapshot carries, so changing the value later breaks no older snapshot.

Snapshot and package are paired in **both** directions - the snapshot carries a
`meta:$user.<stamp>` tag, the package names the snapshot id. A package counts as an
orphan only when neither anchor resolves.

```
h-list-sys-backup-orphans-restic          what is left over without a partner
h-delete-user-backups-restic $user all    the explicit way out - names repository,
                                          size, snapshot and package count first
h-restore-file-restic                     single file out of a snapshot
```

Both of the first two refuse a **remote** repository base by name: `sftp:` and `rclone:`
targets are not paths, so a deletion would remove the packages - which carry the only
spare key - while the repository itself stayed.

---

## Exports

An export is one ordinary archive run, marked:

```
h-export-user-backup $user
```

Not a fourth mode. What comes out is the format adoption, probe, report and restore
already handle, which is how a restic customer migrates without rebuilding an archive out
of snapshots. Its record carries `MODE='export'` and `PROTECTED='yes'`: it holds a slot
like any protected archive, an export without a free slot is refused with the protected
archives named, and deleting it deletes its file. An export is never a base for a
differential run.

One thing an export does differently: only we call the SnappyMail fork `tachyon`, and a
foreign panel refuses the unknown value, leaving the mail domain without webmail. So an
export writes `snappymail` and keeps the original in `hestia/export-map`, which a restore
here reads back - an export between two HestiaRE boxes stays as lossless as an ordinary
archive. Nothing else is translated. A target still has to have that client installed;
HestiaCP validates the value against its own `WEBMAIL_SYSTEM`, so a roundcube-only box
refuses `snappymail` exactly as it refused `tachyon`.

---

## In the panel

One Backups tab. It branches on the customer's mode: an archive customer sees their
archives, a restic customer lands on the snapshot list. `?archives=1` is the way back to
the archives from before a mode switch and to the exports. Each full archive has a lock
to protect it or hand it back, and the footer counts the protected ones against the slots.

---

## Restoring

```
h-restore-user $user $archive [WEB] [DNS] [MAIL] [DB] [CRON] [UDIR] [NOTIFY] CONSENT
```

Consent is required before the first write, and it is an **argument** (or a TTY prompt),
never an environment prefix. `all` covers the sections and deliberately not
`php-fallback`: moving a customer's domains onto another PHP version changes what they
run and is not part of "restore everything".

Before writing anything, the run prints what **this host cannot restore** from that
archive - a database engine it lacks, a web template it does not have, protections it
cannot render. What it cannot put back but the archive still holds is handed over into
the customer's own directory, 0700, never under `web/`.

An archive can be restored **under a different customer name**; the prefixes, FTP user,
custom docroot and database names are rewritten. That is why neither the backup nor the
restore ever passes `--numeric-owner`: the account is created first, so tar resolves the
archived owner by NAME onto a freshly allocated uid. (The content map's `tar -tv` listing
does use it, on purpose - that one reads ids, it does not write them.)

A run that lost a part is not a successful run - the parts that did not come back are
collected and reported at the end, with a non-zero exit.

---

## When a run refuses

The barrier measures rather than estimates, and books per **filesystem**: staging tree and
result on one device add up, on two they do not. In restic mode the demand comes from one
dry dump per database (and, on a first snapshot, a `du` over the home the backup walks);
in archive mode from a `du` over the customer. A refusal names the filesystem, the demand
and the free space.

A member that cannot be written **aborts the run**: no archive, no record. A half archive
that looks whole is worse than none - the outer tar stays perfectly readable while the
member inside is truncated, and nothing downstream would notice. Dumps are additionally
checked for their engine's completion marker, because the exit status of
`dump | compress > file` is the compressor's.
