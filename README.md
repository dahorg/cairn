<p align="center"><img src="icon.svg" width="128" height="128" alt="Cairn icon: a stack of stones"></p>

# Cairn: restic backups from the Omarchy bar

An Omarchy shell plugin (`io.github.dahorg.cairn`) that adds a backup icon
to your bar. Click it to choose folders and exclude patterns, schedule
automatic backups, run or stop a backup by hand, and browse or restore
snapshots. Backups use [restic](https://restic.net), so they are encrypted,
deduplicated and incremental, and can go to several places at once.

Every backup adds a stone to the pile; any of them leads you back.

Cairn was called **omabackup** before 2.0.0. See
[Upgrading from omabackup](#upgrading-from-omabackup).

Requires Omarchy 4.5 or newer. It runs inside `omarchy-shell` (no second
Quickshell process) and works on horizontal and vertical bars and with every
theme.

<table>
  <tr>
    <td align="center"><a href="docs/screenshots/overview.png"><img src="docs/screenshots/overview.png" width="270" alt="Overview tab: next backup, snapshot count, repository size and recent snapshots with Restore buttons"></a><br><sub><b>Overview</b></sub></td>
    <td align="center"><a href="docs/screenshots/schedule.png"><img src="docs/screenshots/schedule.png" width="270" alt="Schedule tab: daily run time, snapshot retention and options"></a><br><sub><b>Schedule</b></sub></td>
    <td align="center"><a href="docs/screenshots/repository.png"><img src="docs/screenshots/repository.png" width="270" alt="Repository tab: location, password and initialise"></a><br><sub><b>Repository</b></sub></td>
  </tr>
</table>

<details>
<summary><b>Folders</b> tab: folders, exclude patterns and the git repository overview (tall screenshot)</summary>
<p align="center"><img src="docs/screenshots/folders.png" width="400" alt="Folders tab: folders to back up, exclude patterns and a list of git repositories flagging uncommitted and unpushed work"></p>
</details>

## Dependencies

| Package | Needed for | Install |
|---|---|---|
| `restic` | all backups | `omarchy pkg add restic` |
| `jq` | the helper script | ships with Omarchy |
| `systemd` (user instance) | scheduling, background jobs | ships with Omarchy |
| `libsecret` / `gnome-keyring` | storing the repository password | ships with Omarchy |
| `zenity` (optional) | the "Browse…" folder picker | `omarchy pkg add zenity` |

## Install

```bash
omarchy plugin add https://github.com/dahorg/cairn --enable
```

Or by hand:

```bash
git clone https://github.com/dahorg/cairn ~/.config/omarchy/plugins/io.github.dahorg.cairn
omarchy plugin enable io.github.dahorg.cairn
```

The icon lands in the right section of the bar. Move it with
`omarchy bar move io.github.dahorg.cairn --section <left|centerBegin|center|centerEnd|tray|right>`.

## First-time setup

Click the icon. The **Overview** tab shows a checklist until everything is in place:

1. **Install restic.** The button opens a terminal running `omarchy pkg add restic`.
2. **Repository** tab: type where backups go and click **Add**. This can be a
   folder on an external disk (`/run/media/$USER/Backup/restic`) or a restic URL
   such as `sftp:user@host:/backups` (uses your SSH keys) or
   `rest:https://host/repo`. Click **Save**.
3. In the repository's card, enter a **password** and click **Save password**.
   Each repository has its own, stored in your keyring (`secret-tool`). If no
   keyring is available, it goes in `~/.config/cairn/passwords/` with mode
   600. **If you lose this password, the backups cannot be read.**
4. Click **Initialise repository**. Skip this if the location already holds a
   restic repository; **Check** reads it and shows its snapshots and size.

Add more repositories the same way, for example an external disk and a remote
server. Every backup goes to each repository that is switched on, one after the
other. A repository on a disk that isn't plugged in is skipped while the others
still run. Configs from earlier versions, with a single `repository`, are
converted automatically, and their stored password keeps working.
5. **Folders** tab: add folders, using **Browse…** or by typing `~/Projects`.

## Usage

| Where | What |
|---|---|
| Bar icon | Left-click opens the panel; middle-click starts a backup. The icon changes while a backup runs, a strip shows progress, and a warning glyph appears after a failure or while setup is unfinished. |
| Overview | **Back up now** / **Stop**, live progress, next scheduled run, snapshot count, repository size, recent snapshots with **Changes** and **Restore**. With several repositories, pick which one's snapshots to show. |
| Folders | Folders to include, and exclude patterns. **Add developer folders** skips rebuildable directories (`.terraform`, `node_modules`, `.venv`, `.next`, `bin/Debug`, `obj` and similar) but keeps `.git` and source. A folder containing a `.nobackup` file is always skipped. **Dotfiles** backs up your dotfiles (see below). |
| Folders → Git repositories | Every git repo found in your folders, flagging ones with uncommitted changes, unpushed commits, stashes or no remote. **Clone missing repos…** rebuilds them from the latest backup's repo list (see below). |
| Folders → Installed software | How many packages, AUR packages, flatpaks, enabled services and Omarchy plugins this machine has. **Install missing software…** installs what a backup's list has and this machine lacks (see below). |
| Schedule | Off, hourly, daily or weekly at a set time; how many latest, daily, weekly and monthly snapshots to keep; skip on battery; notifications; stay on one file system. |
| Repository | The list of repositories, each with an on/off switch and its state: initialised, disk connected, snapshot count and size, last backup. Expand one for its location, password, **Initialise repository** and **Check**. Open the live log. **Set up this machine from a backup…** (see below). |

Keyboard: Left and Right switch tabs, `b` starts a backup, `r` refreshes, Esc closes.

**Restore** never overwrites anything. It restores the snapshot into
`~/cairn-restore/<snapshot>-<time>/`, and you copy back what you need.
For a single file you can also run
`restic -r <repo> mount ~/mnt` and browse.

**Restore into home** (the house icon next to Restore) puts a snapshot back
where it came from, for a new machine or a reinstall. It opens a terminal
that lists what will be restored and compares it with this machine, then
shows every existing file that differs from the backup. Nothing happens until
you answer yes. Those files are then moved to
`~/cairn-restore/replaced-<time>/` (with a `MOVED.txt` list) before the
snapshot is restored, and files that are already the same are left alone. It
works across machines: a snapshot from `/home/olduser` is restored into your
home folder here.

Some things are never restored this way:

* Cairn's own settings, passwords and state (`~/.config/cairn`,
  `~/.local/state/cairn`), which belong to this machine;
* the skip list, `restore.skip` in the config. By default it holds what is tied
  to the old screens or the old Omarchy install: `~/.config/hypr/monitors.*`
  and `~/.local/state/omarchy/{migrations,current,monitors}`. Restoring
  Omarchy's list of finished migrations onto a newer install would make it run
  them again.
* paths outside the home folder; use Restore for those.

```bash
cairn restore-home --dry-run                  # what would be restored and replaced
cairn restore-home <snapshot> --part .config  # only ~/.config
cairn restore-home --host oldbox              # latest snapshot of that machine
```

**Changes** shows what a snapshot added, changed and removed compared with the
snapshot before it. A new or deleted folder is shown as one line with its file
count. The panel lists up to 500 entries; **Full list…** opens the complete
`restic diff` in a terminal. The list for each new backup is worked out right
after it finishes, and every list is cached in `~/.local/state/cairn/changes/`,
so opening it again is instant.

### Recovery sheet and the password

The backups are encrypted with the repository password. Cairn stores it in
this machine's keyring, so if the machine is lost and the password isn't kept
anywhere else, the backups can't be opened. Until you say otherwise, the
panel warns about every repository whose password is only here.

* **Show password…** (Repository tab, expand a repository) opens a terminal
  that shows the password so you can put it in a password manager. It wipes
  the screen and scrollback when you press Enter.
* **Password saved somewhere else** marks it as kept elsewhere, with an
  optional note on where ("1Password: Cairn backup"). The note goes on the
  recovery sheet; never put the password itself there.
* **Recovery sheet…** (Repository tab) shows a plain-text page with
  everything a blank machine needs. For each repository it gives:
  * the location, with the disk's label and UUID for a local disk;
  * how many snapshots there are and the latest one;
  * where the password is kept;
  * the restic commands to restore without Cairn.

  It ends with the steps to rebuild with Cairn. It never contains a password,
  and passwords in repository URLs are left out. Save it to your Documents
  folder or copy it to the clipboard, then keep it somewhere off this
  machine.

```bash
cairn recovery-sheet                 # print it
cairn --repo <id> password-show      # in a terminal only
```

### Setting up a new machine from a backup

On a new machine, or after a reinstall, install Omarchy and Cairn, add the
same repository and save its password (Repository tab), and press **Check**.
When the repository has backups of other machines but none of this one, the
panel offers **Set up this machine from a backup…** (it is also on the
Repository tab). It opens a terminal and, after you pick the machine to copy,
goes through five steps, asking before each one:

1. **Install software**: packages, AUR packages, flatpaks, Omarchy channel,
   plugins, font and theme, services and groups (see "Installing the same
   software" below).
2. **Restore files into home**: your folders, `~/.config` and dotfiles, with
   replaced files moved aside first (see "Restore into home" above).
3. **Clone git repositories** that are missing here.
4. **Install development tools** with `mise install`, when a mise config came
   back.
5. **Take over Cairn's settings**: folders, excludes, schedule, retention,
   dotfiles and options from the old machine. This machine's repositories and
   passwords stay.

Each step can be skipped, and the set-up can be stopped and run again:
finished steps find nothing left to do. Log out and back in afterwards. The
old machine's backups stay in the repository; retention only thins out each
machine's own snapshots.

```bash
cairn setup-machine --dry-run                 # every step, changing nothing
cairn setup-machine --host oldbox             # copy that machine without asking
cairn settings-import --dry-run               # only the Cairn settings
```

### Dotfiles

Turn on **Dotfiles** in the Folders tab to back up every file and folder in
`~` whose name starts with a dot, plus `~/.local/bin`, `~/.local/state` and
each entry in `~/.local/share`. The list is worked out again at every backup,
so a dotfile you create tomorrow is included without any setup.

Three rules keep it from pulling in hundreds of gigabytes of downloads:

* **Built-in skips.** Caches, package stores, toolchains, AI models and VM
  disks (`.cache`, `.npm`, `.nuget`, `.gradle`, `.rustup`, `.lmstudio`,
  `.ollama`, `.wine`, `.local/share/Trash`, `.local/share/mise` and similar)
  are skipped, and so are rebuildable folders inside entries that are kept
  (`.vscode/extensions`, `.cargo/registry`, `.kube/cache`,
  `.azure/cliextensions` and similar).
* **A size limit** (500 MB by default). Anything bigger that isn't on the
  skip list is skipped and flagged in the panel until you choose **Include**
  or **Skip**, so a new tool that fills a dot folder with gigabytes can't grow
  your backups without you noticing.
* **Your choices win.** **Include** and **Skip** on any entry override both
  rules; they are saved as `dotfiles.include` and `dotfiles.skip` in the config.

`~/.config` is not part of Dotfiles; it stays an ordinary folder with its own
excludes (it is in the default folders). Keys and tokens such as `~/.ssh`,
`~/.gnupg`, `~/.kube` and `~/.git-credentials` are backed up on purpose:
they are what you need on a new machine, and restic encrypts them with your
repository password. `cairn dotfiles-scan | jq` shows what would be picked.

### Rebuilding your git repos on a new machine

With **Save a list of git repositories** turned on (the default), each backup
also stores a small list of every git repo in the backed-up folders: path,
remote URL and branch. Credentials embedded in a URL (`https://user:token@…`)
are removed before the list is written.

**Clone missing repos…** opens a terminal, reads the list from the latest
snapshot, shows which repos are missing on this machine, and asks before
cloning them into the same paths on the same branches. It never touches a
folder that already exists. Running in a terminal lets SSH passphrases and
host-key prompts work. Worktrees and repos without a remote are listed but
skipped.

The list is an extra, not a replacement: the repos themselves are still backed
up in full, including uncommitted changes, unpushed commits, stashes and
git-ignored files such as `.env`. So the usual move on a new machine is to clone
the repos first, then restore a snapshot and copy over whatever wasn't pushed.

```bash
cairn repos-scan | jq '.items[] | select(.dirty or .unpushed > 0)'   # what isn't pushed?
cairn repos-restore --dry-run                                       # what would be cloned?
cairn repos-restore <snapshot-id>                                   # clone from an older snapshot
```

### Installing the same software on a new machine

With **Save a list of installed software** turned on (the default), each
backup also stores what is installed, in `~/.local/state/cairn/software.json`:

* packages you installed explicitly, from the official repositories and from
  the AUR (`pacman -Qqen`, `pacman -Qqem`);
* flatpak apps;
* enabled system and user services, timers, sockets and paths;
* the groups your user is in (`docker`, `input` and similar);
* Omarchy's release channel, theme and font, and the third-party shell
  plugins with the git URL each was added from.

**Install missing software…** opens a terminal and reads the list from a
backup. When the repository has backups from several machines, it asks which
one to copy. It shows what is missing here and asks before each step:
official packages (`sudo pacman -S --needed`), AUR packages (`yay`), flatpaks,
the Omarchy channel, plugins, font and theme, then services
(`systemctl enable`, only for ones installed here) and groups
(`sudo usermod -aG`). Packages that are no longer in the repositories are
listed and skipped. Every name read from the backup is checked against a
strict pattern before it reaches a command, and plugins are only added from
`https://` URLs.

```bash
cairn software-scan | jq '.counts'          # what would be recorded
cairn software-restore --dry-run            # what is missing here, changes nothing
cairn software-restore --host oldbox        # copy a given machine without asking
```

The plan for restoring a whole machine (software, then files, then repos) is
in [docs/plans/machine-restore.md](docs/plans/machine-restore.md).

### Command line

Everything the panel does goes through `bin/cairn`:

```bash
~/.config/omarchy/plugins/io.github.dahorg.cairn/bin/cairn help
cairn status | jq        # what the panel shows
cairn start              # background backup
cairn log 50             # recent log lines
cairn changes | jq       # what changed in the latest backup
```

## How it works

* Settings: `~/.config/cairn/config.json`. State (last run, progress,
  snapshot cache): `~/.local/state/cairn/`. None of it is stored in the
  plugin folder.
* Scheduled runs use a systemd **user** timer (`cairn.timer`, with
  `Persistent=true`, so a run missed while the machine was off happens at the
  next boot). Manual runs are a transient `cairn-manual.service`. Both run
  at low CPU and I/O priority, and a lock in `$XDG_RUNTIME_DIR` stops two
  backups overlapping. Logs go to the journal:
  `journalctl --user -u cairn -u cairn-manual`.
* No root, no sudo, nothing downloaded or executed from the network. Values
  from the panel reach the helper as separate arguments or JSON on stdin and
  are validated before use. Folder and file names are shown as plain text.

## Updating

```bash
omarchy plugin update io.github.dahorg.cairn
omarchy restart shell   # the bar caches widget code; a restart loads the new version
```

The installed version is shown at the bottom of the **Repository** tab, and by
`bin/cairn version`. What changed in each version is in
[CHANGELOG.md](CHANGELOG.md).

### Upgrading from omabackup

The plugin id changed, so `omarchy plugin update` can't move you across.
Remove the old plugin and add Cairn:

```bash
omarchy plugin remove io.github.dahorg.omabackup
omarchy plugin add https://github.com/dahorg/cairn --enable
```

Cairn takes over everything else the first time it runs:

* `~/.config/omabackup/` and `~/.local/state/omabackup/` move to
  `~/.config/cairn/` and `~/.local/state/cairn/` (only if Cairn has none yet).
* The `omabackup.timer` is removed and a `cairn.timer` with the same schedule
  takes its place.
* Passwords stored under the old name keep working. Saving a password again
  stores it under Cairn's name and removes the old entry.
* At each repository's next backup, its snapshots tagged `omabackup` are
  retagged `cairn`, so retention and change detection treat them as one
  history. Only snapshot metadata is rewritten (their short ids change); file
  data is untouched.

## Removal

```bash
~/.config/omarchy/plugins/io.github.dahorg.cairn/bin/cairn uninstall   # stop and remove the timer
omarchy plugin remove io.github.dahorg.cairn
```

Optionally also delete your settings and state:
`~/.config/cairn/`, `~/.local/state/cairn/`, and the keyring entries
(`secret-tool clear service cairn kind restic-repo-password`, and from
omabackup: `secret-tool clear service omabackup kind restic-repo-password`
and `secret-tool clear service omabackup kind restic-password`). Your restic
repository and its backups are never touched.

## License

MIT
