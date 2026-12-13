import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

Panel {
  id: root
  moduleName: "user.laptop-controls"
  ipcTarget: "user.laptop-controls"

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.popups.text
  readonly property string ff: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property string controlsPath: String(Qt.resolvedUrl("controls.json")).replace(/^file:\/\//, "")

  property string hostKind: "desktop"
  property string lastRawConfig: ""
  property string panelTitle: "Laptop Controls"
  property var sections: []
  property var allSections: []
  property string configError: ""
  property var stateMap: ({})

  property bool customizeMode: false
  property string pendingConfirmKey: ""

  property string focusSectionId: ""
  property int selectedIndex: 0
  property bool cursorActive: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function modeIcon(mode) {
    if (mode === "tent") return "󰈺"
    if (mode === "tablet") return "󰓷"
    if (mode === "portrait") return "󰆟"
    return "󰌢"
  }

  function readState(key, fallback) {
    var val = stateMap ? stateMap[key] : undefined
    return val !== undefined && val !== null && String(val) !== "" ? String(val) : (fallback || "")
  }

  function sectionSummary(secId) {
    for (var i = 0; i < sections.length; i++) {
      if (sections[i].id === secId) return Model.displayValue(sections[i], stateMap)
    }
    return ""
  }

  function loadConfigText(raw) {
    if (!raw) return
    root.lastRawConfig = raw
    var hidden = root.setting("hiddenSections", [])
    var parsed = Model.parseConfig(raw, hidden, root.hostKind)
    if (!parsed.ok) {
      root.configError = parsed.error
      return
    }
    root.configError = ""
    root.panelTitle = parsed.title
    root.sections = parsed.sections
    root.allSections = parsed.allSections
    if (root.sections.length > 0) {
      var found = false
      for (var i = 0; i < root.sections.length; i++) {
        if (root.sections[i].id === root.focusSectionId) { found = true; break }
      }
      if (!found) root.focusSectionId = root.sections[0].id
    }
    root.refresh()
  }

  function refresh() {
    if (sections.length === 0) return
    var script = Model.buildPollCommand(sections)
    if (!script) return
    if (pollProc.running) pollProc.running = false
    pollProc.command = ["bash", "-lc", script]
    pollProc.running = true
  }

  function runShellCommand(cmd, closeFirst) {
    if (!cmd) return
    if (closeFirst) root.close()
    var wrapped = "export PATH=\"$HOME/.local/bin:$PATH\"; " + cmd
    Quickshell.execDetached(["bash", "-lc", wrapped])
    if (!closeFirst) settleTimer.restart()
  }

  function selectPill(sec, opt) {
    if (!sec || !opt) return
    if (sec.confirm && readState(sec.id, sec.fallback) !== opt.value) {
      var key = sec.id + ":" + opt.value
      if (root.pendingConfirmKey !== key) {
        root.pendingConfirmKey = key
        confirmTimer.restart()
        return
      }
      root.pendingConfirmKey = ""
      confirmTimer.stop()
    }
    var patch = {}
    patch[sec.id] = opt.value
    root.stateMap = Model.mergeState(root.stateMap, patch)
    runShellCommand(Model.formatCommand(sec.setCmd, opt.value), false)
  }

  function toggleItem(item) {
    if (!item) return
    if (item.noOptimistic) {
      if (syncToggleProc.running) syncToggleProc.running = false
      syncToggleProc.command = ["bash", "-lc", "export PATH=\"$HOME/.local/bin:$PATH\"; " + item.toggleCmd]
      syncToggleProc.running = true
      return
    }
    var cur = readState(item.id, "off")
    var patch = {}
    patch[item.id] = (cur === "on") ? "off" : "on"
    root.stateMap = Model.mergeState(root.stateMap, patch)
    runShellCommand(item.toggleCmd, false)
  }

  function runAction(item) {
    if (!item) return
    runShellCommand(item.cmd, item.closeOnRun)
  }

  function toggleSectionEnabled(secId) {
    if (!secId) return
    var py = "import json, os, sys; p, sid = sys.argv[1], sys.argv[2]; data = json.load(open(p)); " +
             "[s.__setitem__('enabled', not s.get('enabled', True)) for s in data.get('sections', []) if s.get('id') == sid]; " +
             "tmp = p + '.tmp'; json.dump(data, open(tmp, 'w'), indent=2); os.replace(tmp, p)"
    Quickshell.execDetached(["python3", "-c", py, root.controlsPath, String(secId)])
  }

  function focusedSectionIndex() {
    for (var i = 0; i < sections.length; i++) {
      if (sections[i].id === focusSectionId) return i
    }
    return 0
  }

  function moveCursor(dy) {
    if (customizeMode || sections.length === 0) return
    var idx = focusedSectionIndex()
    var nextIdx = (idx + dy + sections.length) % sections.length
    var sec = sections[nextIdx]
    focusSectionId = sec.id
    var choices = Model.sectionChoices(sec)
    if (sec.type === "pills") {
      var curVal = readState(sec.id, sec.fallback)
      var match = 0
      for (var i = 0; i < choices.length; i++) {
        if (choices[i].value === curVal) { match = i; break }
      }
      selectedIndex = match
    } else {
      selectedIndex = Math.max(0, Math.min(choices.length - 1, selectedIndex))
    }
  }

  function moveCursorH(dx) {
    if (customizeMode || sections.length === 0) return
    var sec = sections[focusedSectionIndex()]
    var choices = Model.sectionChoices(sec)
    if (choices.length === 0) return
    selectedIndex = Math.max(0, Math.min(choices.length - 1, selectedIndex + dx))
  }

  function activateCursor() {
    if (customizeMode || sections.length === 0) return
    var sec = sections[focusedSectionIndex()]
    var choices = Model.sectionChoices(sec)
    if (selectedIndex < 0 || selectedIndex >= choices.length) return
    var choice = choices[selectedIndex]
    if (sec.type === "pills") {
      if (choice && choice._isExtraToggle) toggleItem(choice)
      else selectPill(sec, choice)
    }
    else if (sec.type === "toggles") toggleItem(choice)
    else if (sec.type === "actions") runAction(choice)
  }

  onOpenedChanged: {
    if (opened) {
      root.cursorActive = false
      root.customizeMode = false
      root.pendingConfirmKey = ""
      confirmTimer.stop()
      if (root.sections.length > 0) root.focusSectionId = root.sections[0].id
      root.selectedIndex = 0
      root.refresh()
    } else {
      root.customizeMode = false
      root.pendingConfirmKey = ""
      confirmTimer.stop()
    }
  }

  Process {
    id: hostProc
    running: true
    command: ["hostname"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var nextKind = Model.hostKindFromName(text)
        if (nextKind !== root.hostKind) {
          root.hostKind = nextKind
          if (root.lastRawConfig !== "") root.loadConfigText(root.lastRawConfig)
        }
      }
    }
  }

  FileView {
    id: configFile
    path: root.controlsPath
    watchChanges: true
    printErrors: false
    onLoaded: root.loadConfigText(text())
    onLoadFailed: root.configError = "Failed to load controls.json"
    onFileChanged: reload()
  }

  Process {
    id: pollProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parsePollOutput(text)
        if (Object.keys(parsed).length > 0) {
          root.stateMap = Model.mergeState(root.stateMap, parsed)
        }
      }
    }
  }

  Process {
    id: syncToggleProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) settleTimer.restart()
  }

  Timer {
    id: settleTimer
    interval: 250
    repeat: false
    onTriggered: root.refresh()
  }

  Timer {
    id: confirmTimer
    interval: 3000
    repeat: false
    onTriggered: root.pendingConfirmKey = ""
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.modeIcon(root.readState("mode", "laptop"))
    tooltipText: {
      var lines = [root.panelTitle]
      var modeText = root.sectionSummary("mode")
      var sleepText = root.sectionSummary("idlesleep")
      var fanText = root.sectionSummary("fan_profile")
      var gpuText = root.sectionSummary("gpu")
      var batText = root.sectionSummary("battery_limit")
      if (modeText) lines.push("Mode: " + modeText)
      if (sleepText) lines.push("Idle Sleep: " + sleepText)
      if (fanText && fanText !== "N/A") lines.push("Fan: " + fanText)
      if (gpuText && gpuText !== "N/A") {
        var rtd3 = root.readState("nvidia_rtd3", "off") === "on" ? " (RTD3)" : ""
        lines.push("GPU: " + gpuText + rtd3)
      }
      if (batText && batText !== "N/A") lines.push("Charge Limit: " + batText)
      return lines.join("\n")
    }
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(660))

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: panelColumn.implicitHeight

      onMoveRequested: function(dx, dy) {
        if (root.customizeMode) return
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) root.moveCursorH(dx)
      }
      onActivateRequested: if (!root.customizeMode && root.cursorActive) root.activateCursor()
      onCloseRequested: {
        if (root.customizeMode) root.customizeMode = false
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
        Binding {
          target: scrollArea.contentItem
          property: "interactive"
          value: panelColumn.implicitHeight > scrollArea.height
        }

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: Style.space(10)

          // ---------- Hero ----------
          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, customizeBtn.implicitHeight)

            Text {
              id: heroIcon
              textFormat: Text.PlainText
              text: root.modeIcon(root.readState("mode", "laptop"))
              color: root.fg
              font.family: root.ff
              font.pixelSize: Style.font.display
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: customizeBtn.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                text: root.panelTitle
                color: root.fg
                font.family: root.ff
                font.pixelSize: Style.font.title
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                text: {
                  if (root.customizeMode) return "Show or hide sections"
                  var parts = []
                  var m = root.sectionSummary("mode")
                  var s = root.sectionSummary("idlesleep")
                  if (m) parts.push(m)
                  if (s) parts.push("Sleep " + s)
                  return parts.join(" · ")
                }
                color: Qt.darker(root.fg, 1.4)
                font.family: root.ff
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                width: parent.width
              }
            }

            Button {
              id: customizeBtn
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              text: root.customizeMode ? "󰄬" : "󰒓"
              tooltipText: root.customizeMode ? "Done" : "Show / Hide Sections"
              fontSize: Style.font.body
              foreground: root.fg
              fontFamily: root.ff
              horizontalPadding: Style.spacing.xs
              verticalPadding: Style.space(2)
              active: root.customizeMode
              onClicked: root.customizeMode = !root.customizeMode
            }
          }

          Text {
            visible: root.configError !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: "Config error: " + root.configError
            color: "#ff6b6b"
            font.family: root.ff
            font.pixelSize: Style.font.caption
          }

          // ---------- Customize Mode Checklist ----------
          Column {
            visible: root.customizeMode
            width: panelColumn.width
            spacing: Style.space(8)

            PanelSeparator {
              foreground: root.fg
            }

            Repeater {
              model: root.allSections

              Item {
                id: custRow
                required property var modelData
                width: panelColumn.width
                implicitHeight: Math.max(custTitle.implicitHeight, custToggle.implicitHeight)

                Text {
                  id: custTitle
                  textFormat: Text.PlainText
                  text: custRow.modelData.title
                  color: custRow.modelData.enabled ? root.fg : Qt.darker(root.fg, 1.6)
                  font.family: root.ff
                  font.pixelSize: Style.font.bodySmall
                  anchors.left: parent.left
                  anchors.right: custToggle.left
                  anchors.rightMargin: Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  elide: Text.ElideRight
                }

                Button {
                  id: custToggle
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: custRow.modelData.enabled ? "ON" : "OFF"
                  fontSize: Style.font.caption
                  foreground: root.fg
                  fontFamily: root.ff
                  horizontalPadding: Style.spacing.sm
                  verticalPadding: Style.space(2)
                  bordered: true
                  active: custRow.modelData.enabled
                  onClicked: root.toggleSectionEnabled(custRow.modelData.id)
                }
              }
            }

            PanelSeparator {
              foreground: root.fg
            }

            Button {
              width: panelColumn.width
              text: "󰒓 Edit controls.json"
              fontSize: Style.font.caption
              foreground: root.fg
              fontFamily: root.ff
              horizontalPadding: Style.spacing.sm
              verticalPadding: Style.space(4)
              bordered: true
              onClicked: root.runShellCommand("omarchy-launch-editor \"$HOME/.config/omarchy/plugins/user.laptop-controls/controls.json\"", true)
            }
          }

          // ---------- Dynamic Sections ----------
          Repeater {
            model: root.customizeMode ? [] : root.sections

            Column {
              id: secCol
              required property var modelData
              required property int index

              width: panelColumn.width
              spacing: Style.space(6)

              PanelSeparator {
                foreground: root.fg
              }

              Item {
                width: parent.width
                implicitHeight: Math.max(secHeader.implicitHeight, secStatus.implicitHeight)

                PanelSectionHeader {
                  id: secHeader
                  text: secCol.modelData.title
                  foreground: root.fg
                  fontFamily: root.ff
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: secStatus
                  visible: secCol.modelData.type === "pills"
                  textFormat: Text.PlainText
                  text: secCol.modelData.type === "pills" ? Model.displayValue(secCol.modelData, root.stateMap) : ""
                  color: Qt.darker(root.fg, 1.4)
                  font.family: root.ff
                  font.pixelSize: Style.font.caption
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              Grid {
                id: choiceGrid
                width: parent.width
                readonly property var choices: Model.sectionChoices(secCol.modelData)
                columns: Math.max(1, Math.min(4, choices.length))
                spacing: Style.spacing.xs

                readonly property real cellWidth: columns > 0
                  ? (width - spacing * (columns - 1)) / columns
                  : 0

                Repeater {
                  model: choiceGrid.choices

                  Button {
                    id: choiceBtn
                    required property var modelData
                    required property int index

                    readonly property string secType: secCol.modelData.type
                    readonly property string secId: secCol.modelData.id
                    readonly property bool isExtraToggle: secType === "pills" && !!choiceBtn.modelData._isExtraToggle
                    readonly property bool isOn: (secType === "toggles" || isExtraToggle) && root.readState(choiceBtn.modelData.id, "off") === "on"
                    readonly property bool isPillActive: secType === "pills" && !isExtraToggle && root.readState(secId, secCol.modelData.fallback) === choiceBtn.modelData.value
                    readonly property bool isConfirming: secType === "pills" && !isExtraToggle && root.pendingConfirmKey === (secId + ":" + choiceBtn.modelData.value)

                    width: choiceGrid.cellWidth
                    text: {
                      if (isConfirming) return "Confirm?"
                      if (secType === "toggles" || isExtraToggle) return (isOn ? choiceBtn.modelData.iconOn : choiceBtn.modelData.iconOff) + " " + choiceBtn.modelData.label
                      if (secType === "pills") return choiceBtn.modelData.label
                      return (choiceBtn.modelData.icon ? choiceBtn.modelData.icon + " " : "") + choiceBtn.modelData.label
                    }
                    tooltipText: choiceBtn.modelData.tooltip || ""
                    fontSize: Style.font.caption
                    foreground: root.fg
                    fontFamily: root.ff
                    horizontalPadding: Style.spacing.xs
                    verticalPadding: Style.space(2)
                    bordered: true

                    selected: isConfirming
                    active: isPillActive || isOn
                    hasCursor: root.cursorActive && root.focusSectionId === secId && root.selectedIndex === choiceBtn.index

                    onClicked: {
                      if (isExtraToggle) root.toggleItem(choiceBtn.modelData)
                      else if (secType === "pills") root.selectPill(secCol.modelData, choiceBtn.modelData)
                      else if (secType === "toggles") root.toggleItem(choiceBtn.modelData)
                      else root.runAction(choiceBtn.modelData)
                    }
                    onHovered: function(isHovered) {
                      if (!isHovered) return
                      root.cursorActive = true
                      root.focusSectionId = choiceBtn.secId
                      root.selectedIndex = choiceBtn.index
                    }
                  }
                }
              }
            }
          }

          Item {
            width: parent.width
            height: Style.space(4)
          }
        }
      }
    }
  }
}
