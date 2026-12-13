import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Desktop Settings: the choices people make once and leave, kept out of the
// right-click menu. Every control writes straight through host.setSetting, so
// changes show on the desktop behind the dialog as they're made.
Item {
  id: dlg

  // The DesktopIcons root: settings, setSetting(), cleanUp(), refreshAll().
  required property var host
  property bool opened: false

  function open() { dlg.opened = true }
  function close() { dlg.opened = false }

  readonly property var s: dlg.host.settings
  readonly property color fg: Commons.Color.popups.text
  readonly property color dim: Util.alpha(Commons.Color.popups.text, 0.6)

  // A labelled row with its control on the right.
  component SettingRow: RowLayout {
    property alias label: rowLabel.text
    Layout.fillWidth: true
    Layout.minimumHeight: Style.space(34)
    spacing: Style.space(16)
    Text {
      id: rowLabel
      Layout.fillWidth: true
      textFormat: Text.PlainText
      color: dlg.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
  }

  // A row that is just a switch: the whole row flips it.
  component SwitchRow: MouseArea {
    id: sw
    property string label: ""
    property bool checked: false
    signal flipped()
    Layout.fillWidth: true
    implicitHeight: Math.max(Style.space(34), knob.implicitHeight)
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: sw.flipped()
    Text {
      anchors.left: parent.left
      anchors.right: knob.left
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: sw.label
      color: dlg.fg
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
    ToggleSwitch {
      id: knob
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: sw.checked
      interactive: false
      hasCursor: sw.containsMouse
    }
  }

  component Heading: PanelSectionHeader {
    Layout.fillWidth: true
    Layout.topMargin: Style.space(6)
    foreground: Commons.Color.popups.text
  }

  component Choice: ButtonGroup {
    foreground: Commons.Color.popups.text
    background: Commons.Color.popups.background
    fontSize: Style.font.caption
    spacing: Style.space(4)
  }

  OverlayWindow {
    shown: dlg.opened
    WlrLayershell.namespace: "omarchy-desktop-icons-settings"

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.background, 0.55)
      MouseArea { anchors.fill: parent; onClicked: dlg.close() }
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: dlg.close()

      BorderSurface {
        id: card
        anchors.centerIn: parent
        // Shrink rather than clip on small or heavily scaled outputs.
        scale: Math.min(1,
          (keys.width - Style.space(32)) / Math.max(1, width),
          (keys.height - Style.space(32)) / Math.max(1, height))
        color: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
        radius: Style.cornerRadius
        padding: Style.space(20)
        implicitWidth: Math.round(Style.space(640))
        implicitHeight: body.implicitHeight + contentTopInset + contentBottomInset

        MouseArea { anchors.fill: parent; onClicked: {} }

        ColumnLayout {
          id: body
          anchors.fill: parent
          anchors.topMargin: card.contentTopInset
          anchors.bottomMargin: card.contentBottomInset
          anchors.leftMargin: card.contentLeftInset
          anchors.rightMargin: card.contentRightInset
          spacing: Style.space(14)

          Text {
            textFormat: Text.PlainText
            text: "Desktop Settings"
            color: dlg.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            font.bold: true
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(28)

            // Left: arrangement, icons, behaviour.
            ColumnLayout {
              Layout.fillWidth: true
              Layout.preferredWidth: 1
              Layout.alignment: Qt.AlignTop
              spacing: Style.space(2)

              Heading { text: "Arrange"; Layout.topMargin: 0 }
              SettingRow {
                label: "Sort by"
                Choice {
                  options: [{ value: "name", label: "Name" }, { value: "type", label: "Type" }, { value: "size", label: "Size" }]
                  value: dlg.s.sortBy
                  onChanged: function(v) { dlg.host.cleanUp(); dlg.host.setSetting("sortBy", v) }
                }
              }
              SwitchRow {
                label: "Reverse order"
                checked: dlg.s.sortDesc
                onFlipped: { dlg.host.cleanUp(); dlg.host.setSetting("sortDesc", !dlg.s.sortDesc) }
              }
              SettingRow {
                label: "Align"
                Choice {
                  options: [{ value: "left", label: "Left" }, { value: "center", label: "Center" }, { value: "right", label: "Right" }]
                  value: dlg.s.align
                  onChanged: function(v) { dlg.host.setSetting("align", v) }
                }
              }

              Heading { text: "Icons" }
              SettingRow {
                label: "Size"
                Choice {
                  options: [{ value: "small", label: "Small" }, { value: "medium", label: "Medium" }, { value: "large", label: "Large" }]
                  value: dlg.s.iconSize
                  onChanged: function(v) { dlg.host.setSetting("iconSize", v) }
                }
              }
              SwitchRow {
                label: "Show labels"
                checked: dlg.s.showLabels
                onFlipped: dlg.host.setSetting("showLabels", !dlg.s.showLabels)
              }

              Heading { text: "Behavior" }
              SettingRow {
                label: "Open items with"
                Choice {
                  options: [{ value: "single", label: "One click" }, { value: "double", label: "Two clicks" }]
                  value: dlg.s.openOn === "double" ? "double" : "single"
                  onChanged: function(v) { dlg.host.setSetting("openOn", v) }
                }
              }
              SwitchRow {
                label: "Hide while windows are open"
                checked: dlg.s.autoHide
                onFlipped: dlg.host.setSetting("autoHide", !dlg.s.autoHide)
              }
            }

            // Right: what shows on the desktop.
            ColumnLayout {
              Layout.fillWidth: true
              Layout.preferredWidth: 1
              Layout.alignment: Qt.AlignTop
              spacing: Style.space(2)

              Heading { text: "Show on Desktop"; Layout.topMargin: 0 }
              SwitchRow { label: "Files in ~/Desktop"; checked: dlg.s.showDesktopFiles; onFlipped: dlg.host.setSetting("showDesktopFiles", !dlg.s.showDesktopFiles) }
              SwitchRow { label: "Home folder"; checked: dlg.s.showHome; onFlipped: dlg.host.setSetting("showHome", !dlg.s.showHome) }
              SwitchRow { label: "Trash"; checked: dlg.s.showTrash; onFlipped: dlg.host.setSetting("showTrash", !dlg.s.showTrash) }
              SwitchRow { label: "Mounted drives"; checked: dlg.s.showDrives; onFlipped: dlg.host.setSetting("showDrives", !dlg.s.showDrives) }
              SwitchRow { label: "Network mounts"; checked: dlg.s.showNetworkMounts; onFlipped: dlg.host.setSetting("showNetworkMounts", !dlg.s.showNetworkMounts) }
            }
          }

          PanelSeparator { Layout.fillWidth: true; foreground: Commons.Color.popups.text }

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            Button {
              text: "Rescan Desktop"
              bordered: true
              foreground: Commons.Color.popups.text
              tooltipText: "Re-read ~/Desktop, drives and network mounts"
              onClicked: dlg.host.refreshAll()
            }
            Item { Layout.fillWidth: true }
            Button {
              text: "Done"
              bordered: true
              selected: true
              foreground: Commons.Color.popups.text
              onClicked: dlg.close()
            }
          }
        }
      }
    }
  }
}
