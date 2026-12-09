# Changelog

Versions follow [Semantic Versioning](https://semver.org). The version is set
in `manifest.json` only; the helper and the panel read it from there.

To release: bump `version` in `manifest.json` and add its section here in the
same pull request. After it is merged, tag the merge commit `vX.Y.Z` and push
the tag. The Release workflow checks the tag against the manifest and
publishes a GitHub release with that section as notes.

## 1.1.0 (2026-12-09)

### Added

- Several repositories. Each backup goes to every repository that is switched
  on, one after the other. One on a disk that isn't plugged in is skipped while
  the others still run.
- A password for each repository, stored in the keyring (or
  `~/.config/omabackup/passwords/` without one).
- Repository tab: a list showing whether each repository is initialised and
  its disk connected, its snapshot count and size, and its last backup, with
  **Initialise repository** and **Check** for each.
- Overview: a picker for which repository's snapshots to show, and which
  repository a running backup is on.
- Dotfiles: back up the dot entries in `~`, skipping caches, toolchains and
  anything over a size limit.
- The plugin version is shown on the Repository tab.

### Changed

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
