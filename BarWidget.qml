import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui

// Bar icon for the omabackup plugin. Owns the status poll and the helper
// runner; the panel reads `status` from here and calls `runHelper()`.
Ui.BarWidget {
  id: root
  moduleName: "io.github.dahorg.omabackup"

  property var status: ({})
  property bool statusLoaded: false
  property string statusError: ""

  readonly property string helper: localPath(Qt.resolvedUrl("bin/omabackup"))
  readonly property bool running: status.running === true
  readonly property bool restoring: status.restoring === true
  readonly property var last: status.last || null
  readonly property bool lastFailed: !running && last !== null && last.result === "failed"
  readonly property bool needsSetup: statusLoaded
    && (status.resticInstalled !== true || status.configured !== true || status.passwordSet !== true)
  // var-typed handles: the loaded panel and the bar facade are untyped QObjects
  // to the linter, and underFullscreen only exists on 4.6+ bars.
  readonly property var panelItem: panelLoader.item
  readonly property var barFacade: root.bar
  readonly property bool opened: panelItem ? panelItem.opened === true : false
  readonly property bool popoutSwitchClosing: panelItem ? panelItem.popoutSwitchClosing === true : false
  // 4.6+ exposes underFullscreen on the bar facade; 4.5 does not. Read it
  // dynamically so both versions work.
  readonly property bool hiddenByFullscreen: !!(barFacade && barFacade.underFullscreen === true)

  // Material Design glyphs from the Nerd Font Omarchy ships.
  readonly property string glyphIdle: String.fromCodePoint(0xF006F)    // backup-restore
  readonly property string glyphRunning: String.fromCodePoint(0xF04E6) // sync

  // The backup glyph stays put so the widget is always recognisable; problems
  // are shown as a badge dot instead of swapping the icon.
  readonly property string currentGlyph: running || restoring ? glyphRunning : glyphIdle
  readonly property bool needsAttention: !running && !restoring && (lastFailed || needsSetup)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function localPath(url) {
    var value = String(url || "")
    if (value.indexOf("file://") === 0) value = value.substring(7)
    try { return decodeURIComponent(value) } catch (error) { return value }
  }

  function refresh() {
    if (!statusProcess.running) statusProcess.running = true
  }

  function updateStatus(raw) {
    try {
      const parsed = JSON.parse(String(raw || ""))
      if (!parsed || typeof parsed !== "object") throw new Error("bad status")
      status = parsed
      statusLoaded = true
      statusError = ""
    } catch (error) {
      statusError = strings.t("error.status")
    }
  }

  // Run the helper with an argv list. `input` (optional) is written to stdin
  // and stdin is then closed. `done(ok, stdout, stderr)` is called on exit.
  function runHelper(args, input, done) {
    helperRunner.createObject(root, {
      command: [root.helper].concat(args || []),
      input: input === undefined || input === null ? "" : String(input),
      useStdin: input !== undefined && input !== null,
      done: done || null,
      running: true
    })
  }

  function tooltip() {
    if (!statusLoaded) return statusError !== "" ? statusError : strings.t("bar.loading")
    if (running) {
      const progress = status.progress || {}
      return strings.t("bar.running").arg(Commons.I18n.formatNumber(Number(progress.percent || 0)))
    }
    if (restoring) return strings.t("bar.restoring")
    if (needsSetup) return strings.t("bar.setup")
    if (last && last.result === "failed") return strings.t("bar.failed")
    if (last && last.finishedAt) return strings.t("bar.last").arg(relativeTime(last.finishedAt))
    return strings.t("bar.never")
  }

  function relativeTime(epochSeconds) {
    var seconds = Math.max(0, Math.floor(Date.now() / 1000 - Number(epochSeconds || 0)))
    if (seconds < 60) return strings.t("time.justNow")
    var minutes = Math.floor(seconds / 60)
    if (minutes < 60) return strings.tn("time.minutesAgo", minutes).arg(Commons.I18n.formatNumber(minutes))
    var hours = Math.floor(minutes / 60)
    if (hours < 48) return strings.tn("time.hoursAgo", hours).arg(Commons.I18n.formatNumber(hours))
    var days = Math.floor(hours / 24)
    return strings.tn("time.daysAgo", days).arg(Commons.I18n.formatNumber(days))
  }

  function open() { if (panelItem) panelItem.open() }
  function close() { if (panelItem) panelItem.close() }
  function toggle() { if (panelItem) panelItem.toggle() }
  function closeForPopoutSwitch() { if (panelItem) panelItem.closeForPopoutSwitch() }

  function injectPanel() {
    const target = panelItem
    if (!target) return
    target.bar = root.bar
    target.settings = root.settings
    target.anchorItem = button
    target.hostWidget = root
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()
  onOpenedChanged: if (opened) refresh()
  Component.onCompleted: refresh()

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  Ui.WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    fixedWidth: root.vertical ? -1 : Style.bar.iconSlot
    fixedHeight: root.vertical ? Style.bar.iconSlot : -1
    horizontalMargin: 0
    verticalPadding: 0
    text: root.currentGlyph
    active: root.lastFailed
    tooltipText: root.tooltip()

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.toggle()
      else if (mouseButton === Qt.MiddleButton && !root.running) root.runHelper(["start"], null, function() { root.refresh() })
    }
  }

  // Attention badge: setup unfinished or the last backup failed.
  Rectangle {
    visible: root.needsAttention
    readonly property real diameter: Math.max(4, Style.space(6))
    width: diameter
    height: diameter
    radius: diameter / 2
    color: Commons.Color.urgent
    border.width: Math.max(1, Style.space(1))
    border.color: Commons.Color.bar.background
    x: root.width / 2 + Style.space(3)
    y: root.height / 2 - Style.space(9)
  }

  // Running backup indicator: a thin strip that grows with progress, along the
  // bottom edge (horizontal bars) or the inner edge (vertical bars).
  Rectangle {
    readonly property real fraction: Math.max(0.08, Number((root.status.progress || {}).percent || 0) / 100)
    readonly property real thickness: Style.space(2)
    visible: root.running
    color: Commons.Color.accent
    radius: thickness / 2
    width: root.vertical ? thickness : button.width * 0.6 * fraction
    height: root.vertical ? button.height * 0.6 * fraction : thickness
    x: root.vertical ? (root.fixedEdge === "right" ? 0 : root.width - width) : (root.width - width) / 2
    y: root.vertical ? (root.height - height) / 2 : root.height - height
  }

  Process {
    id: statusProcess
    command: [root.helper, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.updateStatus(text)
    }
    onExited: function(exitCode) {
      if (exitCode !== 0 && !root.statusLoaded) root.statusError = strings.t("error.status")
    }
  }

  Timer {
    // Fast while something is happening or the panel is visible, slow otherwise.
    interval: (root.running || root.restoring || root.opened) && !root.hiddenByFullscreen ? 2000 : 30000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Component {
    id: helperRunner

    Process {
      id: proc
      property string input: ""
      property bool useStdin: false
      property var done: null

      stdinEnabled: useStdin
      onStarted: {
        if (!useStdin) return
        write(input)
        input = ""
        stdinEnabled = false // closes stdin so the helper sees EOF
      }
      stdout: StdioCollector { id: out; waitForEnd: true }
      stderr: StdioCollector { id: err; waitForEnd: true }
      onExited: function(exitCode) {
        var callback = proc.done
        var stdoutText = out.text
        var stderrText = err.text
        Qt.callLater(function() {
          if (typeof callback === "function") callback(exitCode === 0, stdoutText, stderrText)
          proc.destroy()
        })
      }
    }
  }
}
