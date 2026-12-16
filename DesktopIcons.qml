import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DesktopIconsModel.js" as DIM

Item {
  id: root

  property var shell: null
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateDir: home + "/.local/state/omarchy/desktop-icons"
  readonly property string configPath: stateDir + "/config.json"
  readonly property string hiddenStatePath: stateDir + "/hidden-windows.json"

  property var settings: DIM.defaultSettings()
  property string desktopDir: home + "/Desktop"
  property var desktopEntries: []
  property var drives: []
  property var netMounts: []
  property string selectedKey: ""

  property bool stateReady: false
  property string pendingConfigText: ""

  property ListModel itemModel: ListModel {}

  property bool keysActive: false
  property var keysPanel: null
  property int kbIndex: -1
  property bool ctxOpen: false

  property var hiddenWindows: []
  property bool hiddenChecked: false

  // Keyboard mode entered by clicking the desktop, not by the keybinding: it
  // hides no windows, and ends as soon as a window or workspace takes focus.
  property bool keysFromMouse: false

  // Icon arrangement: item key -> { c, r }, a grid cell counted from the
  // aligned edge (from the right when aligned right). Items without one fill
  // the free cells in sort order. Bumped by rebuild() so placements refresh.
  property var positions: ({})
  property int layoutRev: 0
  readonly property string positionsPath: stateDir + "/positions.json"

  // An icon being dragged: the panel it is over, the cell it would land in,
  // and whether it is over the Trash icon.
  property var dragPanel: null
  property var dragCell: null
  property bool dragOverTrash: false
  // The icon being carried by a system drag (see the cell's body): its
  // row, the panel it left, and the offset from the pointer to the icon's
  // centre, so a drop back on the desktop places it as before.
  property var sysDrag: null

  // Inline rename in progress.
  property string renamingKey: ""
  property var renamePanel: null
  property var renameRow: null
  readonly property string hideWorkspace: "special:desktop-icons"

  readonly property int baseIconPx: DIM.iconSizePx(settings.iconSize)
  readonly property int baseCellW: baseIconPx + Math.round(Style.space(22))
  readonly property int baseCellH: baseIconPx + (settings.showLabels ? Math.round(Style.space(26)) : Math.round(Style.space(14)))
  readonly property int topInset: Math.round(Style.space(52))
  readonly property int sideInset: Math.round(Style.space(18))

  // --------------------------------------------------------------------------
  // Inline menu row components (declared before use).
  // --------------------------------------------------------------------------

  // The menu is drawn to Folio's measurements (FolioMenu, FolioMenuItem,
  // MenuLine) so a right-click here and in Folio look the same: its fixed-
  // width font at 13px scaled by the text size, 32px rows, 14px side padding,
  // an accent-tinted highlight, a hairline border and a check for the current
  // choice.
  readonly property real fmScale: Style.fontScale
  readonly property string fmFont: "monospace"
  readonly property int fmText: Math.round(13 * root.fmScale)
  readonly property int fmHint: Math.round(11 * root.fmScale)
  readonly property color fmBackground: Commons.Color.background
  readonly property color fmForeground: Commons.Color.foreground
  readonly property color fmSecondary: Qt.tint(Commons.Color.background, Qt.alpha(Commons.Color.foreground, 0.68))
  readonly property color fmBorder: Qt.alpha(Commons.Color.foreground, 0.16)
  readonly property color fmLine: Qt.alpha(Commons.Color.foreground, 0.12)
  readonly property color fmHighlight: Qt.alpha(Commons.Color.accent, 0.18)
  readonly property real fmMenuRadius: Math.min(6, Style.cornerRadius)
  readonly property real fmRowRadius: Math.min(4, Style.cornerRadius)
  // Folio's highlighted label: the theme's bright_foreground.
  property color fmBright: Commons.Color.foreground

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      var m = /^\s*bright_foreground\s*=\s*"(#[0-9a-fA-F]{6,8})"/m.exec(text())
      root.fmBright = m ? m[1] : Commons.Color.foreground
    }
  }

  // Folio's line glyphs, drawn on its 24-unit grid with a 1.6px stroke.
  component MenuGlyph: Shape {
    id: glyph
    property string name: "check"
    property real size: 14
    property color tint: root.fmForeground
    readonly property real px: Math.round(glyph.size * root.fmScale)
    readonly property real u: glyph.px / 24
    implicitWidth: glyph.px
    implicitHeight: glyph.px
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeColor: glyph.tint
      strokeWidth: 1.6
      fillColor: "transparent"
      capStyle: ShapePath.SquareCap
      joinStyle: ShapePath.MiterJoin
      startX: (glyph.name === "check" ? 5 : 9) * glyph.u
      startY: (glyph.name === "check" ? 12 : 6) * glyph.u
      PathLine { x: (glyph.name === "check" ? 10 : 15) * glyph.u; y: (glyph.name === "check" ? 17 : 12) * glyph.u }
      PathLine { x: (glyph.name === "check" ? 19 : 9) * glyph.u; y: (glyph.name === "check" ? 7 : 18) * glyph.u }
    }
  }

  // MenuLine: a 1px rule with 4px above and below.
  component MenuSeparator: Item {
    Layout.fillWidth: true
    implicitHeight: 9
    Rectangle {
      x: 2
      width: parent.width - 4
      height: 1
      anchors.verticalCenter: parent.verticalCenter
      color: root.fmLine
    }
  }

  // FolioMenuItem: a label, the keys that do the same on the right, an arrow
  // for a submenu, or a check for the current choice.
  component MenuActionRow: MouseArea {
    id: actionRow
    Layout.fillWidth: true
    hoverEnabled: true
    implicitHeight: Math.max(32, Math.round(28 * root.fmScale), Math.ceil(label.implicitHeight) + 8)
    implicitWidth: Math.max(220, label.implicitWidth + hint.implicitWidth + 40) + 28

    property string label: ""
    // The shortcut shown on the right, as Folio's menu shows them.
    property string keys: ""
    // Opens a submenu: an arrow on the right instead of a shortcut.
    property bool chevron: false
    // The current choice: an accent check on the right.
    property bool checked: false
    property bool rowEnabled: true
    property bool keyed: false
    // A destructive step about to happen: the label turns the theme's red.
    property bool danger: false
    // Whether Shift was held for the click that ran this row.
    property bool shiftClick: false
    readonly property bool menuFocusable: actionRow.rowEnabled
    readonly property bool lit: actionRow.rowEnabled && (actionRow.containsMouse || actionRow.keyed)

    signal trigger()

    Rectangle {
      x: 4
      width: parent.width - 8
      height: parent.height
      radius: root.fmRowRadius
      color: actionRow.lit ? root.fmHighlight : "transparent"
    }

    Text {
      id: label
      anchors.left: parent.left
      anchors.right: hint.left
      anchors.leftMargin: 14
      anchors.rightMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: actionRow.label
      elide: Text.ElideRight
      color: actionRow.danger ? Commons.Color.urgent
        : !actionRow.rowEnabled ? root.fmSecondary
        : actionRow.lit ? root.fmBright : root.fmForeground
      font.family: root.fmFont
      font.pixelSize: root.fmText
    }

    Text {
      id: hint
      anchors.right: parent.right
      anchors.rightMargin: 14
      anchors.verticalCenter: parent.verticalCenter
      visible: !actionRow.chevron && !actionRow.checked
      width: visible ? implicitWidth : 0
      textFormat: Text.PlainText
      // "Ctrl+Shift+C" reads "Ctrl + Shift + C", as Folio writes keys.
      text: actionRow.keys.replace(/(\S)\+(?=\S)/g, "$1 + ")
      color: root.fmSecondary
      font.family: root.fmFont
      font.pixelSize: root.fmHint
    }

    MenuGlyph {
      anchors.right: parent.right
      anchors.rightMargin: 14
      anchors.verticalCenter: parent.verticalCenter
      visible: actionRow.chevron
      name: "forward"
      size: 12
      tint: actionRow.rowEnabled ? root.fmForeground : root.fmSecondary
    }

    MenuGlyph {
      anchors.right: parent.right
      anchors.rightMargin: 14
      anchors.verticalCenter: parent.verticalCenter
      visible: actionRow.checked && !actionRow.chevron
      name: "check"
      size: 14
      tint: Commons.Color.accent
    }

    onClicked: function(mouse) {
      if (!actionRow.rowEnabled) return
      actionRow.shiftClick = (mouse.modifiers & Qt.ShiftModifier) !== 0
      actionRow.trigger()
    }

    function invoke() {
      if (!actionRow.rowEnabled) return
      actionRow.shiftClick = false
      actionRow.trigger()
    }
  }

  // FolioMenu's card: the theme's background, a hairline border, 4px above
  // and below the rows, as wide as the widest row (at least 240).
  component MenuCard: Rectangle {
    default property alias rows: rowCol.data
    property alias column: rowCol
    color: root.fmBackground
    border.width: 1
    border.color: root.fmBorder
    radius: root.fmMenuRadius
    implicitWidth: Math.max(240, rowCol.implicitWidth)
    implicitHeight: rowCol.implicitHeight + 8
    ColumnLayout {
      id: rowCol
      x: 0
      y: 4
      width: parent.width
      spacing: 0
    }
  }

  // --------------------------------------------------------------------------
  // Settings persistence (lives outside the plugin dir to avoid the inotify
  // plugin-reload loop).
  // --------------------------------------------------------------------------

  function setSetting(key, value) {
    var next = JSON.parse(JSON.stringify(root.settings))
    next[key] = value
    root.settings = next
  }

  function loadSettings(text) {
    var parsed = ({})
    try {
      parsed = JSON.parse(text || "{}")
    } catch (e) {
      parsed = ({})
    }
    var merged = DIM.defaultSettings()
    for (var k in parsed) merged[k] = parsed[k]

    var same = true
    var cur = root.settings
    for (var kk in merged) {
      if (cur[kk] !== merged[kk]) { same = false; break }
    }
    if (same) return
    root.settings = merged
  }

  function persistSettings() {
    var json = JSON.stringify(root.settings, null, 2) + "\n"
    if (root.stateReady) configFile.setText(json)
    else root.pendingConfigText = json
  }

  FileView {
    id: configFile
    path: root.configPath
    atomicWrites: true
    watchChanges: true
    onTextChanged: root.loadSettings(configFile.text())
  }

  FileView {
    id: hiddenFile
    path: root.hiddenStatePath
    atomicWrites: true
    watchChanges: false
    onTextChanged: root.checkHiddenState(hiddenFile.text())
  }

  Process {
    id: stateDirPrep
    command: ["bash", "-c", "mkdir -p \"$1\"; mkdir -p \"$2\"", "desktop-icons", root.stateDir, root.desktopDir]
    onExited: {
      root.stateReady = true
      if (root.pendingConfigText) {
        configFile.setText(root.pendingConfigText)
        root.pendingConfigText = ""
      }
    }
  }

  // --------------------------------------------------------------------------
  // Arrangement, drag and drop, and file actions.
  // --------------------------------------------------------------------------

  FileView {
    id: positionsFile
    path: root.positionsPath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var parsed = ({})
      try { parsed = JSON.parse(positionsFile.text() || "{}") } catch (e) { parsed = ({}) }
      root.positions = parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({})
    }
  }

  function setPositions(next) {
    root.positions = next
    positionsFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  // Forget the arrangement: icons flow in sort order again.
  function cleanUp() {
    root.setPositions(({}))
  }

  function anchoredCol(col, cols) {
    return root.settings.align === "right" ? cols - 1 - col : col
  }

  // Cells for every item that fits on a cols x rows grid: { map: key ->
  // { col, row }, at: "col,row" -> key }. rev only makes bindings re-run.
  function placeItems(cols, rows, rev) {
    var keys = []
    for (var i = 0; i < root.itemModel.count; i++) keys.push(root.itemModel.get(i).key)
    var pos = root.positions || {}
    var map = {}
    var at = {}
    var pending = []
    for (var k = 0; k < keys.length; k++) {
      var key = keys[k]
      var p = pos[key]
      if (p && p.c >= 0 && p.c < cols && p.r >= 0 && p.r < rows) {
        var col = root.anchoredCol(p.c, cols)
        var id = col + "," + p.r
        if (!at[id]) {
          at[id] = key
          map[key] = { col: col, row: p.r }
          continue
        }
      }
      pending.push(key)
    }
    // Free cells, column by column from the aligned edge.
    var order = []
    if (root.settings.align === "center") {
      var used = Math.min(cols, Math.ceil(keys.length / rows))
      var start = Math.floor((cols - used) / 2)
      for (var a = start; a < cols; a++) order.push(a)
      for (var b = 0; b < start; b++) order.push(b)
    } else {
      for (var c = 0; c < cols; c++) order.push(root.anchoredCol(c, cols))
    }
    var next = 0
    for (var o = 0; o < order.length && next < pending.length; o++) {
      for (var r = 0; r < rows && next < pending.length; r++) {
        var cid = order[o] + "," + r
        if (at[cid]) continue
        at[cid] = pending[next]
        map[pending[next]] = { col: order[o], row: r }
        next++
      }
    }
    return { map: map, at: at }
  }

  function canTrash(row) {
    return !!row && (row.kind === "file" || row.kind === "folder")
  }

  function overTrash(panel, x, y) {
    var t = panel.placement.map["trash"]
    if (!t) return false
    var left = panel.gridX + t.col * panel.slotW
    var top = panel.gridY + t.row * panel.panelCellH
    return x >= left && x < left + panel.slotW && y >= top && y < top + panel.panelCellH
  }

  function dragHover(panel, row, x, y) {
    root.dragPanel = panel
    root.dragOverTrash = root.canTrash(row) && root.overTrash(panel, x, y)
    root.dragCell = panel.cellAt(x, y)
  }

  function dropItem(panel, row, x, y) {
    root.dragPanel = null
    root.dragCell = null
    root.dragOverTrash = false
    if (root.canTrash(row) && root.overTrash(panel, x, y)) {
      root.trashPaths([row.path])
      return
    }
    var target = panel.cellAt(x, y)
    var from = panel.placement.map[row.key]
    if (!target || !from || (target.col === from.col && target.row === from.row)) return
    // The first move pins every icon where it is now, so moving one never
    // shuffles the rest. An icon already in the target cell swaps places.
    var cols = panel.gridCols
    var next = {}
    for (var k in root.positions) next[k] = root.positions[k]
    var map = panel.placement.map
    for (var key in map) next[key] = { c: root.anchoredCol(map[key].col, cols), r: map[key].row }
    var occupant = panel.placement.at[target.col + "," + target.row]
    next[row.key] = { c: root.anchoredCol(target.col, cols), r: target.row }
    if (occupant && occupant !== row.key) next[occupant] = { c: root.anchoredCol(from.col, cols), r: from.row }
    root.setPositions(next)
  }

  readonly property string trashCmd: 'gio trash -- "$@" || notify-send -a Desktop "Couldn\'t move to Trash" "$*"'

  function trashPaths(paths) {
    if (!paths || paths.length === 0) return
    Util.execArgv(["bash", "-c", root.trashCmd, "desktop-icons"].concat(paths))
    trashCheckSoon.restart()
  }

  function trashUrls(urls) {
    var paths = []
    for (var i = 0; i < urls.length; i++) {
      var u = String(urls[i])
      if (u.indexOf("file://") !== 0) continue
      var path = decodeURIComponent(u.slice(7).replace(/^localhost/, ""))
      if (path.length > 1) paths.push(path)
    }
    root.trashPaths(paths)
  }

  readonly property string deleteCmd: 'rm -rf -- "$1" || notify-send -a Desktop "Couldn\'t delete" "$1"'

  function deletePermanently(row) {
    if (!root.canTrash(row)) return
    Util.execArgv(["bash", "-c", root.deleteCmd, "desktop-icons", row.path])
  }

  function emptyTrash() {
    Util.execArgv(["gio", "trash", "--empty"])
    trashCheckSoon.restart()
  }

  function copyPath(row) {
    if (row && row.path && row.kind !== "trash") Util.execArgv(["wl-copy", "--", row.path])
  }

  readonly property string newFolderCmd: [
    'name="New Folder"; n=2',
    'while [[ -e "$1/$name" ]]; do name="New Folder $n"; n=$((n + 1)); done',
    'mkdir -p -- "$1/$name"'
  ].join("\n")

  function newFolder() {
    Util.execArgv(["bash", "-c", root.newFolderCmd, "desktop-icons", root.desktopDir])
  }

  function startRename(panel, row) {
    if (!root.canTrash(row) || !panel) return
    root.renameRow = row
    root.renamePanel = panel
    root.renamingKey = row.key
  }

  readonly property string renameCmd: [
    'if [[ -e $2 || -L $2 ]]; then',
    '  notify-send -a Desktop "Couldn\'t rename" "There is already an item named \"${2##*/}\"."',
    '  exit 1',
    'fi',
    'mv -n -- "$1" "$2" || notify-send -a Desktop "Couldn\'t rename" "${1##*/}"'
  ].join("\n")

  function finishRename(text, commit) {
    var row = root.renameRow
    root.renamingKey = ""
    root.renamePanel = null
    root.renameRow = null
    if (!commit || !row) return
    var name = String(text || "").trim()
    if (name.length === 0 || name === row.label) return
    if (name.indexOf("/") >= 0 || name === "." || name === "..") {
      Util.execArgv(["notify-send", "-a", "Desktop", "Couldn't rename", "A name can't contain \"/\"."])
      return
    }
    var dest = row.path.slice(0, row.path.lastIndexOf("/") + 1) + name
    // The icon keeps its place under its new name.
    if (root.positions[row.key]) {
      var next = {}
      for (var k in root.positions) next[k] = root.positions[k]
      next["file-" + dest] = root.positions[row.key]
      root.setPositions(next)
    }
    Util.execArgv(["bash", "-c", root.renameCmd, "desktop-icons", row.path, dest])
  }

  // --------------------------------------------------------------------------
  // Desktop directory + listing.
  // --------------------------------------------------------------------------

  Process {
    id: desktopDirProc
    command: ["xdg-user-dir", "DESKTOP"]
    stdout: StdioCollector {
      onStreamFinished: {
        var found = String(text || "").trim()
        if (found.length > 0) {
          if (found === root.home || found === root.home + "/") {
            root.desktopDir = root.home + "/Desktop"
          } else {
            root.desktopDir = found
          }
        }
      }
    }
  }

  readonly property string desktopListCmd: [
    "set -u",
    "d=\"$1\"",
    "[[ -d \"$d\" ]] || exit 0",
    "find \"$d\" -maxdepth 1 -mindepth 1 -printf '%y\\t%s\\t%f\\n' | while IFS=$'\\t' read -r type size name; do",
    "  case \"$name\" in .*) continue ;; esac",
    "  if [[ -d \"$d/$name\" ]]; then flag=0; elif [[ -x \"$d/$name\" ]]; then flag=1; else flag=0; fi",
    "  printf '%s\\t%s\\t%s\\t%s\\n' \"$type\" \"$size\" \"$flag\" \"$name\"",
    "done"
  ].join("\n")

  Process {
    id: desktopListProc
    command: ["bash", "-c", root.desktopListCmd, "desktop-icons", root.desktopDir]
    stdout: StdioCollector {
      id: desktopListOut
      waitForEnd: true
    }
    onExited: root.parseDesktopList(desktopListOut.text || "")
  }

  function parseDesktopList(raw) {
    var out = []
    var base = root.desktopDir.replace(/\/+$/, "")
    var lines = raw.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].replace(/\r$/, "")
      if (line.length === 0) continue
      var parts = line.split("\t")
      if (parts.length < 4) continue
      out.push({
        name: parts[3],
        path: base + "/" + parts[3],
        isDir: parts[0] === "d",
        isExec: parts[2] === "1",
        size: parseInt(parts[1], 10) || 0
      })
    }
    root.desktopEntries = out
  }

  // --------------------------------------------------------------------------
  // Desktop watcher (inotify) + drives poll.
  // --------------------------------------------------------------------------

  Process {
    id: desktopWatchProc
    command: ["inotifywait", "-m", "-q", "-e", "create,delete,move,attrib,close_write",
              "--format", "%w%f", root.desktopDir]
    stdout: SplitParser {
      onRead: root.desktopChanged()
    }
    onExited: desktopWatchRestart.restart()
  }

  Timer {
    id: desktopWatchRestart
    interval: 750
    onTriggered: desktopWatchProc.running = true
  }

  Timer {
    id: rescanDebounce
    interval: 200
    onTriggered: root.rescanDesktop()
  }

  function desktopChanged() {
    rescanDebounce.restart()
  }

  function rescanDesktop() {
    if (!desktopListProc.running) desktopListProc.running = true
  }

  readonly property string drivesCmd: [
    "set -u",
    "user=$(id -un)",
    "{ findmnt -rn -o TARGET | grep -E '/run/media/\\$user/|^/mnt/|^/media/' ; } | sort -u"
  ].join("; ")

  Process {
    id: drivesProc
    command: ["bash", "-c", root.drivesCmd, "desktop-icons"]
    stdout: StdioCollector {
      onStreamFinished: root.parseDrives(String(text || ""))
    }
  }

  readonly property string netMountsCmd: [
    "set -u",
    "{ findmnt -rn -o FSTYPE,TARGET | awk '$1 ~ /^(sshfs|nfs[0-9]*|cifs|smbfs|ceph|9p|davfs2?|fuse\\.sshfs|fuse\\.smb[0-9]*|fuse\\.rclone)$/ { sub(/^[^ ]+ /, \"\"); print }' ; } | sort -u"
  ].join("; ")

  Process {
    id: netMountsProc
    command: ["bash", "-c", root.netMountsCmd, "desktop-icons"]
    stdout: StdioCollector {
      onStreamFinished: root.parseNetMounts(String(text || ""))
    }
  }

  Process {
    id: clientsProc
    command: ["hyprctl", "-j", "clients"]
    stdout: StdioCollector {
      onStreamFinished: root.onClientsCensus(String(text || ""))
    }
  }

  function onClientsCensus(raw) {
    var list = []
    try { list = JSON.parse(raw) } catch (e) { return }
    if (!Array.isArray(list)) return
    var hidden = []
    for (var i = 0; i < list.length; i++) {
      var w = list[i]
      if (!w || !w["mapped"] || w["hidden"] || w["pinned"]) continue
      var ws = w["workspace"] ? w["workspace"]["id"] : -1
      if (typeof ws !== "number" || ws < 0) continue
      hidden.push({ address: String(w["address"]), workspace: String(ws) })
    }
    root.hiddenWindows = hidden
    hiddenFile.setText(JSON.stringify(hidden))
    console.log("[desktop-icons] census: " + hidden.length + " window(s) to hide")
    root.dispatchWindowMoves(hidden, root.hideWorkspace)
  }

  function checkHiddenState(text) {
    if (root.hiddenChecked) return
    root.hiddenChecked = true
    var list = []
    try { list = JSON.parse(text || "") } catch (e) { return }
    if (!Array.isArray(list) || list.length === 0) return
    root.restoreList(list)
  }

  function restoreList(list) {
    if (!list || list.length === 0) return
    console.log("[desktop-icons] restore: " + list.length + " window(s)")
    var byWorkspace = {}
    for (var i = 0; i < list.length; i++) {
      var ws = list[i].workspace
      if (!byWorkspace[ws]) byWorkspace[ws] = []
      byWorkspace[ws].push(list[i])
    }
    for (var key in byWorkspace) root.dispatchWindowMoves(byWorkspace[key], key)
    if (hiddenFile) hiddenFile.setText("")
  }

  function dispatchWindowMoves(windows, workspace) {
    if (!windows || windows.length === 0) return
    for (var i = 0; i < windows.length; i++) {
      var dispatch = "hl.dsp.window.move({ window = \"address:" + windows[i].address
        + "\", workspace = \"" + workspace + "\", follow = false })"
      Util.execArgv(["hyprctl", "dispatch", dispatch])
    }
  }

  function hideWindowsForDesktop() {
    if (!clientsProc.running) clientsProc.running = true
  }

  function restoreWindows() {
    var list = root.hiddenWindows
    root.hiddenWindows = []
    root.restoreList(list)
  }

  function parseNetMounts(raw) {
    var out = []
    var lines = raw.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var target = lines[i].replace(/\r$/, "").trim()
      if (target.length === 0 || target === "/") continue
      var name = target.replace(/\/+$/, "")
      var label = name.split("/").pop()
      if (!label) label = name
      if (label.length === 0) continue
      out.push({ label: label, target: target })
    }
    var changed = out.length !== root.netMounts.length
    if (!changed) {
      for (var j = 0; j < out.length; j++) {
        if (out[j].target !== root.netMounts[j].target) { changed = true; break }
      }
    }
    if (changed) root.netMounts = out
  }

  function rescanNetMounts() {
    if (!netMountsProc.running) netMountsProc.running = true
  }

  Timer {
    id: drivesTimer
    interval: 8000
    repeat: true
    running: true
    onTriggered: root.rescanDrives()
  }

  function rescanDrives() {
    if (!drivesProc.running) drivesProc.running = true
  }

  function parseDrives(raw) {
    var out = []
    var lines = raw.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var target = lines[i].replace(/\r$/, "").trim()
      if (target.length === 0 || target === "/") continue
      var name = target.replace(/\/+$/, "")
      var label = name.split("/").pop()
      if (!label) label = name
      if (label.length === 0) continue
      out.push({ label: label, target: target })
    }
    var changed = out.length !== root.drives.length
    if (!changed) {
      for (var j = 0; j < out.length; j++) {
        if (out[j].target !== root.drives[j].target) { changed = true; break }
      }
    }
    if (changed) root.drives = out
  }

  // --------------------------------------------------------------------------
  // Model.
  // --------------------------------------------------------------------------

  // Theme icon name -> file path, from icon-index.sh. Qt's own theme lookup
  // picks small fixed-size PNGs over scalable SVGs, which blur when drawn at
  // desktop-icon size; the index prefers the SVG of the same theme.
  property var iconFiles: ({})
  readonly property var iconNames: [
    "folder", "user-home", "user-trash", "drive-harddisk", "folder-remote",
    "application-x-executable", "image-x-generic", "video-x-generic",
    "audio-x-generic", "application-pdf", "package-x-generic", "media-optical",
    "text-x-generic", "application-x-generic", "user-trash-open", "user-trash-full"
  ]

  // The Trash with its lid lifted, shown while something is held over it.
  // Papercraft has no such icon of its own; without one the closed Trash
  // tips and grows instead.
  readonly property string trashOpenIcon: root.iconFiles["user-trash-open"]
    ? Util.fileUrl(root.iconFiles["user-trash-open"]) + (root.iconRevision ? "?rev=" + encodeURIComponent(root.iconRevision) : "")
    : ""

  Process {
    id: iconIndexProc
    command: ["bash", String(Qt.resolvedUrl("icon-index.sh")).replace(/^file:\/\//, ""), ""].concat(root.iconNames)
    stdout: StdioCollector {
      onStreamFinished: root.parseIconIndex(String(text || ""))
    }
  }

  // omarchy-theme-set-icons bumps icons.revision after it redraws the icon
  // set (Papercraft by default) in a new theme's colors. The index is then
  // rebuilt, and the revision rides on each icon's URL so Qt doesn't serve
  // the old colors from its image cache.
  property string iconRevision: ""
  FileView {
    id: iconRevisionFile
    path: root.home + "/.local/state/omarchy/current/icons.revision"
    watchChanges: true
    onFileChanged: reload()
    onTextChanged: {
      var rev = String(iconRevisionFile.text() || "").trim()
      if (rev === root.iconRevision) return
      var first = root.iconRevision === ""
      root.iconRevision = rev
      if (!first) iconIndexProc.running = true
    }
  }

  function parseIconIndex(raw) {
    var out = ({})
    var lines = raw.split("\n")
    for (var i = 0; i < lines.length; i++) {
      var tab = lines[i].indexOf("\t")
      if (tab <= 0) continue
      var path = lines[i].slice(tab + 1)
      if (path.charAt(0) === "/") out[lines[i].slice(0, tab)] = path
    }
    root.iconFiles = out
    root.rebuild()
  }

  // Whether the Trash holds anything, for the full/empty icon, as the dock
  // shows it. Polled: the folder may not exist until something is trashed,
  // and a poll is one tiny `ls` every few seconds. Checked again right after
  // trashing or emptying, so the icon follows at once.
  property bool trashFull: false
  readonly property string trashIconName: trashFull && iconFiles["user-trash-full"] ? "user-trash-full" : "user-trash"

  onTrashIconNameChanged: {
    for (var i = 0; i < itemModel.count; i++) {
      if (itemModel.get(i).kind === "trash") itemModel.setProperty(i, "resolvedIcon", root.resolveIcon(root.trashIconName))
    }
  }

  Process {
    id: trashProc
    command: ["bash", "-c",
      'test -n "$(ls -A "${XDG_DATA_HOME:-$HOME/.local/share}/Trash/files" 2>/dev/null)"']
    onExited: function(code) { root.trashFull = code === 0 }
  }

  Timer {
    id: trashCheck
    running: !!root.settings && root.settings.showTrash !== false
    interval: 3000
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!trashProc.running) trashProc.running = true
  }

  Timer {
    id: trashCheckSoon
    interval: 400
    onTriggered: if (!trashProc.running) trashProc.running = true
  }

  function resolveIcon(name) {
    var rev = root.iconRevision ? "?rev=" + encodeURIComponent(root.iconRevision) : ""
    if (root.iconFiles[name]) return Util.fileUrl(root.iconFiles[name]) + rev
    var url = Quickshell.iconPath(name, true)
    if (url && url.length > 0) return url
    if (root.iconFiles["application-x-generic"]) return Util.fileUrl(root.iconFiles["application-x-generic"]) + rev
    return Quickshell.iconPath("application-x-generic", true)
  }

  function rebuild() {
    var rows = DIM.gather(root.settings, root.desktopEntries, root.drives, root.netMounts, root.home)
    itemModel.clear()
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i]
      itemModel.append({
        key: r.key,
        kind: r.kind,
        label: r.label,
        path: r.path,
        resolvedIcon: root.resolveIcon(r.kind === "trash" ? root.trashIconName : r.iconName)
      })
    }
    root.layoutRev++
  }

  function refreshAll() {
    root.rescanDesktop()
    root.rescanDrives()
    root.rescanNetMounts()
  }

  // Folio (Omarchy's file manager) doesn't take trash:/// and opens Home for
  // it; it shows its Trash view for the XDG trash folder instead. Other file
  // managers (Nautilus, Thunar, Nemo) get the trash:/// URI. The folder is
  // created first: it doesn't exist until something has been trashed.
  readonly property string trashOpenCmd: [
    'mkdir -p "$1/files" "$1/info"',
    'case "$(xdg-mime query default inode/directory 2>/dev/null)" in',
    '  folio.desktop) exec gio open "$1/files" ;;',
    '  *) exec gio open trash:/// ;;',
    'esac'
  ].join("\n")

  function openItem(row) {
    if (!row || !row.path) return
    if (row.kind === "trash") {
      var dataHome = Quickshell.env("XDG_DATA_HOME") || (root.home + "/.local/share")
      Util.execArgv(["bash", "-c", root.trashOpenCmd, "desktop-icons", dataHome + "/Trash"])
      return
    }
    Util.execArgv(["gio", "open", row.path])
  }

  onSettingsChanged: {
    root.rebuild()
    root.persistSettings()
  }

  onDesktopEntriesChanged: root.rebuild()
  onDrivesChanged: root.rebuild()
  onNetMountsChanged: root.rebuild()

  // --------------------------------------------------------------------------
  // IPC + startup.
  // --------------------------------------------------------------------------

  IpcHandler {
    target: "thecalamityjoe87.desktop-icons"

    function refresh() {
      root.refreshAll()
    }

    function openSettings() {
      settingsDialog.open()
    }

    function toggleAutoHide() {
      root.setSetting("autoHide", !root.settings.autoHide)
    }

    function focus() {
      root.enterKeys()
    }

    function unfocus() {
      root.leaveKeys()
    }

    function toggle() {
      root.keysActive ? root.leaveKeys() : root.enterKeys()
    }

    function listItems(): string {
      var out = []
      for (var i = 0; i < root.itemModel.count; i++) {
        var row = root.itemModel.get(i)
        out.push({ key: row.key, kind: row.kind, label: row.label, path: row.path })
      }
      var entries = []
      for (var j = 0; j < root.desktopEntries.length; j++) {
        var e = root.desktopEntries[j]
        entries.push({ name: e.name, path: e.path, isDir: e.isDir, size: e.size })
      }
      var driveNames = []
      for (var k = 0; k < root.drives.length; k++) driveNames.push(root.drives[k].target)
      var netNames = []
      for (var m = 0; m < root.netMounts.length; m++) netNames.push(root.netMounts[m].target)
      return JSON.stringify({
        settings: root.settings,
        desktopDir: root.desktopDir,
        desktopEntries: entries,
        drives: driveNames,
        netMounts: netNames,
        items: out,
        keys: {
          active: root.keysActive,
          kbIndex: root.kbIndex,
          monitor: root.keysPanel ? String(root.keysPanel.modelData.name) : ""
        }
      })
    }
  }

  Component.onCompleted: {
    // Clears what a shell that stopped with the desktop focused left behind.
    root.announceFocus()
    stateDirPrep.running = true
    desktopDirProc.running = true
    drivesProc.running = true
    netMountsProc.running = true
    iconIndexProc.running = true
  }

  Connections {
    target: desktopDirProc
    function onExited() {
      desktopWatchProc.running = true
      root.rescanDesktop()
    }
  }

  // --------------------------------------------------------------------------
  // Keyboard navigation.
  // --------------------------------------------------------------------------

  function kbFocusedPanel() {
    return root.keysPanel || null
  }

  function enterKeys(fromMouse) {
    if (root.keysActive) return
    root.keysFromMouse = fromMouse === true
    if (!root.keysFromMouse) root.hideWindowsForDesktop()
    var target = null
    for (var i = 0; i < panels.instances.length; i++) {
      var p = panels.instances[i]
      if (Hyprland.focusedMonitor && p.hyproMonitor
          && p.hyproMonitor === Hyprland.focusedMonitor) {
        target = p
        break
      }
    }
    if (!target && panels.instances.length > 0) target = panels.instances[0]
    if (!target) return
    root.keysPanel = target
    root.keysActive = true
    // A click selects only what it lands on; the arrow keys start at the first.
    if (!root.keysFromMouse && root.kbIndex < 0 && root.itemModel.count > 0) root.selectKb(0)
  }

  function clearSelection() {
    root.kbIndex = -1
    root.selectedKey = ""
  }

  function leaveKeys() {
    root.keysFromMouse = false
    root.keysActive = false
    root.keysPanel = null
    root.kbIndex = -1
    root.selectedKey = ""
    root.restoreWindows()
  }

  // A window taking focus, or a workspace switch, ends the keyboard mode a
  // desktop click started and any rename, so the desktop never keeps the
  // keyboard from the app the user went back to.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      var data = event ? String(event.data || "") : ""
      if (name === "custom" && data === "desktop-icons,window-click") {
        if (root.desktopFocused && !root.desktopHovered()) root.leaveKeys()
      } else if (name === "custom" && data === "desktop-icons,desktop-click") {
        root.desktopClickAt = Date.now()
      } else if (name === "workspacev2"
          // A window dragged by its title bar, which swallows the click (from
          // the BassSnap add-on, when it is there).
          || (name === "custom" && data.indexOf("bassnap,drag-start") === 0)) {
        root.yieldToWindow()
      } else if (name === "windowtitlev2") {
        if (data.split(",")[0] === root.activeAddress) sameWindowTimer.stop()
      } else if (name === "activewindowv2" && data.length > 0 && data !== ",") {
        // Hyprland repeats this for the window that is already active when
        // its title changes, followed at once by windowtitlev2. That is not
        // a window taking focus, so wait a moment to tell the two apart.
        if (root.activeAddress === "") root.activeAddress = data
        if (data === root.activeAddress) {
          sameWindowTimer.restart()
        } else {
          root.activeAddress = data
          root.yieldToWindow()
        }
      }
    }
  }

  property string activeAddress: ""
  Timer {
    id: sameWindowTimer
    interval: 40
    onTriggered: {
      // A click on the desktop that closed an open menu: the menu takes the
      // click, and Hyprland hands the keyboard to the window. Take it back.
      if (root.desktopFocused && Date.now() - root.desktopClickAt < 250) {
        root.clearSelection()
        root.keysPanel.takeKeyboard()
      } else {
        root.yieldToWindow()
      }
    }
  }
  property real desktopClickAt: 0

  function yieldToWindow() {
    sameWindowTimer.stop()
    if (root.renamingKey !== "") root.finishRename(root.renameText(), true)
    if (root.keysActive && root.keysFromMouse) root.leaveKeys()
  }

  // Whether a click gave the desktop the focus. Hyprland has no notion of
  // that: it goes on reporting the last window as the active one. So it is
  // announced as a custom Hyprland event, for the Global Menu plugin.
  // For the same reason Hyprland doesn't hand the keyboard back when that
  // last window is clicked again, so such a click is watched for, only while
  // the desktop has the focus. The box is generous, to take in a title bar;
  // the handler above drops clicks that landed on the desktop. Clicks clear of
  // windows and bars are reported too, as an open menu keeps them from the
  // desktop; a layer as tall as the screen is a mostly empty overlay.
  readonly property bool desktopFocused: root.keysActive && root.keysFromMouse
  onDesktopFocusedChanged: root.announceFocus()

  function announceFocus() {
    var lua = "if omarchyDesktopClick then pcall(function() omarchyDesktopClick:remove() end) omarchyDesktopClick = nil end "
    if (root.desktopFocused) {
      lua += "omarchyDesktopClick = hl.bind('mouse:272', function() "
        + "local a, c = hl.get_active_window(), hl.get_cursor_pos() "
        + "if not c then return end "
        + "local function on(w, side, top) local x, y = c.x - w.at.x, c.y - w.at.y "
        + "return x >= -side and y >= -top and x <= w.size.x + side and y <= w.size.y + side end "
        + "if a and on(a, 10, 60) then hl.dispatch(hl.dsp.event('desktop-icons,window-click')) end "
        + "for _, w in ipairs(hl.get_windows()) do "
        + "if w.mapped and not w.hidden and w.workspace and w.workspace.visible and on(w, 2, 32) then return end end "
        + "for _, l in ipairs(hl.get_layers()) do "
        + "if l.mapped and l.layer >= 2 and l.monitor and l.h < l.monitor.height / l.monitor.scale - 1 "
        + "and c.x >= l.x and c.y >= l.y and c.x < l.x + l.w and c.y < l.y + l.h then return end end "
        + "hl.dispatch(hl.dsp.event('desktop-icons,desktop-click')) "
        + "end, { non_consuming = true, description = 'Desktop Icons: leave the desktop' }) "
    }
    lua += "hl.dispatch(hl.dsp.event('desktop-icons,focus," + (root.desktopFocused ? "1" : "0") + "'))"
    Util.execArgv(["hyprctl", "eval", lua])
  }

  function desktopHovered() {
    for (var i = 0; i < panels.instances.length; i++)
      if (panels.instances[i].hovered) return true
    return false
  }

  // The text in the open rename box, for committing it from outside.
  property var renameInputItem: null
  function renameText() {
    return root.renameInputItem ? root.renameInputItem.text : ""
  }

  function selectKb(index) {
    var count = root.itemModel.count
    if (count === 0) {
      root.kbIndex = -1
      root.selectedKey = ""
      return
    }
    root.kbIndex = index
    root.selectedKey = root.itemModel.get(index).key
    var p = root.kbFocusedPanel()
    if (p) p.parkKb()
  }

  function kbStep(delta) {
    var count = root.itemModel.count
    if (count === 0) { root.kbIndex = -1; return }
    var next = root.kbIndex < 0 ? (delta > 0 ? 0 : count - 1) : root.kbIndex + delta
    next = ((next % count) + count) % count
    root.selectKb(next)
  }

  // Arrow keys move to the nearest icon in that direction on the grid.
  function kbArrow(dx, dy) {
    var p = root.kbFocusedPanel()
    if (!p || root.itemModel.count === 0) return
    if (root.kbIndex < 0) { root.selectKb(0); return }
    var map = p.placement.map
    var cur = map[root.itemModel.get(root.kbIndex).key]
    if (!cur) { root.selectKb(0); return }
    var best = -1
    var bestScore = Infinity
    for (var i = 0; i < root.itemModel.count; i++) {
      var spot = map[root.itemModel.get(i).key]
      if (!spot || i === root.kbIndex) continue
      var along = dx !== 0 ? (spot.col - cur.col) * dx : (spot.row - cur.row) * dy
      if (along <= 0) continue
      var across = dx !== 0 ? Math.abs(spot.row - cur.row) : Math.abs(spot.col - cur.col)
      var score = along * 1000 + across
      if (score < bestScore) { bestScore = score; best = i }
    }
    if (best >= 0) root.selectKb(best)
  }

  function kbRow() {
    if (root.kbIndex < 0 || root.kbIndex >= root.itemModel.count) return null
    var r = root.itemModel.get(root.kbIndex)
    return { key: r.key, kind: r.kind, label: r.label, path: r.path }
  }

  function kbOpen() {
    if (root.kbIndex < 0 || root.kbIndex >= root.itemModel.count) return
    root.openItem(root.itemModel.get(root.kbIndex))
    root.leaveKeys()
  }

  // The shortcuts the icon menu shows (Folio's), on the selected icon.
  // Returns whether the key was one of them.
  function fileShortcut(panel, event) {
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var row = root.kbRow()
    var onFile = root.canTrash(row)
    var onItem = !!row && row.kind !== "trash"
    if (ctrl && shift && event.key === Qt.Key_C) { if (onItem) root.copyPath(row); return true }
    if (ctrl && shift && event.key === Qt.Key_D) { if (onFile) root.files(["duplicate", row.path]); return true }
    if (ctrl && !shift && event.key === Qt.Key_C) { if (onItem) root.files(["copy", row.path]); return true }
    if (ctrl && !shift && event.key === Qt.Key_X) { if (onFile) root.files(["cut", row.path]); return true }
    if (ctrl && !shift && event.key === Qt.Key_V) { root.files(["paste", root.desktopDir]); return true }
    if (ctrl && !shift && event.key === Qt.Key_P) { if (root.isFolderLike(row)) root.files(["toggle-pin", row.path]); return true }
    if (!ctrl && !shift && event.key === Qt.Key_Space) { if (onItem) root.files(["preview", row.path]); return true }
    if (shift && !ctrl && event.key === Qt.Key_Delete) {
      if (onFile) root.openContextMenuAtKeys(true, true)
      return true
    }
    return false
  }

  // Shift+Tab: the desktop menu. Menu key / Shift+F10: the selected icon's.
  function openContextMenuAtKeys(forItem, armDelete) {
    var p = root.kbFocusedPanel()
    if (!p) return
    var x = Math.round(p.width / 2)
    var y = Math.round(p.height / 2)
    var row = null
    if (root.itemModel.count > 0) {
      if (root.kbIndex < 0) root.selectKb(0)
      row = root.kbRow()
      var spot = row ? p.placement.map[row.key] : null
      if (spot) {
        x = Math.round(p.gridX + spot.col * p.slotW + p.slotW / 2)
        y = Math.round(p.gridY + spot.row * p.panelCellH + p.panelCellH / 2)
      }
    }
    root.openContextMenu(p, x, y, true, forItem ? row : null, armDelete === true)
  }

  // --------------------------------------------------------------------------
  // Per-monitor panels (Bottom layer, below windows).
  // --------------------------------------------------------------------------

  Variants {
    id: panels
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData
      objectName: "desktop-icons-panel"

      screen: modelData
      visible: true
      anchors { top: true; bottom: true; left: true; right: true }

      color: "transparent"
      updatesEnabled: true
      WlrLayershell.namespace: "omarchy-desktop-icons"
      WlrLayershell.layer: WlrLayer.Bottom
      // Taken briefly as Exclusive, which hands the panel the keyboard, then
      // held as OnDemand, so clicking a window takes it straight back (the
      // same as Omarchy's own keyboard panels).
      readonly property bool wantsKeyboard: (panel.inKeysMode && !root.ctxOpen) || root.renamePanel === panel
      property bool focusPrimed: false
      onWantsKeyboardChanged: panel.takeKeyboard()
      function takeKeyboard() {
        panel.focusPrimed = false
        if (panel.wantsKeyboard) focusPrimeTimer.restart()
      }
      Timer {
        id: focusPrimeTimer
        interval: 150
        onTriggered: panel.focusPrimed = true
      }
      WlrLayershell.keyboardFocus: panel.wantsKeyboard
        ? (panel.focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
        : WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      readonly property var hyproMonitor: Hyprland.monitorFor(modelData)
      readonly property var activeWs: hyproMonitor ? hyproMonitor.activeWorkspace : null
      readonly property int wsToplevels: activeWs ? activeWs.toplevels.values.length : 0
      readonly property bool busy: root.settings.autoHide && wsToplevels > 0
      readonly property bool showDesktopIcons: !busy

      readonly property real displayScale: Math.max(
        hyproMonitor ? hyproMonitor.scale : 1.0, 0.25) * root.settings.iconScale
      readonly property int panelIconPx: Math.round(root.baseIconPx * displayScale)
      readonly property int panelCellW: panelIconPx + Math.round(Style.space(22) * displayScale)
      readonly property int panelCellH: panelIconPx + (root.settings.showLabels ? Math.round(Style.space(26) * displayScale) : Math.round(Style.space(14) * displayScale))

      readonly property int gridUsable: Math.max(1, Math.floor(panel.width - root.sideInset * 2))
      // A grid over the whole screen below the bar; icons can be put in any cell.
      readonly property int rowsAvail: Math.max(1, Math.floor((panel.height - root.topInset - root.sideInset) / panelCellH))
      readonly property int gridCols: Math.max(1, Math.floor(gridUsable / panelCellW))
      // Columns are stretched to share the width the whole-cell grid would
      // leave over, so the outer gaps on the left and right match.
      readonly property real slotW: gridUsable / gridCols
      readonly property real gridX: root.sideInset
      readonly property real gridY: root.topInset
      readonly property var placement: root.placeItems(gridCols, rowsAvail, root.layoutRev)

      function cellAt(x, y) {
        var col = Math.floor((x - gridX) / slotW)
        var row = Math.floor((y - gridY) / panelCellH)
        if (col < 0 || row < 0 || col >= gridCols || row >= rowsAvail) return null
        return { col: col, row: row }
      }

      readonly property bool hovered: desktopHover.hovered

      readonly property bool inKeysMode: root.keysActive && root.keysPanel === panel

      function parkKb() {
        if (root.renamePanel !== panel) keyCatcher.forceActiveFocus()
      }

      onInKeysModeChanged: {
        if (inKeysMode) Qt.callLater(parkKb)
      }

      onBusyChanged: {
        if (panel.busy && root.keysActive) root.leaveKeys()
      }

      Item {
        id: desktopSurface
        anchors.fill: parent

        HoverHandler { id: desktopHover }

        opacity: showDesktopIcons ? 1 : 0

        Behavior on opacity {
          NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        MouseArea {
          id: backdrop
          anchors.fill: parent
          enabled: panel.showDesktopIcons
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onPressed: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              root.openContextMenu(panel, mouse.x, mouse.y)
              mouse.accepted = true
            } else if (mouse.button === Qt.LeftButton) {
              if (root.renamingKey !== "") root.finishRename(root.renameText(), true)
              root.clearSelection()
              root.enterKeys(true)
            }
          }
        }

        Item {
          id: keyCatcher
          anchors.fill: parent
          focus: true
          visible: panel.inKeysMode

          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            if (!panel.inKeysMode) return
            var shift = (event.modifiers & Qt.ShiftModifier) !== 0
            if (event.key === Qt.Key_Escape) {
              root.leaveKeys()
              event.accepted = true
            } else if (event.key === Qt.Key_F2) {
              root.startRename(panel, root.kbRow())
              event.accepted = true
            } else if (root.fileShortcut(panel, event)) {
              event.accepted = true
            } else if (event.key === Qt.Key_Delete) {
              var doomed = root.kbRow()
              if (root.canTrash(doomed)) root.trashPaths([doomed.path])
              event.accepted = true
            } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && shift)) {
              root.openContextMenuAtKeys(true)
              event.accepted = true
            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
              if (event.key === Qt.Key_Backtab || shift) root.openContextMenuAtKeys(false)
              else root.kbStep(1)
              event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              root.kbOpen()
              event.accepted = true
            } else if (event.key === Qt.Key_Right) {
              root.kbArrow(1, 0)
              event.accepted = true
            } else if (event.key === Qt.Key_Left) {
              root.kbArrow(-1, 0)
              event.accepted = true
            } else if (event.key === Qt.Key_Down) {
              root.kbArrow(0, 1)
              event.accepted = true
            } else if (event.key === Qt.Key_Up) {
              root.kbArrow(0, -1)
              event.accepted = true
            }
          }
        }

        // Icons are dragged as system drags (so they can be dropped on the
        // dock's Trash, a file manager, a browser...), which means a drop
        // back on the desktop arrives here rather than as a mouse release.
        // Only our own icons are taken; anything else is refused.
        DropArea {
          anchors.fill: parent
          enabled: panel.showDesktopIcons
          function center(drag) {
            return { x: drag.x + root.sysDrag.dx, y: drag.y + root.sysDrag.dy }
          }
          onEntered: function(drag) {
            if (!root.sysDrag) { drag.accepted = false; return }
            drag.accept(Qt.MoveAction)
            var c = center(drag)
            root.dragHover(panel, root.sysDrag.row, c.x, c.y)
          }
          onPositionChanged: function(drag) {
            if (!root.sysDrag) return
            var c = center(drag)
            root.dragHover(panel, root.sysDrag.row, c.x, c.y)
          }
          onExited: {
            if (root.dragPanel !== panel) return
            root.dragPanel = null
            root.dragCell = null
            root.dragOverTrash = false
          }
          onDropped: function(drop) {
            if (!root.sysDrag) { drop.accepted = false; return }
            var c = center(drop)
            root.dropItem(panel, root.sysDrag.row, c.x, c.y)
            drop.accept(Qt.MoveAction)
          }
        }

        // Where an icon dragged on this panel would land.
        Rectangle {
          readonly property var spot: root.dragPanel === panel && !root.dragOverTrash ? root.dragCell : null
          visible: !!spot
          x: spot ? panel.gridX + spot.col * panel.slotW : 0
          y: spot ? panel.gridY + spot.row * panel.panelCellH : 0
          width: panel.slotW
          height: panel.panelCellH
          radius: Math.max(2, Style.cornerRadius / 2)
          color: Qt.rgba(1, 1, 1, 0.06)
          border.width: Math.max(1, Style.space(1))
          border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.7)
        }

        // Icons sit at grid cells: a saved position when they have one (see
        // placeItems), otherwise the next free cell in sort order.
        Repeater {
          model: root.itemModel

          delegate: Item {
            id: cell
            required property int index
            required property string key
            required property string kind
            required property string label
            required property string path
            required property string resolvedIcon

            readonly property var spot: panel.placement.map[cell.key]
            visible: !!spot && panel.showDesktopIcons
            x: spot ? panel.gridX + spot.col * panel.slotW : 0
            y: spot ? panel.gridY + spot.row * panel.panelCellH : 0
            z: cellMouse.drag.active ? 10 : 0
            width: panel.slotW
            height: panel.panelCellH

            readonly property bool hovered: cellMouse.containsMouse
            readonly property bool isSelected: root.selectedKey === cell.key
            readonly property bool renaming: root.renamingKey === cell.key && root.renamePanel === panel
            readonly property bool dropHot: cell.kind === "trash"
              && ((root.dragPanel === panel && root.dragOverTrash) || trashDrop.containsDrag)

            function row() {
              return { key: cell.key, kind: cell.kind, label: cell.label, path: cell.path }
            }

            // What the drag carries: always the icon's key, for the desktop
            // itself; and for real files and folders their URL, so other
            // apps and the dock can take them. Home, drives and the Trash
            // carry no URL — dropping those anywhere else does nothing.
            function dragMime() {
              var m = { "application/x-omarchy-desktop-icon": cell.key }
              if (root.canTrash(cell.row()) && cell.path) {
                m["text/uri-list"] = Util.fileUrl(cell.path) + "\r\n"
                m["text/plain"] = String(cell.path)
              }
              return m
            }

            readonly property bool carried: !!root.sysDrag && root.sysDrag.row.key === cell.key

            // Everything that moves with the pointer while dragging.
            Item {
              id: body
              width: cell.width
              height: cell.height
              // Left dimmed in place while a system drag carries its image.
              opacity: cell.carried ? 0.4 : cellMouse.drag.active ? 0.8 : 1

              // Moving past the drag threshold turns the press into a
              // system drag of this icon; the image was grabbed on press.
              Drag.dragType: Drag.Automatic
              Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
              Drag.mimeData: cell.dragMime()
              Drag.active: cellMouse.drag.active
              Drag.onDragStarted: {
                root.sysDrag = { row: cell.row(), panel: panel,
                                 dx: body.width / 2 - body.Drag.hotSpot.x,
                                 dy: body.height / 2 - body.Drag.hotSpot.y }
                body.x = 0
                body.y = 0
              }
              Drag.onDragFinished: function(action) {
                body.x = 0
                body.y = 0
                cellMouse.dragged = false
                root.sysDrag = null
                root.dragPanel = null
                root.dragCell = null
                root.dragOverTrash = false
              }

              Rectangle {
                anchors.fill: parent
                anchors.margins: Math.max(1, Style.space(1))
                radius: Math.max(2, Style.cornerRadius / 2)
                color: cell.dropHot
                  ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.3)
                  : (cell.hovered ? Qt.rgba(1, 1, 1, 0.12)
                    : (cell.isSelected ? Qt.rgba(1, 1, 1, 0.07) : "transparent"))
                visible: cell.hovered || cell.isSelected || cell.dropHot

                Behavior on color { ColorAnimation { duration: 90 } }
              }

              Image {
                id: iconImg
                width: panel.panelIconPx
                height: panel.panelIconPx
                anchors.top: parent.top
                anchors.topMargin: Math.max(2, Style.space(3))
                anchors.horizontalCenter: parent.horizontalCenter
                source: cell.dropHot && root.trashOpenIcon !== "" ? root.trashOpenIcon : cell.resolvedIcon
                scale: cell.dropHot ? 1.08 : 1
                rotation: cell.dropHot && root.trashOpenIcon === "" ? -8 : 0
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                Behavior on rotation { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                // Decode at the drawn size in physical pixels. The window's own
                // ratio is the real fractional scale (e.g. 1.6); Screen's is
                // rounded to a whole number, which would decode at 2x and blur
                // on the way down.
                readonly property real dpr: panel.devicePixelRatio > 0 ? panel.devicePixelRatio : Screen.devicePixelRatio
                sourceSize: Qt.size(Math.ceil(panel.panelIconPx * dpr), Math.ceil(panel.panelIconPx * dpr))
                fillMode: Image.PreserveAspectFit
                mipmap: true
                smooth: true
              }

              // A soft rounded backing behind the label, sized to the text,
              // so names stay readable on busy or light wallpapers.
              Rectangle {
                id: labelBacking
                visible: labelText.visible && labelText.text !== ""
                anchors.centerIn: labelText
                width: Math.min(cell.width - Math.max(2, Style.space(2)), labelText.paintedWidth + Style.space(10))
                height: labelText.contentHeight + Style.space(2)
                radius: Math.max(3, Style.space(5))
                color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.55)
              }

              Text {
                id: labelText
                anchors.top: iconImg.bottom
                anchors.topMargin: Math.max(1, Style.space(1))
                anchors.left: parent.left
                anchors.right: parent.right
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignTop
                text: cell.label
                elide: Text.ElideMiddle
                maximumLineCount: 1
                visible: root.settings.showLabels && !cell.renaming
                color: Commons.Color.foreground
                textFormat: Text.PlainText
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
              }

              // Inline rename: Enter or a click elsewhere keeps the name,
              // Escape puts the old one back.
              Rectangle {
                id: renameBox
                visible: cell.renaming
                anchors.top: iconImg.bottom
                anchors.topMargin: Math.max(1, Style.space(1))
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(cell.width, Math.min(renameInput.contentWidth + Style.space(12), cell.width * 2.2))
                height: renameInput.implicitHeight + Style.space(4)
                radius: Math.max(2, Style.cornerRadius / 2)
                color: Commons.Color.menu.background
                border.width: Math.max(1, Style.space(1))
                border.color: Commons.Color.accent

                TextInput {
                  id: renameInput
                  property bool hadFocus: false
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(4)
                  anchors.rightMargin: Style.space(4)
                  verticalAlignment: TextInput.AlignVCenter
                  horizontalAlignment: TextInput.AlignHCenter
                  clip: true
                  selectByMouse: true
                  color: Commons.Color.menu.text
                  selectionColor: Commons.Color.accent
                  selectedTextColor: Commons.Color.menu.selectedText
                  font.family: Style.font.menuFamily
                  font.pixelSize: Style.font.body

                  function begin() {
                    root.renameInputItem = renameInput
                    text = cell.label
                    // The name without its extension is selected, as in Files.
                    var dot = cell.kind === "file" ? text.lastIndexOf(".") : -1
                    forceActiveFocus()
                    select(0, dot > 0 ? dot : text.length)
                  }

                  Connections {
                    target: cell
                    function onRenamingChanged() {
                      renameInput.hadFocus = false
                      if (cell.renaming) renameFocus.restart()
                    }
                  }

                  // The panel only takes the keyboard once it is asked to, so
                  // focus is given a moment to arrive.
                  Timer {
                    id: renameFocus
                    interval: 60
                    onTriggered: renameInput.begin()
                  }

                  onActiveFocusChanged: {
                    if (activeFocus) hadFocus = true
                    else if (hadFocus && cell.renaming) root.finishRename(text, true)
                  }
                  Keys.onReturnPressed: root.finishRename(text, true)
                  Keys.onEnterPressed: root.finishRename(text, true)
                  Keys.onEscapePressed: root.finishRename(text, false)
                }
              }
            }

            MouseArea {
              id: cellMouse
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              hoverEnabled: true
              enabled: !cell.renaming
              drag.target: body
              drag.threshold: Math.max(4, Style.space(6))
              property bool dragged: false

              function bodyCenter() {
                return body.mapToItem(desktopSurface, body.width / 2, body.height / 2)
              }

              onPressed: function(mouse) {
                dragged = false
                // Right-drags don't move icons.
                if (mouse.button !== Qt.LeftButton) {
                  drag.target = null
                  return
                }
                drag.target = body
                body.Drag.hotSpot.x = mouse.x
                body.Drag.hotSpot.y = mouse.y
                body.grabToImage(function(r) { body.Drag.imageSource = r.url })
              }
              onPositionChanged: {
                if (!drag.active) return
                dragged = true
                var c = bodyCenter()
                root.dragHover(panel, cell.row(), c.x, c.y)
              }
              onReleased: {
                if (!dragged) return
                var c = bodyCenter()
                body.x = 0
                body.y = 0
                root.dropItem(panel, cell.row(), c.x, c.y)
              }
              onClicked: function(mouse) {
                if (dragged) return
                if (mouse.button === Qt.LeftButton) {
                  if (root.settings.openOn !== "double") root.openItem(cell.row())
                  else root.enterKeys(true)
                  root.selectedKey = cell.key
                  root.kbIndex = cell.index
                } else if (mouse.button === Qt.RightButton) {
                  root.selectedKey = cell.key
                  root.kbIndex = cell.index
                  var p = cell.mapToItem(panel.contentItem, cell.width / 2, cell.height / 2)
                  root.openContextMenu(panel, p.x, p.y, false, cell.row())
                }
              }
              onDoubleClicked: function(mouse) {
                if (dragged || mouse.button !== Qt.LeftButton || root.settings.openOn !== "double") return
                root.openItem(cell.row())
                root.selectedKey = cell.key
                root.kbIndex = cell.index
              }
            }

            // Files dragged in from other apps (Files, a browser) and dropped
            // on the Trash icon are moved to the trash.
            DropArea {
              id: trashDrop
              anchors.fill: parent
              enabled: cell.kind === "trash"
              keys: ["text/uri-list"]
              onEntered: function(drag) {
                if (drag.hasUrls) drag.accept(Qt.MoveAction)
                else drag.accepted = false
              }
              onDropped: function(drop) {
                if (!drop.hasUrls) return
                root.trashUrls(drop.urls)
                drop.accept(Qt.MoveAction)
              }
            }
          }
        }
      }
    }
  }

  // --------------------------------------------------------------------------
  // Context menu.
  // --------------------------------------------------------------------------

  // File actions behind the icon menu, which mirrors Folio's
  // (bin/desktop-icons-files does what each of its entries does).
  readonly property string filesHelper: decodeURIComponent(String(Qt.resolvedUrl("bin/desktop-icons-files")).replace(/^file:\/\//, ""))

  function files(args) {
    Util.execArgv([root.filesHelper].concat(args))
  }

  // Icons that are folders, as Folio's menu treats them: they open, pin,
  // take pastes and open a terminal.
  function isFolderLike(row) {
    return !!row && (row.kind === "folder" || row.kind === "home" || row.kind === "drive" || row.kind === "netmount")
  }

  // What the menu needs to know about an icon that only the file can tell:
  // its type and apps, whether it's an archive, can run, is pinned.
  Process {
    id: infoProc
    property string forPath: ""
    stdout: StdioCollector { id: infoOut; waitForEnd: true }
    onExited: {
      if (!ctxMenu.target || ctxMenu.target.path !== infoProc.forPath) return
      try { ctxMenu.info = JSON.parse(infoOut.text || "null") } catch (e) { ctxMenu.info = null }
    }
  }

  function loadInfo(row) {
    ctxMenu.info = null
    if (!row || row.kind === "trash" || !row.path) return
    infoProc.running = false
    infoProc.forPath = row.path
    infoProc.command = [root.filesHelper, "info", row.path]
    infoProc.running = true
  }

  // target: the icon the menu is for, or null for the desktop menu.
  // armDelete: opened by Shift+Delete, on the Delete… row, asking to confirm.
  function openContextMenu(window, x, y, fromKeys, target, armDelete) {
    ctxMenu.open = false
    Qt.callLater(function() {
      ctxMenu.target = target || null
      ctxMenu.panel = window
      ctxMenu.armed = armDelete ? "delete" : ""
      ctxMenu.shifted = false
      ctxMenu.flyoutRow = null
      ctxMenu.flyoutKb = -1
      root.loadInfo(ctxMenu.target)
      ctxAnchor.window = window
      ctxAnchor.rect.x = Math.round(x)
      ctxAnchor.rect.y = Math.round(y)
      ctxMenu.kbRow = -1
      ctxMenu.open = true
      root.ctxOpen = true
      menuKey.focus = true
      menuKey.forceActiveFocus()
      if (armDelete) {
        var rows = ctxMenu.menuRows()
        ctxMenu.kbRow = rows.indexOf(trashRow)
        ctxMenu.paintRows()
      } else if (fromKeys) {
        ctxMenu.stepRow(1)
      }
    })
  }

  SettingsDialog {
    id: settingsDialog
    host: root
  }

  PopupWindow {
    id: ctxMenu
    objectName: "desktop-icons-menu"
    color: "transparent"
    property bool open: false
    property int kbRow: -1
    property var target: null
    property var panel: null
    // A destructive row clicked once ("delete" or "empty") asks for a second.
    property string armed: ""
    readonly property bool targetFile: root.canTrash(ctxMenu.target)
    readonly property bool targetFolder: root.isFolderLike(ctxMenu.target)
    readonly property bool targetTrash: !!ctxMenu.target && ctxMenu.target.kind === "trash"
    // From bin/desktop-icons-files info, once it answers; null until then.
    property var info: null
    readonly property bool archive: !!ctxMenu.info && ctxMenu.info.archive === true
    // Shift held: Trash becomes Delete…, as in Folio.
    property bool shifted: false
    // The Open With row while its submenu is open, and the submenu's
    // keyboard row.
    property var flyoutRow: null
    property int flyoutKb: -1
    readonly property var flyoutApps: ctxMenu.info && ctxMenu.info.apps ? ctxMenu.info.apps : []
    // What the open submenu lists: Open With's apps, or Sort By's orders
    // (Folio's sort menu: the orders, a line, then the one switch).
    readonly property bool sortFlyout: ctxMenu.flyoutRow !== null && ctxMenu.flyoutRow === sortRow
    readonly property var flyoutItems: {
      if (ctxMenu.sortFlyout) {
        var by = root.settings.sortBy
        return [
          { label: "Name", sort: "name", checked: by === "name" },
          { label: "Type", sort: "type", checked: by === "type" },
          { label: "Size", sort: "size", checked: by === "size" },
          { label: "Reverse Order", sort: "reverse", checked: !!root.settings.sortDesc, lineBefore: true }
        ]
      }
      return ctxMenu.flyoutApps.map(function(a) {
        return { label: a.isDefault ? a.name + " (default)" : a.name, app: a }
      })
    }

    function flyoutActivate(item) {
      if (!item) return
      if (item.app) { ctxMenu.openWith(item.app); return }
      ctxMenu.run(function() {
        root.cleanUp()
        if (item.sort === "reverse") root.setSetting("sortDesc", !root.settings.sortDesc)
        else root.setSetting("sortBy", item.sort)
      })
    }

    function run(fn) {
      ctxMenu.open = false
      fn()
    }
    visible: open
    implicitWidth: menuCard.implicitWidth
    implicitHeight: menuCard.implicitHeight

    function menuRows() {
      var out = []
      var list = ctxMenu.target ? itemRows : settingsRows
      for (var i = 0; i < list.children.length; i++) {
        var c = list.children[i]
        if (c.menuFocusable && c.visible) out.push(c)
      }
      return out
    }

    function paintRows() {
      var rows = ctxMenu.menuRows()
      for (var j = 0; j < rows.length; j++) rows[j].keyed = (j === ctxMenu.kbRow)
    }

    function stepRow(delta) {
      var rows = ctxMenu.menuRows()
      if (!rows.length) return
      var n = rows.length
      ctxMenu.kbRow = ((ctxMenu.kbRow + delta) % n + n) % n
      ctxMenu.paintRows()
    }

    function activateRow() {
      var rows = ctxMenu.menuRows()
      if (ctxMenu.kbRow < 0 || ctxMenu.kbRow >= rows.length) return
      rows[ctxMenu.kbRow].invoke()
    }

    FocusScope {
      id: menuKey
      anchors.fill: parent
      focus: ctxMenu.open
      visible: ctxMenu.open

      Keys.priority: Keys.BeforeItem
      Keys.onReleased: function(event) {
        if (event.key === Qt.Key_Shift) ctxMenu.shifted = false
      }
      Keys.onPressed: function(event) {
        var shift = (event.modifiers & Qt.ShiftModifier) !== 0
        if (event.key === Qt.Key_Shift) {
          ctxMenu.shifted = true
          return
        }
        // The Open With submenu, while it has the keyboard.
        if (ctxMenu.flyoutRow && ctxMenu.flyoutKb >= 0) {
          var n = ctxMenu.flyoutItems.length
          if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            ctxMenu.flyoutKb = (ctxMenu.flyoutKb + 1) % n
          } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            ctxMenu.flyoutKb = (ctxMenu.flyoutKb - 1 + n) % n
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            ctxMenu.flyoutActivate(ctxMenu.flyoutItems[ctxMenu.flyoutKb])
          } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Escape) {
            ctxMenu.flyoutRow = null
            ctxMenu.flyoutKb = -1
          }
          event.accepted = true
          return
        }
        if (event.key === Qt.Key_Right) {
          var rows = ctxMenu.menuRows()
          var at = rows[ctxMenu.kbRow]
          if (at && at.chevron) {
            ctxMenu.flyoutRow = at
            ctxMenu.flyoutKb = 0
          }
          event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
          ctxMenu.open = false
          event.accepted = true
        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab || event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
          var delta = (event.key === Qt.Key_Up) || (event.key === Qt.Key_Backtab) || (event.key === Qt.Key_Tab && shift) ? -1 : 1
          ctxMenu.stepRow(delta)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          ctxMenu.activateRow()
          event.accepted = true
        }
      }
    }

    function openWith(app) {
      if (!app || !ctxMenu.target) return
      var path = ctxMenu.target.path
      ctxMenu.run(function() { root.files(["open-with", app.id, path]) })
    }

    // Moving onto any other row closes the submenu, as in Folio.
    function closeFlyoutOnEnter(list) {
      for (var i = 0; i < list.children.length; i++) {
        var c = list.children[i]
        if (c && c.chevron === false && c.entered) c.entered.connect(function() { ctxMenu.flyoutRow = null; ctxMenu.flyoutKb = -1 })
      }
    }

    // The submenu: Open With's apps (the default first), or Sort By.
    PopupWindow {
      id: withMenu
      visible: ctxMenu.open && ctxMenu.flyoutRow !== null && ctxMenu.flyoutItems.length > 0
      color: "transparent"
      implicitWidth: withCard.implicitWidth
      implicitHeight: withCard.implicitHeight

      anchor {
        id: withAnchor
        window: ctxMenu
        edges: Edges.Right | Edges.Top
        gravity: Edges.Right | Edges.Bottom
        adjustment: PopupAdjustment.FlipX | PopupAdjustment.Slide
        onAnchoring: {
          var r = ctxMenu.flyoutRow
          if (!r) return
          var rect = ctxMenu.contentItem.mapFromItem(r, 0, 0, r.width, r.height)
          withAnchor.rect.x = Math.round(rect.x)
          // The submenu's first row lines up with the row that opened it.
          withAnchor.rect.y = Math.round(rect.y) - 4
          withAnchor.rect.width = Math.round(rect.width)
          withAnchor.rect.height = Math.round(rect.height)
        }
      }

      MenuCard {
        id: withCard

        Repeater {
          model: ctxMenu.flyoutItems
          delegate: ColumnLayout {
            required property var modelData
            required property int index
            Layout.fillWidth: true
            spacing: 0
            MenuSeparator { visible: !!modelData.lineBefore }
            MenuActionRow {
              label: modelData.label
              checked: !!modelData.checked
              keyed: ctxMenu.flyoutKb === index
              onTrigger: ctxMenu.flyoutActivate(modelData)
            }
          }
        }
      }
    }

    HyprlandFocusGrab {
      active: ctxMenu.open
      windows: [ctxMenu, withMenu]
      onCleared: {
        ctxMenu.open = false
        root.leaveKeys()
      }
    }

    onOpenChanged: {
      if (!open) root.ctxOpen = false
    }

    anchor {
      id: ctxAnchor
      adjustment: PopupAdjustment.Slide
      edges: Edges.Top | Edges.Left
      gravity: Edges.Bottom | Edges.Right
      rect.width: 1
      rect.height: 1

      onAnchoring: {
        var w = ctxAnchor.window
        var vw = w ? w.width : 0
        var vh = w ? w.height : 0
        var pad = Style.space(8)
        if (vw > 0) ctxAnchor.rect.x = Math.max(pad, Math.min(ctxAnchor.rect.x, vw - ctxMenu.implicitWidth - pad))
        if (vh > 0) ctxAnchor.rect.y = Math.max(pad, Math.min(ctxAnchor.rect.y, vh - ctxMenu.implicitHeight - pad))
      }
    }

    MenuCard {
      id: menuCard

      ColumnLayout {
        id: rowList
        Layout.fillWidth: true
        spacing: 0

        // The selected icon's menu: Folio's right-click menu, entry for
        // entry, apart from the Trash icon, which keeps its own.
        ColumnLayout {
          id: itemRows
          Layout.fillWidth: true
          visible: !!ctxMenu.target
          spacing: 0
          Component.onCompleted: ctxMenu.closeFlyoutOnEnter(itemRows)

          // Trash.
          MenuActionRow {
            label: "Open"
            visible: ctxMenu.targetTrash
            onTrigger: ctxMenu.run(function() { root.openItem(ctxMenu.target) })
          }
          MenuSeparator { visible: ctxMenu.targetTrash }
          MenuActionRow {
            label: ctxMenu.armed === "empty" ? "Click again to empty the Trash" : "Empty Trash…"
            danger: ctxMenu.armed === "empty"
            visible: ctxMenu.targetTrash
            onTrigger: {
              if (ctxMenu.armed !== "empty") { ctxMenu.armed = "empty"; return }
              ctxMenu.run(function() { root.emptyTrash() })
            }
          }

          // Everything else: files, folders, Home, drives and network mounts.
          MenuActionRow {
            // Names the app it opens in, as Folio does: "Open With Files".
            label: ctxMenu.targetFolder ? "Open Folder"
              : ctxMenu.archive ? "Extract"
              : (ctxMenu.info && ctxMenu.info.defaultApp) ? "Open With " + ctxMenu.info.defaultApp
              : "Open"
            keys: "\u23ce"
            visible: !!ctxMenu.target && !ctxMenu.targetTrash && !(ctxMenu.info && ctxMenu.info.mime === "inode/symlink")
            onTrigger: {
              var row = ctxMenu.target
              if (ctxMenu.archive) ctxMenu.run(function() { root.files(["extract", row.path]) })
              else ctxMenu.run(function() { root.openItem(row) })
            }
          }
          MenuActionRow {
            id: openWithRow
            label: "Open With"
            chevron: true
            visible: !ctxMenu.targetTrash && ctxMenu.flyoutApps.length > 0
            onEntered: ctxMenu.flyoutRow = openWithRow
            onTrigger: ctxMenu.flyoutRow = openWithRow
          }
          MenuActionRow {
            label: "Preview"
            keys: "Space"
            visible: !!ctxMenu.target && !ctxMenu.targetTrash
            onTrigger: { var p = ctxMenu.target.path; ctxMenu.run(function() { root.files(["preview", p]) }) }
          }
          MenuActionRow {
            label: ctxMenu.info && ctxMenu.info.pinned ? "Unpin" : "Pin"
            keys: "Ctrl+P"
            visible: ctxMenu.targetFolder
            onTrigger: {
              var p = ctxMenu.target.path
              var verb = ctxMenu.info && ctxMenu.info.pinned ? "unpin" : "pin"
              ctxMenu.run(function() { root.files([verb, p]) })
            }
          }
          MenuSeparator { visible: !!ctxMenu.target && !ctxMenu.targetTrash }
          MenuActionRow {
            label: "Rename…"
            keys: "F2"
            visible: ctxMenu.targetFile
            onTrigger: {
              var row = ctxMenu.target
              var panel = ctxMenu.panel
              ctxMenu.run(function() { root.startRename(panel, row) })
            }
          }
          MenuActionRow {
            label: "Duplicate"
            keys: "Ctrl+Shift+D"
            visible: ctxMenu.targetFile
            onTrigger: { var p = ctxMenu.target.path; ctxMenu.run(function() { root.files(["duplicate", p]) }) }
          }
          MenuActionRow {
            label: "Copy"
            keys: "Ctrl+C"
            visible: !!ctxMenu.target && !ctxMenu.targetTrash
            onTrigger: { var p = ctxMenu.target.path; ctxMenu.run(function() { root.files(["copy", p]) }) }
          }
          MenuActionRow {
            label: "Cut"
            keys: "Ctrl+X"
            visible: ctxMenu.targetFile
            onTrigger: { var p = ctxMenu.target.path; ctxMenu.run(function() { root.files(["cut", p]) }) }
          }
          MenuActionRow {
            label: "Paste Into Folder"
            visible: ctxMenu.targetFolder
            rowEnabled: !!ctxMenu.info && ctxMenu.info.canPaste === true
            onTrigger: { var p = ctxMenu.target.path; ctxMenu.run(function() { root.files(["paste", p]) }) }
          }
          MenuActionRow {
            label: "Copy Path"
            keys: "Ctrl+Shift+C"
            visible: !!ctxMenu.target && !ctxMenu.targetTrash
            onTrigger: ctxMenu.run(function() { root.copyPath(ctxMenu.target) })
          }
          MenuSeparator { visible: !!ctxMenu.target && !ctxMenu.targetTrash }
          MenuActionRow {
            label: "Compress"
            visible: ctxMenu.targetFile && !ctxMenu.archive
            onTrigger: { var p = ctxMenu.target.path; ctxMenu.run(function() { root.files(["compress", p]) }) }
          }
          MenuActionRow {
            label: ctxMenu.info && ctxMenu.info.runs ? "Make Not Executable" : "Make Executable"
            visible: ctxMenu.targetFile && !!ctxMenu.info && ctxMenu.info.canRun === true
            onTrigger: {
              var p = ctxMenu.target.path
              var on = !(ctxMenu.info && ctxMenu.info.runs)
              ctxMenu.run(function() { root.files(["executable", on ? "on" : "off", p]) })
            }
          }
          MenuActionRow {
            label: "Open Terminal Here"
            visible: ctxMenu.targetFolder
            onTrigger: { var p = ctxMenu.target.path; ctxMenu.run(function() { root.files(["terminal", p]) }) }
          }
          MenuSeparator { visible: ctxMenu.targetFile }
          // Trash moves it to the Trash; with Shift held it becomes Delete…,
          // which deletes for good after a second click.
          MenuActionRow {
            id: trashRow
            readonly property bool forGood: ctxMenu.shifted || ctxMenu.armed === "delete"
            label: ctxMenu.armed === "delete" ? "Click again to delete for good" : (forGood ? "Delete…" : "Trash")
            keys: ctxMenu.armed === "delete" ? "" : (forGood ? "Shift+Delete" : "Delete")
            danger: ctxMenu.armed === "delete"
            visible: ctxMenu.targetFile
            onTrigger: {
              if (trashRow.forGood || trashRow.shiftClick) {
                if (ctxMenu.armed !== "delete") { ctxMenu.armed = "delete"; return }
                var row = ctxMenu.target
                ctxMenu.run(function() { root.deletePermanently(row) })
              } else {
                var p = ctxMenu.target.path
                ctxMenu.run(function() { root.trashPaths([p]) })
              }
            }
          }
        }

        // The desktop menu.
        ColumnLayout {
          id: settingsRows
          Layout.fillWidth: true
          visible: !ctxMenu.target
          spacing: 0
          Component.onCompleted: ctxMenu.closeFlyoutOnEnter(settingsRows)

          MenuActionRow { label: "New Folder"; onTrigger: ctxMenu.run(function() { root.newFolder() }) }
          MenuActionRow { label: "Clean Up"; onTrigger: ctxMenu.run(function() { root.cleanUp() }) }

          MenuActionRow {
            id: sortRow
            label: "Sort By"
            chevron: true
            onEntered: ctxMenu.flyoutRow = sortRow
            onTrigger: ctxMenu.flyoutRow = sortRow
          }

          MenuSeparator {}

          MenuActionRow {
            label: "Change Background…"
            onTrigger: ctxMenu.run(function() { Util.execArgv(["omarchy", "menu", "summon", "background"]) })
          }
          // Everything set once and left (alignment, icon size, labels,
          // click behaviour, auto-hide, what shows) lives in the dialog.
          MenuActionRow {
            label: "Desktop Settings…"
            onTrigger: ctxMenu.run(function() { root.leaveKeys(); settingsDialog.open() })
          }
        }
      }
    }
  }
}