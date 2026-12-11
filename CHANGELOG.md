# Changelog

Versions follow [Semantic Versioning](https://semver.org). The version is set
in `manifest.json`; the helper and the panel read it from there.

Releases are made by release-please. On every push to main it keeps a release
pull request open that bumps the version in `manifest.json` and `version.txt`
and adds a section here from the conventional commits since the last release
(`feat:` under Added, `fix:` under Fixed, `perf:` under Changed). Edit the
wording in that pull request just before merging it: a new push to main
regenerates it. Merging it tags `vX.Y.Z` and publishes the GitHub release.
After that, run `omarchy plugin update io.github.dahorg.cairn` to update the
installed plugin.

## 2.5.0 (2026-12-10)

### Added

- Recovery sheet (Repository tab, `cairn recovery-sheet`): for each
  repository, its location and disk, its snapshots, where the password is
  kept and the restic commands to restore without Cairn, plus the steps to
  rebuild a machine with Cairn. It never contains passwords. Save it or copy
  it to the clipboard.
- "Password saved somewhere else", with a note on where, per repository
  (`passwordSaved` and `passwordNote` in the config).
- A warning while a repository's password exists only on this machine, and
  "Show password…", which shows it in a terminal and then wipes the screen
  and scrollback (`cairn password-show`).

### Fixed

- A password inside a repository location (`rest:https://user:password@host/…`,
  `s3:https://key:secret@host/…`, `sftp:user:password@host:…`) is shown as
  `***` in the panel (the edit field too: saving a location that still has
  `***` keeps the password), in log lines, notifications, backup results and
  the progress file. The recovery sheet leaves it out entirely.

## 2.4.0 (2026-12-10)

### Added

- Set up this machine from a backup: a guided set-up in a terminal for a new
  or reinstalled machine. It installs the software, restores the files into
  home, clones the git repositories, runs `mise install` and takes over
  Cairn's settings, asking before each step. The panel offers it when a
  repository has backups of other machines but none of this one; it is also
  on the Repository tab. `cairn setup-machine`.
- `cairn settings-import`: take over Cairn's folders, excludes, schedule,
  retention, dotfiles and options from a backup, keeping this machine's
  repositories. Paths in the old home folder become `~/`.

## 2.3.0 (2026-12-09)

### Added

- Restore into home: the house icon next to each snapshot's Restore button,
  and `cairn restore-home`. Restores a snapshot into the home folder (also
  from another machine with another user name). It first shows every file it
  would replace and asks, then moves those files to
  `~/cairn-restore/replaced-<time>/` and restores without overwriting
  anything else. `--dry-run`, `--part`, `--host` and `--from` select what and
  from where.
- `restore.skip` in the config: paths in the home folder that are never
  restored. Default: the monitor layout and Omarchy's migration, theme output
  and monitor state. Cairn's own settings and state are always skipped.

## 2.2.0 (2026-12-09)

### Added

- A list of installed software in every backup: explicit packages (official
  and AUR), flatpaks, enabled system and user units, the user's groups, and
  Omarchy's channel, theme, font and third-party shell plugins. Option "Save a
  list of installed software", on by default.
- "Install missing software…" under Folders, and `cairn software-restore`:
  compares a backup's list with this machine and asks before installing
  packages, adding plugins, switching channel, font or theme, enabling units
  and adding groups. `--dry-run` shows the differences only; with backups from
  several machines it asks which one to copy.
- `cairn software-scan`.

### Fixed

- Commands run without `--repo` failed with "no repository configured"
  instead of using the first enabled repository.

## 2.1.0 (2026-12-09)

### Changed

- The Git repositories list under Folders is now collapsed by default. The
  summary line (how many repositories, how many need attention) and "Clone
  missing repos…" stay visible; the chevron next to the refresh button, or a
  click on the heading, shows the list.

## 2.0.0 (2026-12-09)

omabackup is now **Cairn**. The plugin id is `io.github.dahorg.cairn` and the
repository `github.com/dahorg/cairn`, so remove the old plugin and add this
one (see the README's "Upgrading from omabackup"). Cairn moves the settings,
state, timer and stored passwords across by itself.

### Breaking

- Renamed from omabackup to Cairn: plugin id, helper (`bin/cairn`), settings
  and state folders (`~/.config/cairn`, `~/.local/state/cairn`), systemd units
  (`cairn.timer`, `cairn.service`, `cairn-manual.service`,
  `cairn-restore.service`), keyring entries (`service cairn`), the snapshot
  tag (`cairn`) and the restore folder (`~/cairn-restore`).

### Added

- Several repositories. Each backup goes to every repository that is switched
  on, one after the other. One on a disk that isn't plugged in is skipped while
  the others still run.
- A password for each repository, stored in the keyring (or
  `~/.config/cairn/passwords/` without one).
- Repository tab: a list showing whether each repository is initialised and
  its disk connected, its snapshot count and size, and its last backup, with
  **Initialise repository** and **Check** for each.
- Overview: a picker for which repository's snapshots to show, and which
  repository a running backup is on.
- Dotfiles: back up the dot entries in `~`, skipping caches, toolchains and
  anything over a size limit.
- The plugin version is shown on the Repository tab.

### Changed

- A new icon: a cairn, a stack of stones.
- Snapshots tagged `omabackup` are retagged `cairn` at each repository's next
  backup. Only their metadata is rewritten; their short ids change.
- The config's single `repository` is now a `repositories` list. Existing
  configs are converted on first use, and the stored password keeps working.
- Commands that act on one repository take `--repo <id>`.

### Fixed

- Fields in the panel no longer reset to the saved value while you type.

## 1.0.0 (2026-12-05)

- restic backups from the Omarchy bar: folders and excludes, a systemd user
  timer, manual runs, retention, browsing and restoring snapshots.
- A list of git repositories saved with each backup, and **Clone missing
  repos…** to rebuild them.
- Scheduled backups are skipped while the backup disk is unplugged.
- **Changes** shows what changed in each snapshot.
- The plugin's own icon in the bar, with a badge for problems.
