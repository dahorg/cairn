import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Backup panel: status, manual jobs, snapshots, folders, schedule and
// repository settings. All work is delegated to bin/cairn through the
// host widget's runHelper(); edits are kept in `draft` until saved.
Ui.Panel {
  id: root
  moduleName: "io.github.dahorg.cairn"
  ipcTarget: "io.github.dahorg.cairn"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null

  property string tab: "overview"
  property var draft: null
  property bool dirty: false
  property bool busy: false
  property string message: ""
  property bool messageIsError: false

  readonly property var barIdentity: hostWidget || root
  readonly property var status: hostWidget ? hostWidget.status : ({})
  readonly property bool statusLoaded: hostWidget ? hostWidget.statusLoaded === true : false
  readonly property bool running: status.running === true
  readonly property bool restoring: status.restoring === true
  readonly property var last: status.last || null
  readonly property var progress: status.progress || ({})
  // Repositories as last saved, with their status; the editable list is cfg.repositories.
  readonly property var repositories: Array.isArray(status.repositories) ? status.repositories : []
  readonly property var cfgRepositories: Array.isArray(cfg.repositories) ? cfg.repositories : []
  // The repository whose snapshots the overview shows.
  property string viewRepo: ""
  readonly property var viewRepoInfo: {
    var list = repositories
    for (var i = 0; i < list.length; i++) if (String(list[i].id) === viewRepo) return list[i]
    for (var j = 0; j < list.length; j++) if (list[j].enabled === true) return list[j]
    return list.length > 0 ? list[0] : null
  }
  readonly property string viewRepoId: viewRepoInfo ? String(viewRepoInfo.id) : ""
  readonly property var snapshots: viewRepoInfo && viewRepoInfo.snapshots ? viewRepoInfo.snapshots : ({})
  // Machines with backups in the viewed repository, when none is this one:
  // a new or reinstalled machine that can be set up from them.
  readonly property var otherMachines: {
    var items = Array.isArray(snapshots.items) ? snapshots.items : []
    var here = String(status.host || "")
    if (here === "" || items.some(function(item) { return String(item.host) === here })) return []
    return items.map(function(item) { return String(item.host) })
      .filter(function(host, i, all) { return host !== "" && all.indexOf(host) === i })
  }
  readonly property var missingRepositories: repositories.filter(function(r) { return r.enabled === true && r.diskMissing === true })
  // Repository card expanded in the Repository tab.
  property string repoOpen: ""
  property bool repoFieldFocus: false
  readonly property var snapshotItems: Array.isArray(snapshots.items) ? snapshots.items : []
  readonly property var repos: status.repos || ({})
  readonly property var software: status.software || null
  readonly property var repoItems: Array.isArray(repos.items) ? repos.items : []
  property bool showAllRepos: false
  property bool reposExpanded: false
  property bool showAllDotfiles: false
  readonly property var dotfilesScan: status.dotfiles || null
  readonly property var dotfilesCfg: cfg.dotfiles || ({})
  readonly property bool dotfilesOn: dotfilesCfg.enabled === true
  readonly property real dotfilesMaxBytes: Number(dotfilesCfg.maxSizeMB || 500) * 1048576
  // Scan results with the unsaved include/skip/size edits applied.
  readonly property var dotfileItems: {
    var scan = dotfilesScan && Array.isArray(dotfilesScan.items) ? dotfilesScan.items : []
    return scan.map(function(item) { return Object.assign({}, item, { effective: root.dotfileStatus(item) }) })
  }
  readonly property var dotfilesIncluded: dotfileItems.filter(function(item) { return root.dotfileBackedUp(item.effective) })
  readonly property var dotfilesFlagged: dotfileItems.filter(function(item) {
    return item.effective === "large" || item.effective === "slow"
  })
  // Per-snapshot change lists from `cairn changes`, keyed by short id:
  // { loading: true } | { error: "…" } | the helper's JSON.
  property var changes: ({})
  property string changesOpen: ""
  property bool changesShowAll: false
  readonly property int changesPreview: 12
  readonly property real snapshotsUpdatedAt: Number(snapshots.updatedAt || 0)
  // Retention may remove the snapshot a list was compared against.
  onSnapshotsUpdatedAtChanged: changes = ({})
  readonly property var cfg: draft || status.config || ({})
  readonly property var schedule: cfg.schedule || ({})
  readonly property var retention: cfg.retention || ({})
  readonly property var options: cfg.options || ({})

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.62)
  readonly property color faint: Qt.rgba(fg.r, fg.g, fg.b, 0.10)
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool editing: pathInput.activeFocus || excludeInput.activeFocus || timeInput.activeFocus
    || newRepoInput.activeFocus || repoFieldFocus
  readonly property var tabs: ["overview", "folders", "schedule", "repository"]
  // Rebuildable dependency and build folders. Deliberately narrow: no bare
  // "bin", "build", "dist" or "vendor", which often hold real source.
  readonly property var developerExcludes: [
    "**/.terraform", "**/.terragrunt-cache", "**/node_modules", "**/.next", "**/.nuxt",
    "**/.svelte-kit", "**/.angular", "**/.turbo", "**/.parcel-cache", "**/.venv", "**/venv",
    "**/__pycache__", "**/.pytest_cache", "**/.mypy_cache", "**/.ruff_cache", "**/.tox",
    "**/.gradle", "**/target", "**/bin/Debug", "**/bin/Release", "**/obj", "**/.direnv", "**/.cache"
  ]
  readonly property int missingDeveloperExcludes: developerExcludes.filter(function(p) {
    return (cfg.excludes || []).indexOf(p) < 0
  }).length

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Inline components cannot see this file's ids, so they read theme
  // singletons directly; callers override colour where needed.
  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
    wrapMode: Text.NoWrap
  }

  component Hint: Label {
    color: Qt.rgba(Commons.Color.foreground.r, Commons.Color.foreground.g, Commons.Color.foreground.b, 0.62)
    font.pixelSize: Style.font.caption
    wrapMode: Text.Wrap
    elide: Text.ElideNone
  }

  component Header: Ui.PanelSectionHeader {
    foreground: Commons.Color.foreground
    fontFamily: Style.font.family
  }

  // ------------------------------------------------------------- actions --

  function open() {
    if (!dirty) resetDraft()
    message = ""
    root.controller.show()
  }

  function close() { root.controller.hide() }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  function moveTab(delta) {
    var index = tabs.indexOf(tab)
    tab = tabs[(index + delta + tabs.length) % tabs.length]
  }

  function helper(args, input, done) {
    if (!hostWidget) return
    hostWidget.runHelper(args, input, done)
  }

  function refresh() { if (hostWidget) hostWidget.refresh() }

  function showMessage(text, isError) {
    message = String(text || "").trim().split("\n").slice(-3).join("\n").substring(0, 400)
    messageIsError = isError === true
  }

  function resetDraft() {
    draft = status.config ? JSON.parse(JSON.stringify(status.config)) : null
    dirty = false
  }

  function edit(mutator) {
    var next = JSON.parse(JSON.stringify(cfg))
    mutator(next)
    draft = next
    dirty = true
  }

  function save() {
    if (!draft || busy) return
    busy = true
    helper(["config-set"], JSON.stringify(draft), function(ok, out, err) {
      root.busy = false
      if (ok) {
        root.dirty = false
        root.showMessage(strings.t("msg.saved"), false)
        root.refresh()
      } else {
        root.showMessage(err || strings.t("msg.saveFailed"), true)
      }
    })
  }

  function startBackup() {
    if (dirty) { showMessage(strings.t("msg.saveFirst"), true); return }
    helper(["start"], null, function(ok, out, err) {
      if (ok) root.showMessage(strings.t("msg.started"), false)
      else root.showMessage(err || strings.t("msg.startFailed"), true)
      root.refresh()
    })
  }

  function stopBackup() {
    helper(["stop"], null, function(ok, out, err) {
      root.showMessage(ok ? strings.t("msg.stopped") : err, !ok)
      root.refresh()
    })
  }

  // One repository by id, or every repository without one.
  function refreshSnapshots(repoId) {
    if (busy) return
    busy = true
    showMessage(strings.t("msg.loadingSnapshots"), false)
    var args = repoId ? ["--repo", String(repoId), "snapshots-refresh"] : ["snapshots-refresh"]
    helper(args, null, function(ok, out, err) {
      root.busy = false
      root.showMessage(ok ? "" : (err || strings.t("msg.snapshotsFailed")), !ok)
      root.refresh()
    })
  }

  function setChanges(id, value) {
    var next = Object.assign({}, changes)
    next[id] = value
    changes = next
  }

  // Snapshot ids are per repository, so change lists are kept per repository too.
  function changesKey(id) { return viewRepoId + ":" + String(id) }

  function toggleChanges(id) {
    var key = changesKey(id)
    changesShowAll = false
    if (changesOpen === key) { changesOpen = ""; return }
    changesOpen = key
    var current = changes[key]
    if (current && !current.error) return
    setChanges(key, { loading: true })
    helper(["--repo", viewRepoId, "changes", String(id)], null, function(ok, out, err) {
      var result = null
      if (ok) {
        try { result = JSON.parse(String(out)) } catch (error) { result = null }
      }
      if (!result) {
        var reason = String(err || "").trim().replace(/^cairn: /, "")
        result = { error: reason !== "" ? reason : strings.t("changes.failed") }
      }
      root.setChanges(key, result)
    })
  }

  function openChangesInTerminal(id) {
    Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "--repo", viewRepoId, "changes-terminal", String(id)])
  }

  function changeGlyph(change) {
    if (change === "+") return "+"
    if (change === "-") return "\u2212"
    return String(change || "?")
  }

  function changeColor(change) {
    if (change === "+") return accent
    if (change === "-") return urgent
    if (change === "M" || change === "T") return fg
    return dim
  }

  function changesSummary(result) {
    if (!result || result.first) return strings.t("changes.first")
    var parts = [
      strings.t("changes.added").arg(Commons.I18n.formatNumber(Number(result.added || 0))),
      strings.t("changes.changed").arg(Commons.I18n.formatNumber(Number(result.changed || 0))),
      strings.t("changes.removed").arg(Commons.I18n.formatNumber(Number(result.removed || 0)))
    ]
    return strings.t("changes.since").arg(formatDate(result.parentTime)).arg(String(result.parent || ""))
      + "\n" + parts.join("  ·  ")
  }

  function restore(id) {
    helper(["--repo", viewRepoId, "restore", String(id)], null, function(ok, out, err) {
      if (ok) root.showMessage(strings.t("msg.restoring").arg(String(out).trim()), false)
      else root.showMessage(err || strings.t("msg.restoreFailed"), true)
      root.refresh()
    })
  }

  // Repositories whose password exists only on this machine: losing the
  // machine would lose the backups too.
  readonly property var passwordOnlyHere: repositories.filter(function(info) {
    var entry = (status.config && status.config.repositories || []).filter(function(r) { return String(r.id) === String(info.id) })[0]
    return info.enabled === true && info.passwordSet === true && entry && entry.passwordSaved !== true
  })

  function showPassword(id) {
    Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "--repo", String(id), "password-show-terminal"])
  }

  function recoverySheet() {
    Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "recovery-sheet-terminal"])
  }

  // Interactive, in a terminal: each step asks before it changes anything.
  function setupMachine() {
    Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "--repo", viewRepoId, "setup-machine-terminal"])
  }

  // Interactive: shows what would be replaced and asks first, in a terminal.
  function restoreHome(id) {
    Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "--repo", viewRepoId, "restore-home-terminal", String(id)])
  }

  function repoInfo(id) {
    for (var i = 0; i < repositories.length; i++) if (String(repositories[i].id) === String(id)) return repositories[i]
    return null
  }

  function initRepository(id) {
    if (busy) return
    busy = true
    showMessage(strings.t("msg.initialising"), false)
    helper(["--repo", String(id), "init"], null, function(ok, out, err) {
      root.busy = false
      root.showMessage(ok ? strings.t("msg.initialised") : (err || out), !ok)
      if (ok) root.refreshSnapshots(id)
    })
  }

  function savePassword(id, field) {
    var value = field.text
    if (value === "") return
    field.text = ""
    helper(["--repo", String(id), "password-set"], value + "\n", function(ok, out, err) {
      var where = String(out).trim() === "keyring" ? strings.t("repo.passwordKeyring") : strings.t("repo.passwordFile")
      root.showMessage(ok ? strings.t("msg.passwordSaved").arg(where) : (err || strings.t("msg.passwordFailed")), !ok)
      root.refresh()
    })
  }

  function newRepoId() {
    var taken = cfgRepositories.map(function(r) { return String(r.id) })
    var id = ""
    do { id = Math.floor(Math.random() * 0xffffffff).toString(16).padStart(8, "0") } while (taken.indexOf(id) >= 0)
    return id
  }

  function addRepository(value) {
    var url = String(value || "").trim()
    if (url === "") return false
    if (cfgRepositories.some(function(r) { return String(r.url) === url })) { showMessage(strings.t("msg.repoExists"), true); return false }
    if (cfgRepositories.length >= 10) { showMessage(strings.t("msg.repoLimit"), true); return false }
    var id = newRepoId()
    edit(function(next) { next.repositories = (next.repositories || []).concat([{ id: id, url: url, enabled: true }]) })
    repoOpen = id
    return true
  }

  function removeRepository(id) {
    edit(function(next) { next.repositories = next.repositories.filter(function(r) { return String(r.id) !== String(id) }) })
    if (repoOpen === String(id)) repoOpen = ""
  }

  function setRepository(id, key, value) {
    edit(function(next) {
      next.repositories.forEach(function(r) { if (String(r.id) === String(id)) r[key] = value })
    })
  }

  // A password inside a location ("rest:https://user:password@host/repo",
  // "sftp:user:password@host:/path") is shown as *** everywhere, the edit
  // field included; saving a location that still has *** keeps the password.
  function urlPassword(url) {
    var u = String(url || "")
    var m = /^((?:[a-z0-9]+:)?[a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^\/@:]*):([^\/]*)@/.exec(u)
      || /^(sftp:[^:@\/]+):([^\/]*)@/.exec(u)
    return m ? { prefix: m[1], password: m[2] } : null
  }

  function maskUrl(url) {
    var u = String(url || "")
    var found = urlPassword(u)
    return found ? found.prefix + ":***@" + u.substring(found.prefix.length + found.password.length + 2) : u
  }

  function unmaskUrl(value, original) {
    var found = urlPassword(original)
    var masked = urlPassword(value)
    if (!found || !masked || masked.password !== "***") return value
    return masked.prefix + ":" + found.password + "@" + value.substring(masked.prefix.length + 5)
  }

  // A short name for a repository location: the last two folders of a
  // path, or the host and last folder of a restic URL.
  function repoLabel(url) {
    var u = String(url || "")
    if (u.charAt(0) === "/") return u.split("/").filter(Boolean).slice(-2).join("/") || u
    var rest = u.replace(/^(rest|sftp|s3|b2|azure|gs|swift|rclone):/, "").replace(/^[a-z]+:\/\//i, "").replace(/^[^@\/]*@/, "")
    var host = rest.split(/[\/:]/)[0]
    var tail = rest.substring(host.length).split(/[\/:]/).filter(Boolean).pop() || ""
    return tail !== "" ? host + "/" + tail : host
  }

  function shortLabel(url) {
    var label = repoLabel(url)
    return label.length > 22 ? "\u2026" + label.substring(label.length - 21) : label
  }

  // "Disk connected · Initialised · No password"
  function repoStateLine(entry, info, saved) {
    if (!saved) return strings.t("repo.unsaved")
    var parts = []
    if (entry.enabled !== true) parts.push(strings.t("repo.off"))
    if (info.local === true) parts.push(info.diskMissing === true ? strings.t("repo.diskMissing") : strings.t("repo.diskConnected"))
    parts.push(info.initialised === true ? strings.t("repo.initialised")
      : info.initialised === false ? strings.t("repo.notInitialised") : strings.t("repo.notChecked"))
    if (info.passwordSet !== true) parts.push(strings.t("repo.noPassword"))
    else if (entry.passwordSaved !== true) parts.push(strings.t("repo.passwordOnlyHere"))
    return parts.join("  \u00b7  ")
  }

  function repoNeedsAttention(entry, info, saved) {
    return saved && (info.passwordSet !== true || info.initialised === false
      || (entry.enabled === true && info.diskMissing === true)
      || (entry.enabled === true && info.last && info.last.result === "failed"))
  }

  // "12 snapshots · 4.2 GB  ·  Last backup 3 hours ago"
  function repoActivityLine(info, saved) {
    if (!saved) return ""
    var parts = []
    var snaps = info.snapshots
    if (snaps && String(snaps.error || "") !== "") parts.push(strings.t("repo.readError").arg(String(snaps.error)))
    else if (snaps && snaps.count !== undefined)
      parts.push(strings.tn("repo.snapshots", Number(snaps.count)).arg(Commons.I18n.formatNumber(Number(snaps.count)))
        + (Number(snaps.repoSize || 0) > 0 ? "  \u00b7  " + formatBytes(snaps.repoSize) : ""))
    var last = info.last
    if (last && last.result) parts.push(strings.t("repo.last." + last.result).arg(relative(last.finishedAt)))
    return parts.join("  \u00b7  ")
  }

  function addPath(value) {
    var path = String(value || "").trim()
    if (path === "") return false
    if (!/^(~|~\/.*|\/.*)$/.test(path)) { showMessage(strings.t("msg.pathInvalid"), true); return false }
    edit(function(next) { if (next.paths.indexOf(path) < 0) next.paths.push(path) })
    return true
  }

  function addExclude(value) {
    var pattern = String(value || "").trim()
    if (pattern === "") return false
    edit(function(next) { if (next.excludes.indexOf(pattern) < 0) next.excludes.push(pattern) })
    return true
  }

  function addDeveloperExcludes() {
    edit(function(next) {
      developerExcludes.forEach(function(p) { if (next.excludes.indexOf(p) < 0) next.excludes.push(p) })
    })
  }

  function browseFolder() {
    helper(["pick-folder"], null, function(ok, out) {
      if (ok) root.addPath(String(out).trim())
    })
  }

  function dotfileStatus(item) {
    if (item.base === "covered") return "covered"
    var include = dotfilesCfg.include || []
    var skip = dotfilesCfg.skip || []
    if (skip.indexOf(item.path) >= 0) return "user"
    if (include.indexOf(item.path) >= 0) return "forced"
    if ((item.base === "included" || item.base === "large") && item.bytes !== null && item.bytes !== undefined)
      return Number(item.bytes) > dotfilesMaxBytes ? "large" : "included"
    return item.base
  }

  function dotfileBackedUp(effective) { return effective === "included" || effective === "forced" }

  // Keep include/skip minimal: an entry is listed only when it overrides
  // what the built-in rules and the size limit would decide.
  function setDotfile(item, backUp) {
    var path = String(item.path)
    edit(function(next) {
      var d = next.dotfiles
      d.include = (d.include || []).filter(function(p) { return p !== path })
      d.skip = (d.skip || []).filter(function(p) { return p !== path })
      var wouldBackUp = item.base === "included" && Number(item.bytes || 0) <= Number(d.maxSizeMB || 500) * 1048576
      if (backUp && !wouldBackUp) d.include.push(path)
      if (!backUp && (wouldBackUp || item.base === "large" || item.base === "slow" || item.base === "unknown")) d.skip.push(path)
    })
  }

  function toggleDotfiles() {
    var turningOn = !dotfilesOn
    edit(function(next) { next.dotfiles.enabled = turningOn })
    if (turningOn && !dotfilesScan) scanDotfiles()
  }

  function scanDotfiles() {
    if (busy) return
    busy = true
    helper(["dotfiles-scan"], null, function(ok, out, err) {
      root.busy = false
      if (!ok) root.showMessage(err || strings.t("msg.dotfilesFailed"), true)
      root.refresh()
    })
  }

  function dotfileLabel(item) {
    var size = item.bytes === null || item.bytes === undefined ? "" : "  ·  " + formatBytes(item.bytes)
    return String(item.path) + size
  }

  function scanRepos() {
    if (busy) return
    busy = true
    helper(["repos-scan"], null, function(ok, out, err) {
      root.busy = false
      if (!ok) root.showMessage(err || strings.t("msg.scanFailed"), true)
      root.refresh()
    })
  }

  function scanSoftware() {
    if (busy) return
    busy = true
    helper(["software-scan"], null, function(ok, out, err) {
      root.busy = false
      if (!ok) root.showMessage(err || strings.t("msg.softwareScanFailed"), true)
      root.refresh()
    })
  }

  // Interactive like cloneMissingRepos: sudo and yay need a terminal.
  function installMissingSoftware() {
    Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "--repo", viewRepoId, "software-restore-terminal"])
  }

  // Interactive: lists what would be cloned and asks before cloning, in a
  // terminal so SSH passphrases and host-key prompts work.
  function cloneMissingRepos() {
    Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "--repo", viewRepoId, "repos-restore-terminal"])
  }

  function repoBadges(repo) {
    const badges = []
    if (repo.kind === "worktree") badges.push(strings.t("repos.worktree"))
    if (!repo.url) badges.push(strings.t("repos.noRemote"))
    if (repo.dirty) badges.push(strings.t("repos.dirty"))
    if (Number(repo.unpushed) > 0) badges.push(strings.tn("repos.unpushed", Number(repo.unpushed)).arg(Commons.I18n.formatNumber(Number(repo.unpushed))))
    if (Number(repo.stashes) > 0) badges.push(strings.tn("repos.stashes", Number(repo.stashes)).arg(Commons.I18n.formatNumber(Number(repo.stashes))))
    return badges
  }

  function openLog() { Quickshell.execDetached([hostWidget ? hostWidget.helper : "", "open-log"]) }

  function installRestic() { Quickshell.execDetached(["xdg-terminal-exec", "--", "omarchy", "pkg", "add", "restic"]) }

  // ---------------------------------------------------------- formatting --

  function formatBytes(bytes) {
    var value = Number(bytes || 0)
    var units = ["B", "KB", "MB", "GB", "TB"]
    var unit = 0
    while (value >= 1024 && unit < units.length - 1) { value /= 1024; unit++ }
    return Commons.I18n.formatNumber(value, unit === 0 || value >= 100 ? 0 : 1) + " " + units[unit]
  }

  function formatDate(value) {
    if (!value) return "–"
    var date = typeof value === "number" ? new Date(value * 1000) : new Date(String(value))
    if (isNaN(date.getTime())) return "–"
    return date.toLocaleString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
  }

  function relative(epochSeconds) {
    return hostWidget ? hostWidget.relativeTime(epochSeconds) : ""
  }

  function formatDuration(seconds) {
    var s = Math.max(0, Math.round(Number(seconds || 0)))
    if (s < 60) return strings.t("time.seconds").arg(Commons.I18n.formatNumber(s))
    var minutes = Math.round(s / 60)
    if (minutes < 120) return strings.tn("time.minutes", minutes).arg(Commons.I18n.formatNumber(minutes))
    return strings.tn("time.hours", Math.round(minutes / 60)).arg(Commons.I18n.formatNumber(Math.round(minutes / 60)))
  }

  function headline() {
    if (!statusLoaded) return strings.t("bar.loading")
    if (running) return strings.t("overview.running")
    if (restoring) return strings.t("bar.restoring")
    if (!last) return strings.t("bar.never")
    var when = relative(last.finishedAt)
    if (last.result === "success") return strings.t("overview.lastSuccess").arg(when)
    if (last.result === "warning") return strings.t("overview.lastWarning").arg(when)
    if (last.result === "skipped") return strings.t("overview.lastSkipped").arg(when)
    return strings.t("overview.lastFailed").arg(when)
  }

  function scheduleSummary() {
    var frequency = String(status.config && status.config.schedule ? status.config.schedule.frequency : "off")
    if (frequency === "off" || !status.scheduleActive) return strings.t("schedule.manualOnly")
    return formatDate(status.nextRun)
  }

  Connections {
    target: root.hostWidget
    // Status is polled every few seconds; only replace the draft when the
    // stored config really changed, or the fresh object re-runs every field's
    // `text:` binding and wipes whatever is being typed.
    function onStatusChanged() {
      if (root.dirty) return
      if (JSON.stringify(root.status.config || null) === JSON.stringify(root.draft)) return
      root.resetDraft()
    }
  }

  // ---------------------------------------------------------------- view --

  Ui.KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(contentColumn.implicitHeight)

    Ui.PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: root.editing
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) { if (dx !== 0) root.moveTab(dx) }
      onTextKey: function(text) {
        if (text === "r" || text === "R") root.refresh()
        else if (text === "b" && !root.running) root.startBackup()
      }

      Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
          id: contentColumn
          width: parent.width
          spacing: Style.space(10)

          // ---- header --------------------------------------------------
          Item {
            width: parent.width
            height: Math.max(titleColumn.implicitHeight, primaryButton.implicitHeight)

            CairnIcon {
              id: heroGlyph
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              size: Math.round(Style.font.display * 1.5)
              busy: root.running || root.restoring
            }

            Column {
              id: titleColumn
              anchors.left: heroGlyph.right
              anchors.leftMargin: Style.space(10)
              anchors.right: primaryButton.left
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Label {
                width: parent.width
                text: strings.t("title")
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Label {
                width: parent.width
                text: root.headline()
                color: root.dim
                font.pixelSize: Style.font.bodySmall
              }
            }

            Ui.Button {
              id: primaryButton
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.running ? strings.t("action.stop") : strings.t("action.backupNow")
              foreground: root.fg
              accent: root.accent
              selected: !root.running
              bordered: true
              opacity: enabled ? 1 : 0.4
              enabled: root.statusLoaded && (root.running || (root.status.configured === true
                && root.status.resticInstalled === true && root.status.passwordSet === true
                && root.status.diskMissing !== true))
              onClicked: root.running ? root.stopBackup() : root.startBackup()
            }
          }

          // Every enabled repository's disk is unplugged: nothing can run.
          Hint {
            visible: root.status.diskMissing === true && !root.running
            width: parent.width
            color: root.urgent
            text: strings.t("overview.diskMissing").arg(root.missingRepositories.map(function(r) { return root.maskUrl(r.url) }).join(", "))
          }

          // Only some are: backups still run, without them.
          Hint {
            visible: root.status.diskMissing !== true && root.missingRepositories.length > 0 && !root.running
            width: parent.width
            color: root.accent
            text: strings.t("overview.someDisksMissing").arg(root.missingRepositories.map(function(r) { return root.repoLabel(r.url) }).join(", "))
          }

          // A password only this machine knows.
          Column {
            visible: root.passwordOnlyHere.length > 0 && root.otherMachines.length === 0 && !root.running
            width: parent.width
            spacing: Style.space(6)

            Hint {
              width: parent.width
              color: root.accent
              text: strings.t("recovery.passwordWarning").arg(root.passwordOnlyHere.map(function(r) { return root.repoLabel(r.url) }).join(", "))
            }

            Ui.Button {
              text: strings.t("recovery.openRepository")
              foreground: root.fg
              accent: root.accent
              bordered: true
              fontSize: Style.font.bodySmall
              onClicked: {
                root.repoOpen = String(root.passwordOnlyHere[0].id)
                root.tab = "repository"
              }
            }
          }

          // A repository with backups of other machines only: offer the set-up.
          Column {
            visible: root.otherMachines.length > 0 && !root.running && !root.restoring
            width: parent.width
            spacing: Style.space(6)

            Hint {
              width: parent.width
              color: root.accent
              text: strings.t("setupMachine.offer").arg(root.otherMachines.join(", "))
            }

            Ui.Button {
              text: strings.t("setupMachine.start")
              tooltipText: strings.t("setupMachine.hint")
              foreground: root.fg
              accent: root.accent
              bordered: true
              fontSize: Style.font.bodySmall
              onClicked: root.setupMachine()
            }
          }

          // ---- progress ------------------------------------------------
          Column {
            visible: root.running
            width: parent.width
            spacing: Style.space(4)

            Rectangle {
              width: parent.width
              height: Style.space(6)
              radius: height / 2
              color: root.faint

              Rectangle {
                width: parent.width * Math.max(0, Math.min(100, Number(root.progress.percent || 0))) / 100
                height: parent.height
                radius: parent.radius
                color: root.accent
                Behavior on width { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutCubic } }
              }
            }

            Label {
              width: parent.width
              visible: Number(root.progress.repoCount || 0) > 1
              color: root.dim
              font.pixelSize: Style.font.caption
              elide: Text.ElideMiddle
              text: strings.t("progress.repo")
                .arg(root.repoLabel(root.progress.repoUrl))
                .arg(Commons.I18n.formatNumber(Number(root.progress.repoIndex || 0)))
                .arg(Commons.I18n.formatNumber(Number(root.progress.repoCount || 0)))
            }

            Label {
              width: parent.width
              color: root.dim
              font.pixelSize: Style.font.caption
              text: strings.t("progress.detail")
                .arg(Commons.I18n.formatNumber(Number(root.progress.percent || 0)))
                .arg(Commons.I18n.formatNumber(Number(root.progress.filesDone || 0)))
                .arg(Commons.I18n.formatNumber(Number(root.progress.totalFiles || 0)))
                .arg(root.formatBytes(root.progress.bytesDone))
                .arg(root.formatBytes(root.progress.totalBytes))
                + (Number(root.progress.secondsRemaining || 0) > 0
                  ? "  ·  " + strings.t("progress.remaining").arg(root.formatDuration(root.progress.secondsRemaining)) : "")
            }

            Label {
              width: parent.width
              visible: String(root.progress.current || "") !== ""
              color: root.dim
              font.pixelSize: Style.font.caption
              elide: Text.ElideMiddle
              text: String(root.progress.current || "")
            }
          }

          // ---- tabs ----------------------------------------------------
          Ui.ButtonGroup {
            width: parent.width
            value: root.tab
            foreground: root.fg
            accent: root.accent
            fontFamily: root.fontFamily
            focusable: false
            options: [
              { value: "overview", label: strings.t("tab.overview") },
              { value: "folders", label: strings.t("tab.folders") },
              { value: "schedule", label: strings.t("tab.schedule") },
              { value: "repository", label: strings.t("tab.repository") }
            ]
            onChanged: function(value) { root.tab = value }
          }

          Ui.PanelSeparator { width: parent.width; foreground: root.fg }

          // ---- overview ------------------------------------------------
          Column {
            visible: root.tab === "overview"
            width: parent.width
            spacing: Style.space(10)

            // Setup checklist, shown until restic, a repository and a password exist.
            Column {
              visible: root.statusLoaded && (root.status.resticInstalled !== true
                || root.status.configured !== true || root.status.passwordSet !== true)
              width: parent.width
              spacing: Style.space(6)

              Header { text: strings.t("setup.title") }

              Repeater {
                model: [
                  { done: root.status.resticInstalled === true, text: strings.t("setup.restic"),
                    action: strings.t("setup.install"), run: function() { root.installRestic() } },
                  { done: root.cfgRepositories.some(function(r) { return r.enabled === true }), text: strings.t("setup.repository"),
                    action: strings.t("setup.open"), run: function() { root.tab = "repository" } },
                  { done: root.status.passwordSet === true, text: strings.t("setup.password"),
                    action: strings.t("setup.open"), run: function() { root.tab = "repository" } },
                  { done: (root.cfg.paths || []).length > 0, text: strings.t("setup.folders"),
                    action: strings.t("setup.open"), run: function() { root.tab = "folders" } }
                ]

                delegate: Item {
                  id: setupRow
                  required property var modelData
                  width: parent.width
                  height: Math.max(setupLabel.implicitHeight, setupButton.implicitHeight)

                  Label {
                    id: setupLabel
                    anchors.left: parent.left
                    anchors.right: setupButton.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    text: (setupRow.modelData.done ? String.fromCodePoint(0xF012C) : String.fromCodePoint(0xF0130))
                      + "  " + setupRow.modelData.text
                    color: setupRow.modelData.done ? root.dim : root.fg
                  }

                  Ui.Button {
                    id: setupButton
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !setupRow.modelData.done
                    text: setupRow.modelData.action
                    foreground: root.fg
                    accent: root.accent
                    fontSize: Style.font.bodySmall
                    onClicked: setupRow.modelData.run()
                  }
                }
              }

              Ui.PanelSeparator { width: parent.width; foreground: root.fg }
            }

            // Stat tiles
            Grid {
              width: parent.width
              columns: 2
              columnSpacing: Style.space(10)
              rowSpacing: Style.space(8)

              Repeater {
                model: [
                  { label: strings.t("stat.nextRun"), value: root.scheduleSummary() },
                  { label: strings.t("stat.snapshots"), value: root.snapshots.count !== undefined
                    ? Commons.I18n.formatNumber(Number(root.snapshots.count)) : "–" },
                  { label: strings.t("stat.repoSize"), value: Number(root.snapshots.repoSize || 0) > 0
                    ? root.formatBytes(root.snapshots.repoSize) : "–" },
                  { label: strings.t("stat.lastAdded"), value: root.last && root.last.result !== "failed"
                    && root.last.result !== "skipped" ? root.formatBytes(root.last.dataAdded) : "–" }
                ]

                delegate: Rectangle {
                  id: statTile
                  required property var modelData
                  width: (contentColumn.width - Style.space(10)) / 2
                  height: statColumn.implicitHeight + Style.space(14)
                  radius: Style.cornerRadius
                  color: root.faint

                  Column {
                    id: statColumn
                    anchors.fill: parent
                    anchors.margins: Style.space(7)
                    spacing: Style.space(2)

                    Label { width: parent.width; text: statTile.modelData.label; color: root.dim; font.pixelSize: Style.font.caption }
                    Label { width: parent.width; text: statTile.modelData.value; font.pixelSize: Style.font.subtitle; font.bold: true }
                  }
                }
              }
            }

            Hint {
              width: parent.width
              visible: root.last !== null && String(root.last ? root.last.message : "") !== ""
              color: root.last && root.last.result === "failed" ? root.urgent : root.dim
              text: root.last ? String(root.last.message || "") : ""
            }

            // Which repository's snapshots and size the tiles above and the list below show.
            Ui.ButtonGroup {
              visible: root.repositories.length > 1
              width: parent.width
              value: root.viewRepoId
              foreground: root.fg
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              focusable: false
              options: root.repositories.map(function(r) { return { value: String(r.id), label: root.shortLabel(r.url) } })
              onChanged: function(value) { root.viewRepo = value; root.changesOpen = "" }
            }

            // Snapshots
            Item {
              width: parent.width
              height: Math.max(snapshotsHeader.implicitHeight, refreshButton.size)

              Header {
                id: snapshotsHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t("snapshots.title")
              }

              Ui.PanelActionButton {
                id: refreshButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: String.fromCodePoint(0xF0450) // refresh
                tooltipText: strings.t("snapshots.refresh")
                foreground: root.fg
                fontFamily: root.fontFamily
                enabled: !root.busy && root.status.resticInstalled === true && root.viewRepoId !== ""
                onClicked: root.refreshSnapshots(root.viewRepoId)
              }
            }

            Hint {
              width: parent.width
              visible: String(root.snapshots.error || "") !== ""
              color: root.urgent
              text: strings.t("snapshots.error").arg(String(root.snapshots.error || ""))
            }

            Hint {
              width: parent.width
              visible: root.snapshotItems.length === 0 && String(root.snapshots.error || "") === ""
              text: strings.t("snapshots.empty")
            }

            Repeater {
              model: root.snapshotItems.slice(0, 6)

              delegate: Column {
                id: snapshotRow
                required property var modelData
                readonly property string snapshotId: String(modelData.id || "")
                readonly property string changesKey: root.changesKey(snapshotId)
                readonly property bool expanded: root.changesOpen === changesKey
                readonly property var result: root.changes[changesKey] || null
                readonly property bool ready: result !== null && !result.loading && !result.error
                readonly property var items: ready && Array.isArray(result.items) ? result.items : []
                width: contentColumn.width
                spacing: Style.space(6)

                Item {
                  width: parent.width
                  height: Math.max(snapshotText.implicitHeight, restoreButton.implicitHeight)

                  Column {
                    id: snapshotText
                    anchors.left: parent.left
                    anchors.right: snapshotButtons.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter

                    Label {
                      width: parent.width
                      text: root.formatDate(snapshotRow.modelData.time)
                    }

                    Label {
                      width: parent.width
                      color: root.dim
                      font.pixelSize: Style.font.caption
                      text: snapshotRow.snapshotId + "  ·  "
                        + strings.t("snapshots.added").arg(root.formatBytes(snapshotRow.modelData.dataAdded))
                    }
                  }

                  Row {
                    id: snapshotButtons
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(4)

                    Ui.Button {
                      text: strings.t("action.changes")
                      tooltipText: strings.t("changes.hint")
                      foreground: root.fg
                      accent: root.accent
                      selected: snapshotRow.expanded
                      fontSize: Style.font.bodySmall
                      onClicked: root.toggleChanges(snapshotRow.snapshotId)
                    }

                    Ui.Button {
                      id: restoreButton
                      text: strings.t("action.restore")
                      tooltipText: strings.t("snapshots.restoreHint")
                      foreground: root.fg
                      accent: root.accent
                      fontSize: Style.font.bodySmall
                      enabled: !root.restoring
                      onClicked: root.restore(snapshotRow.snapshotId)
                    }

                    Ui.PanelActionButton {
                      anchors.verticalCenter: parent.verticalCenter
                      iconText: String.fromCodePoint(0xF0F9C) // home import
                      tooltipText: strings.t("snapshots.restoreHomeHint")
                      foreground: root.fg
                      fontFamily: root.fontFamily
                      enabled: !root.restoring && !root.status.running
                      onClicked: root.restoreHome(snapshotRow.snapshotId)
                    }
                  }
                }

                // What changed since the previous snapshot.
                Rectangle {
                  visible: snapshotRow.expanded
                  width: parent.width
                  height: changesColumn.implicitHeight + Style.space(14)
                  radius: Style.cornerRadius
                  color: root.faint

                  Column {
                    id: changesColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Style.space(7)
                    spacing: Style.space(3)

                    Hint {
                      width: parent.width
                      visible: snapshotRow.result !== null && snapshotRow.result.loading === true
                      text: strings.t("changes.loading")
                    }

                    Hint {
                      width: parent.width
                      visible: snapshotRow.result !== null && !!snapshotRow.result.error
                      color: root.urgent
                      text: snapshotRow.result && snapshotRow.result.error ? String(snapshotRow.result.error) : ""
                    }

                    Hint {
                      width: parent.width
                      visible: snapshotRow.ready
                      text: snapshotRow.ready ? root.changesSummary(snapshotRow.result) : ""
                    }

                    Hint {
                      width: parent.width
                      visible: snapshotRow.ready && !snapshotRow.result.first && snapshotRow.items.length === 0
                      text: strings.t("changes.none")
                    }

                    Repeater {
                      model: snapshotRow.expanded
                        ? (root.changesShowAll ? snapshotRow.items : snapshotRow.items.slice(0, root.changesPreview))
                        : []

                      delegate: Item {
                        id: changeRow
                        required property var modelData
                        width: changesColumn.width
                        height: changePath.implicitHeight

                        Label {
                          id: changeMark
                          width: Style.space(14)
                          anchors.left: parent.left
                          font.pixelSize: Style.font.caption
                          font.bold: true
                          color: root.changeColor(changeRow.modelData.change)
                          text: root.changeGlyph(changeRow.modelData.change)
                        }

                        Label {
                          id: changePath
                          anchors.left: changeMark.right
                          anchors.right: parent.right
                          font.pixelSize: Style.font.caption
                          elide: Text.ElideMiddle
                          text: String(changeRow.modelData.path || "")
                            + (Number(changeRow.modelData.files || 0) > 0
                              ? "  (" + strings.tn("changes.files", Number(changeRow.modelData.files))
                                  .arg(Commons.I18n.formatNumber(Number(changeRow.modelData.files))) + ")"
                              : "")
                        }
                      }
                    }

                    Hint {
                      width: parent.width
                      visible: snapshotRow.ready && Number(snapshotRow.result.hidden || 0) > 0
                        && (root.changesShowAll || snapshotRow.items.length <= root.changesPreview)
                      text: snapshotRow.ready
                        ? strings.t("changes.hidden").arg(Commons.I18n.formatNumber(Number(snapshotRow.result.hidden || 0)))
                        : ""
                    }

                    Flow {
                      visible: snapshotRow.ready
                      width: parent.width
                      spacing: Style.space(6)

                      Ui.Button {
                        visible: snapshotRow.items.length > root.changesPreview
                        text: root.changesShowAll
                          ? strings.t("changes.showFewer")
                          : strings.t("changes.showAll").arg(Commons.I18n.formatNumber(
                              snapshotRow.items.length + Number(snapshotRow.result ? snapshotRow.result.hidden || 0 : 0)))
                        foreground: root.fg
                        accent: root.accent
                        fontSize: Style.font.bodySmall
                        onClicked: root.changesShowAll = !root.changesShowAll
                      }

                      Ui.Button {
                        text: strings.t("changes.terminal")
                        tooltipText: strings.t("changes.terminalHint")
                        foreground: root.fg
                        accent: root.accent
                        bordered: true
                        fontSize: Style.font.bodySmall
                        onClicked: root.openChangesInTerminal(snapshotRow.snapshotId)
                      }
                    }
                  }
                }
              }
            }
          }

          // ---- folders -------------------------------------------------
          Column {
            visible: root.tab === "folders"
            width: parent.width
            spacing: Style.space(8)

            Header { text: strings.t("folders.title") }

            Hint {
              width: parent.width
              visible: (root.cfg.paths || []).length === 0
              text: strings.t("folders.empty")
            }

            Repeater {
              model: root.cfg.paths || []

              delegate: Item {
                id: pathRow
                required property var modelData
                width: contentColumn.width
                height: Math.max(pathLabel.implicitHeight, removePath.size)

                Label {
                  id: pathLabel
                  anchors.left: parent.left
                  anchors.right: removePath.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  elide: Text.ElideMiddle
                  text: String.fromCodePoint(0xF024B) + "  " + String(pathRow.modelData)
                }

                Ui.PanelActionButton {
                  id: removePath
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  iconText: String.fromCodePoint(0xF0156) // close
                  tooltipText: strings.t("action.remove")
                  foreground: root.fg
                  fontFamily: root.fontFamily
                  onClicked: {
                    var value = String(pathRow.modelData)
                    root.edit(function(next) { next.paths = next.paths.filter(function(p) { return p !== value }) })
                  }
                }
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Ui.TextField {
                id: pathInput
                width: parent.width - addPathButton.width - browseButton.width - parent.spacing * 2
                placeholderText: strings.t("folders.placeholder")
                foreground: root.fg
                accent: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                onAccepted: if (root.addPath(text)) text = ""
                Keys.onEscapePressed: keyCatcher.forceActiveFocus()
              }

              Ui.Button {
                id: addPathButton
                text: strings.t("action.add")
                foreground: root.fg
                accent: root.accent
                bordered: true
                onClicked: if (root.addPath(pathInput.text)) pathInput.text = ""
              }

              Ui.Button {
                id: browseButton
                visible: root.status.folderPicker === true
                width: visible ? implicitWidth : 0
                text: strings.t("action.browse")
                foreground: root.fg
                accent: root.accent
                bordered: true
                onClicked: root.browseFolder()
              }
            }

            // Dotfiles: every ~/.* entry except known caches and toolchains,
            // worked out again at each backup, with a size limit for the rest.
            Ui.PanelSeparator { width: parent.width; foreground: root.fg }

            Ui.Toggle {
              width: parent.width
              label: strings.t("dotfiles.title")
              description: strings.t("dotfiles.hint").arg(Commons.I18n.formatNumber(Number(root.dotfilesCfg.maxSizeMB || 500)))
              checked: root.dotfilesOn
              foreground: root.fg
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: root.toggleDotfiles()
            }

            Item {
              visible: root.dotfilesOn
              width: parent.width
              height: Math.max(dotfilesSummary.implicitHeight, dotfilesScanButton.size)

              Hint {
                id: dotfilesSummary
                anchors.left: parent.left
                anchors.right: dotfilesScanButton.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                text: !root.dotfilesScan
                  ? strings.t("dotfiles.notScanned")
                  : strings.t("dotfiles.summary")
                      .arg(Commons.I18n.formatNumber(root.dotfilesIncluded.length))
                      .arg(root.formatBytes(root.dotfilesIncluded.reduce(function(sum, item) { return sum + Number(item.bytes || 0) }, 0)))
                      .arg(Commons.I18n.formatNumber(root.dotfileItems.length - root.dotfilesIncluded.length
                        - root.dotfileItems.filter(function(item) { return item.effective === "covered" }).length))
              }

              Ui.PanelActionButton {
                id: dotfilesScanButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: String.fromCodePoint(0xF0450) // refresh
                tooltipText: strings.t("dotfiles.scan")
                foreground: root.fg
                fontFamily: root.fontFamily
                enabled: !root.busy
                onClicked: root.scanDotfiles()
              }
            }

            // Over the size limit: shown until included or skipped for good.
            Hint {
              visible: root.dotfilesOn && root.dotfilesFlagged.length > 0
              width: parent.width
              color: root.accent
              text: strings.tn("dotfiles.flagged", root.dotfilesFlagged.length)
                .arg(Commons.I18n.formatNumber(root.dotfilesFlagged.length))
            }

            Repeater {
              model: root.dotfilesOn
                ? (root.showAllDotfiles ? root.dotfileItems : root.dotfilesFlagged)
                : []

              delegate: Item {
                id: dotfileRow
                required property var modelData
                readonly property string effective: String(modelData.effective)
                readonly property bool backedUp: root.dotfileBackedUp(effective)
                width: contentColumn.width
                height: Math.max(dotfileText.implicitHeight, dotfileButton.implicitHeight)

                Column {
                  id: dotfileText
                  anchors.left: parent.left
                  anchors.right: dotfileButton.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter

                  Label {
                    width: parent.width
                    elide: Text.ElideMiddle
                    font.pixelSize: Style.font.bodySmall
                    color: dotfileRow.backedUp ? root.fg : root.dim
                    text: root.dotfileLabel(dotfileRow.modelData)
                  }

                  Label {
                    width: parent.width
                    font.pixelSize: Style.font.caption
                    color: dotfileRow.effective === "large" || dotfileRow.effective === "slow" ? root.accent : root.dim
                    text: strings.t("dotfiles.status." + dotfileRow.effective)
                  }
                }

                Ui.Button {
                  id: dotfileButton
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  visible: dotfileRow.effective !== "covered"
                  text: dotfileRow.backedUp ? strings.t("dotfiles.skip") : strings.t("dotfiles.include")
                  foreground: root.fg
                  accent: root.accent
                  bordered: !dotfileRow.backedUp
                  fontSize: Style.font.bodySmall
                  onClicked: root.setDotfile(dotfileRow.modelData, !dotfileRow.backedUp)
                }
              }
            }

            Flow {
              visible: root.dotfilesOn && root.dotfileItems.length > 0
              width: parent.width
              spacing: Style.space(6)

              Ui.Button {
                text: root.showAllDotfiles
                  ? strings.t("dotfiles.hideAll")
                  : strings.t("dotfiles.showAll").arg(Commons.I18n.formatNumber(root.dotfileItems.length))
                foreground: root.fg
                accent: root.accent
                fontSize: Style.font.bodySmall
                onClicked: root.showAllDotfiles = !root.showAllDotfiles
              }
            }

            Ui.NumberField {
              visible: root.dotfilesOn
              label: strings.t("dotfiles.maxSize")
              value: Number(root.dotfilesCfg.maxSizeMB || 500)
              from: 1
              to: 100000
              stepSize: 100
              foreground: root.fg
              accent: root.accent
              fontFamily: root.fontFamily
              fieldWidth: Style.space(120)
              onModified: function(value) { root.edit(function(next) { next.dotfiles.maxSizeMB = value }) }
            }

            Hint {
              visible: root.dotfilesOn
              width: parent.width
              text: strings.t("dotfiles.note")
            }

            Ui.PanelSeparator { width: parent.width; foreground: root.fg }

            Header { text: strings.t("excludes.title") }
            Hint { width: parent.width; text: strings.t("excludes.hint") }

            Item {
              visible: root.missingDeveloperExcludes > 0
              width: parent.width
              height: Math.max(presetHint.implicitHeight, presetButton.implicitHeight)

              Hint {
                id: presetHint
                anchors.left: parent.left
                anchors.right: presetButton.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t("excludes.presetHint")
              }

              Ui.Button {
                id: presetButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t("excludes.preset")
                tooltipText: root.developerExcludes.join("  ")
                foreground: root.fg
                accent: root.accent
                bordered: true
                fontSize: Style.font.bodySmall
                onClicked: root.addDeveloperExcludes()
              }
            }

            Flow {
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: root.cfg.excludes || []

                delegate: Ui.Button {
                  id: excludeChip
                  required property var modelData
                  text: String(excludeChip.modelData) + "  " + String.fromCodePoint(0xF0156)
                  tooltipText: strings.t("action.remove")
                  foreground: root.fg
                  accent: root.accent
                  bordered: true
                  fontSize: Style.font.bodySmall
                  onClicked: {
                    var value = String(excludeChip.modelData)
                    root.edit(function(next) { next.excludes = next.excludes.filter(function(p) { return p !== value }) })
                  }
                }
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Ui.TextField {
                id: excludeInput
                width: parent.width - addExcludeButton.width - parent.spacing
                placeholderText: strings.t("excludes.placeholder")
                foreground: root.fg
                accent: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                onAccepted: if (root.addExclude(text)) text = ""
                Keys.onEscapePressed: keyCatcher.forceActiveFocus()
              }

              Ui.Button {
                id: addExcludeButton
                text: strings.t("action.add")
                foreground: root.fg
                accent: root.accent
                bordered: true
                onClicked: if (root.addExclude(excludeInput.text)) excludeInput.text = ""
              }
            }

            // Git repositories found in the folders above. Their list goes
            // into every backup so "Clone missing repos" can rebuild them.
            Ui.PanelSeparator { visible: root.options.repoManifest === true; width: parent.width; foreground: root.fg }

            Item {
              visible: root.options.repoManifest === true
              width: parent.width
              height: Math.max(reposHeader.implicitHeight, scanButton.size)

              Header {
                id: reposHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t("repos.title")
              }

              MouseArea {
                anchors.left: parent.left
                anchors.right: reposExpand.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                enabled: root.repoItems.length > 0
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.reposExpanded = !root.reposExpanded
              }

              Ui.PanelActionButton {
                id: reposExpand
                anchors.right: scanButton.left
                anchors.verticalCenter: parent.verticalCenter
                visible: root.repoItems.length > 0
                iconText: String.fromCodePoint(root.reposExpanded ? 0xF0143 : 0xF0140) // chevron up / down
                tooltipText: root.reposExpanded ? strings.t("repos.collapse") : strings.t("repos.expand")
                foreground: root.fg
                fontFamily: root.fontFamily
                onClicked: root.reposExpanded = !root.reposExpanded
              }

              Ui.PanelActionButton {
                id: scanButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: String.fromCodePoint(0xF0450) // refresh
                tooltipText: strings.t("repos.scan")
                foreground: root.fg
                fontFamily: root.fontFamily
                enabled: !root.busy
                onClicked: root.scanRepos()
              }
            }

            Hint {
              visible: root.options.repoManifest === true
              width: parent.width
              text: root.repos.count === undefined
                ? strings.t("repos.notScanned")
                : strings.tn("repos.summary", Number(root.repos.count))
                    .arg(Commons.I18n.formatNumber(Number(root.repos.count)))
                  + (Number(root.repos.dirty || 0) + Number(root.repos.unpushed || 0) > 0
                    ? "  ·  " + strings.t("repos.attention")
                        .arg(Commons.I18n.formatNumber(Number(root.repos.dirty || 0)))
                        .arg(Commons.I18n.formatNumber(Number(root.repos.unpushed || 0)))
                    : "")
            }

            Repeater {
              model: root.options.repoManifest === true && root.reposExpanded
                ? (root.showAllRepos ? root.repoItems : root.repoItems.filter(function(r) {
                    return r.dirty || Number(r.unpushed) > 0 || Number(r.stashes) > 0 || !r.url || r.kind !== "repo"
                  }))
                : []

              delegate: Column {
                id: repoRow
                required property var modelData
                width: contentColumn.width

                Label {
                  width: parent.width
                  elide: Text.ElideMiddle
                  text: String(repoRow.modelData.path) + (repoRow.modelData.branch ? "  (" + String(repoRow.modelData.branch) + ")" : "")
                }

                Label {
                  width: parent.width
                  elide: Text.ElideMiddle
                  font.pixelSize: Style.font.caption
                  color: root.repoBadges(repoRow.modelData).length > 0 ? root.accent : root.dim
                  text: root.repoBadges(repoRow.modelData).length > 0
                    ? root.repoBadges(repoRow.modelData).join("  ·  ")
                    : String(repoRow.modelData.url || "")
                }
              }
            }

            Flow {
              visible: root.options.repoManifest === true && root.repoItems.length > 0
              width: parent.width
              spacing: Style.space(6)

              Ui.Button {
                visible: root.reposExpanded
                text: root.showAllRepos ? strings.t("repos.showAttention") : strings.t("repos.showAll")
                foreground: root.fg
                accent: root.accent
                fontSize: Style.font.bodySmall
                onClicked: root.showAllRepos = !root.showAllRepos
              }

              Ui.Button {
                text: strings.t("repos.clone")
                tooltipText: strings.t("repos.cloneHint")
                foreground: root.fg
                accent: root.accent
                bordered: true
                fontSize: Style.font.bodySmall
                enabled: root.status.resticInstalled === true && root.viewRepoInfo !== null && root.viewRepoInfo.passwordSet === true
                onClicked: root.cloneMissingRepos()
              }
            }

            Hint {
              visible: root.options.repoManifest === true && root.reposExpanded && root.repoItems.length > 0
              width: parent.width
              text: strings.t("repos.hint")
            }

            // Installed software: packages, flatpaks, enabled units, groups
            // and Omarchy's channel, theme, font and plugins. The list goes
            // into every backup so a new machine can install the same things.
            Ui.PanelSeparator { visible: root.options.softwareList === true; width: parent.width; foreground: root.fg }

            Item {
              visible: root.options.softwareList === true
              width: parent.width
              height: Math.max(softwareHeader.implicitHeight, softwareScanButton.size)

              Header {
                id: softwareHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: strings.t("software.title")
              }

              Ui.PanelActionButton {
                id: softwareScanButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: String.fromCodePoint(0xF0450) // refresh
                tooltipText: strings.t("software.scan")
                foreground: root.fg
                fontFamily: root.fontFamily
                enabled: !root.busy
                onClicked: root.scanSoftware()
              }
            }

            Hint {
              visible: root.options.softwareList === true
              width: parent.width
              text: !root.software || !root.software.counts
                ? strings.t("software.notScanned")
                : strings.t("software.summary")
                    .arg(Commons.I18n.formatNumber(Number(root.software.counts.native || 0)))
                    .arg(Commons.I18n.formatNumber(Number(root.software.counts.foreign || 0)))
                    .arg(Commons.I18n.formatNumber(Number(root.software.counts.flatpaks || 0)))
                    .arg(Commons.I18n.formatNumber(Number(root.software.counts.units || 0)))
                    .arg(Commons.I18n.formatNumber(Number(root.software.counts.plugins || 0)))
            }

            Ui.Button {
              visible: root.options.softwareList === true
              text: strings.t("software.install")
              tooltipText: strings.t("software.installHint")
              foreground: root.fg
              accent: root.accent
              bordered: true
              fontSize: Style.font.bodySmall
              enabled: root.status.resticInstalled === true && root.viewRepoInfo !== null && root.viewRepoInfo.passwordSet === true
              onClicked: root.installMissingSoftware()
            }
          }

          // ---- schedule ------------------------------------------------
          Column {
            visible: root.tab === "schedule"
            width: parent.width
            spacing: Style.space(8)

            Header { text: strings.t("schedule.frequency") }

            Ui.ButtonGroup {
              width: parent.width
              value: String(root.schedule.frequency || "off")
              foreground: root.fg
              accent: root.accent
              fontFamily: root.fontFamily
              focusable: false
              options: [
                { value: "off", label: strings.t("schedule.off") },
                { value: "hourly", label: strings.t("schedule.hourly") },
                { value: "daily", label: strings.t("schedule.daily") },
                { value: "weekly", label: strings.t("schedule.weekly") }
              ]
              onChanged: function(value) { root.edit(function(next) { next.schedule.frequency = value }) }
            }

            Row {
              visible: String(root.schedule.frequency || "off") !== "off"
              width: parent.width
              spacing: Style.space(8)

              Label {
                anchors.verticalCenter: parent.verticalCenter
                text: String(root.schedule.frequency) === "hourly" ? strings.t("schedule.minute") : strings.t("schedule.time")
              }

              Ui.TextField {
                id: timeInput
                width: Style.space(90)
                text: String(root.schedule.time || "02:00")
                foreground: root.fg
                accent: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                validator: RegularExpressionValidator { regularExpression: /^([01][0-9]|2[0-3]):[0-5][0-9]$/ }
                onEditingFinished: {
                  var value = text
                  if (acceptableInput && value !== String(root.schedule.time))
                    root.edit(function(next) { next.schedule.time = value })
                }
                Keys.onEscapePressed: keyCatcher.forceActiveFocus()
              }

              Hint {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - timeInput.width - Style.space(120)
                text: String(root.schedule.frequency) === "hourly"
                  ? strings.t("schedule.hourlyHint").arg(String(root.schedule.time || "00:00").split(":")[1])
                  : strings.t("schedule.timeHint")
              }
            }

            Ui.ButtonGroup {
              visible: String(root.schedule.frequency) === "weekly"
              width: parent.width
              value: String(root.schedule.weekday || "Mon")
              foreground: root.fg
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              focusable: false
              options: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"].map(function(day) {
                return { value: day, label: strings.t("weekday." + day) }
              })
              onChanged: function(value) { root.edit(function(next) { next.schedule.weekday = value }) }
            }

            Ui.PanelSeparator { width: parent.width; foreground: root.fg }

            Header { text: strings.t("retention.title") }
            Hint { width: parent.width; text: strings.t("retention.hint") }

            Grid {
              width: parent.width
              columns: 4
              columnSpacing: Style.space(8)

              Repeater {
                model: ["keepLast", "keepDaily", "keepWeekly", "keepMonthly"]

                delegate: Ui.NumberField {
                  id: keepField
                  required property string modelData
                  label: strings.t("retention." + keepField.modelData)
                  value: Number(root.retention[keepField.modelData] || 0)
                  from: 0
                  to: 999
                  foreground: root.fg
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fieldWidth: (contentColumn.width - Style.space(24)) / 4
                  onModified: function(value) {
                    var key = keepField.modelData
                    root.edit(function(next) { next.retention[key] = value })
                  }
                }
              }
            }

            Ui.PanelSeparator { width: parent.width; foreground: root.fg }

            Header { text: strings.t("options.title") }

            Repeater {
              model: ["skipOnBattery", "notify", "oneFileSystem", "repoManifest", "softwareList"]

              delegate: Ui.Toggle {
                id: optionToggle
                required property string modelData
                width: contentColumn.width
                label: strings.t("options." + optionToggle.modelData)
                description: strings.t("options." + optionToggle.modelData + "Hint")
                checked: root.options[optionToggle.modelData] === true
                foreground: root.fg
                accent: root.accent
                fontFamily: root.fontFamily
                onClicked: {
                  var key = optionToggle.modelData
                  root.edit(function(next) { next.options[key] = !next.options[key] })
                }
              }
            }
          }

          // ---- repository ----------------------------------------------
          Column {
            visible: root.tab === "repository"
            width: parent.width
            spacing: Style.space(8)

            Header { text: strings.t("repo.title") }
            Hint { width: parent.width; text: strings.t("repo.listHint") }

            Hint {
              width: parent.width
              visible: root.cfgRepositories.length === 0
              text: strings.t("repo.empty")
            }

            Repeater {
              model: root.cfgRepositories

              delegate: Rectangle {
                id: repoCard
                required property var modelData
                readonly property string repoId: String(modelData.id)
                readonly property var info: root.repoInfo(repoId)
                // Saved, with the same location as in the editor: only then
                // can the helper act on it.
                readonly property bool saved: info !== null && String(info.url) === String(modelData.url)
                readonly property bool expanded: root.repoOpen === repoId
                width: contentColumn.width
                height: repoCardColumn.implicitHeight + Style.space(14)
                radius: Style.cornerRadius
                color: root.faint

                Column {
                  id: repoCardColumn
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.margins: Style.space(7)
                  spacing: Style.space(4)

                  Item {
                    width: parent.width
                    height: Math.max(repoSwitch.implicitHeight, repoTitle.implicitHeight, repoRemove.size)

                    Ui.ToggleSwitch {
                      id: repoSwitch
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      checked: repoCard.modelData.enabled === true
                      foreground: root.fg
                      accent: root.accent
                      onToggled: root.setRepository(repoCard.repoId, "enabled", !repoCard.modelData.enabled)
                    }

                    Label {
                      id: repoTitle
                      anchors.left: repoSwitch.right
                      anchors.leftMargin: Style.space(8)
                      anchors.right: repoExpand.left
                      anchors.rightMargin: Style.space(6)
                      anchors.verticalCenter: parent.verticalCenter
                      elide: Text.ElideMiddle
                      color: repoCard.modelData.enabled === true ? root.fg : root.dim
                      text: root.maskUrl(repoCard.modelData.url)
                    }

                    Ui.PanelActionButton {
                      id: repoExpand
                      anchors.right: repoRemove.left
                      anchors.verticalCenter: parent.verticalCenter
                      iconText: String.fromCodePoint(repoCard.expanded ? 0xF0143 : 0xF0140) // chevron up / down
                      tooltipText: strings.t("repo.details")
                      foreground: root.fg
                      fontFamily: root.fontFamily
                      onClicked: root.repoOpen = repoCard.expanded ? "" : repoCard.repoId
                    }

                    Ui.PanelActionButton {
                      id: repoRemove
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      iconText: String.fromCodePoint(0xF0156) // close
                      tooltipText: strings.t("repo.remove")
                      foreground: root.fg
                      fontFamily: root.fontFamily
                      onClicked: root.removeRepository(repoCard.repoId)
                    }
                  }

                  Hint {
                    width: parent.width
                    color: root.repoNeedsAttention(repoCard.modelData, repoCard.info, repoCard.saved) ? root.urgent : root.dim
                    text: root.repoStateLine(repoCard.modelData, repoCard.info, repoCard.saved)
                  }

                  Hint {
                    width: parent.width
                    visible: text !== ""
                    text: root.repoActivityLine(repoCard.info, repoCard.saved)
                  }

                  // Location, password and actions.
                  Column {
                    visible: repoCard.expanded
                    width: parent.width
                    spacing: Style.space(6)
                    topPadding: Style.space(4)

                    Ui.TextField {
                      width: parent.width
                      text: root.maskUrl(repoCard.modelData.url)
                      placeholderText: strings.t("repo.placeholder")
                      foreground: root.fg
                      accent: root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      onActiveFocusChanged: root.repoFieldFocus = activeFocus
                      onEditingFinished: {
                        var value = root.unmaskUrl(text.trim(), String(repoCard.modelData.url))
                        if (value !== "" && value !== String(repoCard.modelData.url))
                          root.setRepository(repoCard.repoId, "url", value)
                      }
                      Keys.onEscapePressed: keyCatcher.forceActiveFocus()
                    }

                    Row {
                      visible: repoCard.saved
                      width: parent.width
                      spacing: Style.space(6)

                      Ui.TextField {
                        id: repoPassword
                        width: parent.width - repoPasswordButton.width - parent.spacing
                        password: true
                        placeholderText: repoCard.saved && repoCard.info.passwordSet === true
                          ? strings.t("repo.passwordReplace") : strings.t("repo.passwordNew")
                        foreground: root.fg
                        accent: root.accent
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        onActiveFocusChanged: root.repoFieldFocus = activeFocus
                        onAccepted: root.savePassword(repoCard.repoId, repoPassword)
                        Keys.onEscapePressed: { text = ""; keyCatcher.forceActiveFocus() }
                      }

                      Ui.Button {
                        id: repoPasswordButton
                        text: strings.t("action.savePassword")
                        foreground: root.fg
                        accent: root.accent
                        bordered: true
                        fontSize: Style.font.bodySmall
                        enabled: repoPassword.text !== ""
                        onClicked: root.savePassword(repoCard.repoId, repoPassword)
                      }
                    }

                    Hint {
                      width: parent.width
                      text: !repoCard.saved ? strings.t("repo.saveToContinue")
                        : repoCard.info.passwordSet === true
                          ? strings.t("repo.passwordStored").arg(repoCard.info.passwordSource === "keyring"
                            ? strings.t("repo.passwordKeyring") : strings.t("repo.passwordFile"))
                          : strings.t("repo.passwordMissing")
                    }

                    Ui.Toggle {
                      visible: repoCard.saved && repoCard.info.passwordSet === true
                      width: parent.width
                      label: strings.t("recovery.saved")
                      description: strings.t("recovery.savedHint")
                      checked: repoCard.modelData.passwordSaved === true
                      foreground: root.fg
                      accent: root.accent
                      fontFamily: root.fontFamily
                      onClicked: root.setRepository(repoCard.repoId, "passwordSaved", repoCard.modelData.passwordSaved !== true)
                    }

                    Ui.TextField {
                      visible: repoCard.modelData.passwordSaved === true
                      width: parent.width
                      text: String(repoCard.modelData.passwordNote || "")
                      placeholderText: strings.t("recovery.notePlaceholder")
                      maximumLength: 120
                      foreground: root.fg
                      accent: root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      onActiveFocusChanged: root.repoFieldFocus = activeFocus
                      onEditingFinished: {
                        var value = text.trim()
                        if (value !== String(repoCard.modelData.passwordNote || ""))
                          root.setRepository(repoCard.repoId, "passwordNote", value)
                      }
                      Keys.onEscapePressed: keyCatcher.forceActiveFocus()
                    }

                    Flow {
                      visible: repoCard.saved
                      width: parent.width
                      spacing: Style.space(6)

                      Ui.Button {
                        visible: repoCard.saved && repoCard.info.passwordSet === true
                        text: strings.t("recovery.showPassword")
                        tooltipText: strings.t("recovery.showPasswordHint")
                        foreground: root.fg
                        accent: root.accent
                        bordered: true
                        fontSize: Style.font.bodySmall
                        onClicked: root.showPassword(repoCard.repoId)
                      }

                      Ui.Button {
                        visible: repoCard.saved && repoCard.info.initialised !== true
                        text: strings.t("action.init")
                        tooltipText: strings.t("repo.initHint")
                        foreground: root.fg
                        accent: root.accent
                        bordered: true
                        fontSize: Style.font.bodySmall
                        enabled: !root.busy && root.status.resticInstalled === true && repoCard.saved
                          && repoCard.info.passwordSet === true && repoCard.info.diskMissing !== true
                        onClicked: root.initRepository(repoCard.repoId)
                      }

                      Ui.Button {
                        text: strings.t("repo.check")
                        tooltipText: strings.t("repo.checkHint")
                        foreground: root.fg
                        accent: root.accent
                        bordered: true
                        fontSize: Style.font.bodySmall
                        enabled: !root.busy && root.status.resticInstalled === true && repoCard.saved
                          && repoCard.info.passwordSet === true
                        onClicked: root.refreshSnapshots(repoCard.repoId)
                      }
                    }
                  }
                }
              }
            }

            Row {
              width: parent.width
              spacing: Style.space(6)

              Ui.TextField {
                id: newRepoInput
                width: parent.width - addRepoButton.width - parent.spacing
                placeholderText: strings.t("repo.placeholder")
                foreground: root.fg
                accent: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                onAccepted: if (root.addRepository(text)) text = ""
                Keys.onEscapePressed: keyCatcher.forceActiveFocus()
              }

              Ui.Button {
                id: addRepoButton
                text: strings.t("action.add")
                foreground: root.fg
                accent: root.accent
                bordered: true
                onClicked: if (root.addRepository(newRepoInput.text)) newRepoInput.text = ""
              }
            }

            Hint { width: parent.width; text: strings.t("repo.hint") }

            Ui.PanelSeparator { width: parent.width; foreground: root.fg }

            Flow {
              width: parent.width
              spacing: Style.space(6)

              Ui.Button {
                text: strings.t("action.openLog")
                foreground: root.fg
                accent: root.accent
                bordered: true
                onClicked: root.openLog()
              }

              Ui.Button {
                text: strings.t("recovery.sheet")
                tooltipText: strings.t("recovery.sheetHint")
                foreground: root.fg
                accent: root.accent
                bordered: true
                onClicked: root.recoverySheet()
              }

              Ui.Button {
                text: strings.t("setupMachine.start")
                tooltipText: strings.t("setupMachine.hint")
                foreground: root.fg
                accent: root.accent
                bordered: true
                enabled: root.status.resticInstalled === true && root.viewRepoInfo !== null
                  && root.viewRepoInfo.passwordSet === true && !root.running
                onClicked: root.setupMachine()
              }
            }

            Hint {
              width: parent.width
              text: strings.t("repo.pluginVersion").arg(String(root.status.version || "?")) + "  \u00b7  "
                + (root.status.resticInstalled === true
                  ? strings.t("repo.resticVersion").arg(String(root.status.resticVersion || ""))
                  : strings.t("repo.resticMissing"))
            }
          }

          // ---- footer --------------------------------------------------
          Label {
            width: parent.width
            visible: root.message !== ""
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            maximumLineCount: 4
            color: root.messageIsError ? root.urgent : root.dim
            font.pixelSize: Style.font.caption
            text: root.message
          }

          Item {
            visible: root.dirty
            width: parent.width
            height: saveButton.implicitHeight

            Label {
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              text: strings.t("footer.unsaved")
              color: root.dim
            }

            Row {
              anchors.right: parent.right
              spacing: Style.space(6)

              Ui.Button {
                text: strings.t("action.revert")
                foreground: root.fg
                accent: root.accent
                onClicked: { root.resetDraft(); root.message = "" }
              }

              Ui.Button {
                id: saveButton
                text: strings.t("action.save")
                foreground: root.fg
                accent: root.accent
                selected: true
                bordered: true
                enabled: !root.busy
                onClicked: root.save()
              }
            }
          }
        }
      }
    }
  }
}
