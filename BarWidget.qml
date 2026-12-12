import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Power profile switch + RTC wake alarm for the bar.
// Profile changes go through power-profiles-daemon (polkit allow_active).
// The RTC alarm is set by /usr/local/bin/omarchy-wake-alarm through pkexec;
// install.sh adds that helper and a polkit rule so no password is needed.
BarWidget {
  id: root
  moduleName: "huang.power"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property string profile: "balanced"
  property string alarmEpoch: ""
  property int wakeMinutes: 30
  property bool wakeInHours: false
  property bool popupOpen: false
  property bool alarmBusy: false
  property bool alarmFailed: false
  property bool suspendAfterSet: false
  property string message: ""

  readonly property bool alarmSet: alarmEpoch !== "" && Number(alarmEpoch) * 1000 > Date.now()

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() { root.popupOpen = false }

  function profileLabel(p) {
    if (p === "power-saver") return strings.t("profile.power-saver")
    if (p === "performance") return strings.t("profile.performance")
    return strings.t("profile.balanced")
  }

  function profileGlyph(p) {
    if (p === "power-saver") return "󰌪"
    if (p === "performance") return "󱐋"
    return "󰗑"
  }

  function minutesLeft() {
    if (!alarmSet) return 0
    var left = Math.round((Number(alarmEpoch) - Date.now() / 1000) / 60)
    return left > 0 ? left : 0
  }

  function alarmClock() {
    var d = new Date(Number(alarmEpoch) * 1000)
    return d.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), "HH:mm")
  }

  function leftText() {
    var m = minutesLeft()
    if (m >= 60) {
      var h = Math.floor(m / 60)
      var rest = m % 60
      if (rest === 0) return strings.tn("wake.leftHours", h).arg(h)
      return strings.t("wake.leftHoursMinutes").arg(h).arg(rest)
    }
    return strings.tn("wake.left", m).arg(m)
  }

  function alarmText() {
    if (!alarmSet) return strings.t("wake.none")
    return strings.t("wake.at").arg(alarmClock()) + " · " + leftText()
  }

  function refreshProfile() {
    if (!profileProc.running) profileProc.running = true
  }

  function refreshAlarm() {
    if (!alarmProc.running) alarmProc.running = true
  }

  function refresh() {
    refreshProfile()
    refreshAlarm()
  }

  function setProfile(p) {
    if (p !== "power-saver" && p !== "balanced" && p !== "performance") return
    root.profile = p
    if (root.bar) root.bar.run("omarchy powerprofiles set ac " + p)
    profileSettle.restart()
  }

  function cycleProfile() {
    setProfile(root.profile === "power-saver" ? "balanced"
      : root.profile === "balanced" ? "performance" : "power-saver")
  }

  function unitMax() {
    return root.wakeInHours ? 168 : 10080
  }

  function unitLabel() {
    return root.wakeInHours ? strings.t("wake.unitHours") : strings.t("wake.unit")
  }

  // The field holds an amount in the selected unit; minutes stay canonical.
  function syncField() {
    var m = root.wakeMinutes
    minutesField.text = String(root.wakeInHours ? Math.max(1, Math.round(m / 60)) : m)
  }

  function setUnit(hours) {
    root.wakeInHours = hours === true
    root.message = ""
    root.alarmFailed = false
    syncField()
  }

  function presetLabel(minutes) {
    return (minutes >= 60 && minutes % 60 === 0)
      ? strings.t("wake.hoursShort").arg(minutes / 60)
      : strings.t("wake.minutesShort").arg(minutes)
  }

  function setPreset(minutes) {
    if (root.alarmBusy) return
    root.wakeMinutes = minutes
    root.message = ""
    root.alarmFailed = false
    syncField()
    root.applyAlarm(minutes, false)
  }

  function acceptAmount(value) {
    var n = Math.round(Number(value))
    if (!(n >= 1 && n <= root.unitMax())) {
      root.message = strings.t("wake.invalid").arg(root.unitMax()).arg(unitLabel())
      root.alarmFailed = true
      return -1
    }
    root.wakeMinutes = root.wakeInHours ? n * 60 : n
    root.message = ""
    root.alarmFailed = false
    return root.wakeMinutes
  }

  function setAlarm(value, thenSuspend) {
    if (root.alarmBusy) return
    var n = acceptAmount(value)
    if (n < 0) return
    if (thenSuspend === true) {
      // Refuse to suspend unless the RTC can actually wake the machine again.
      root.alarmBusy = true
      root.message = strings.t("wake.setting")
      wakeCheckProc.running = true
      return
    }
    applyAlarm(n, false)
  }

  function applyAlarm(n, thenSuspend) {
    root.suspendAfterSet = thenSuspend === true
    root.message = strings.t("wake.setting")
    root.alarmBusy = true
    setProc.command = ["pkexec", "/usr/local/bin/omarchy-wake-alarm", "set", String(n)]
    setProc.running = true
  }

  function cancelAlarm() {
    if (root.alarmBusy) return
    root.message = strings.t("wake.clearing")
    root.alarmBusy = true
    cancelProc.running = true
  }

  Component.onCompleted: refresh()

  Process {
    id: profileProc
    command: ["powerprofilesctl", "get"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var value = text.trim()
        if (value !== "") root.profile = value
      }
    }
  }

  Process {
    id: alarmProc
    command: ["cat", "/sys/class/rtc/rtc0/wakealarm"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var value = text.trim()
        root.alarmEpoch = (value === "" || value === "0") ? "" : value
      }
    }
  }

  Process {
    id: wakeCheckProc
    command: ["cat", "/sys/class/rtc/rtc0/device/power/wakeup"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (text.trim() !== "enabled") {
          root.alarmBusy = false
          root.message = strings.t("wake.noRtcWake")
          root.alarmFailed = true
          return
        }
        root.applyAlarm(root.wakeMinutes, true)
      }
    }
    onExited: function(code) {
      if (code !== 0) {
        root.alarmBusy = false
        root.message = strings.t("wake.noRtcWake")
        root.alarmFailed = true
      }
    }
  }

  Process {
    id: setProc
    command: ["pkexec", "/usr/local/bin/omarchy-wake-alarm", "set", "30"]
    stdout: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      root.alarmBusy = false
      if (code === 0) {
        root.message = ""
        root.alarmFailed = false
        root.refreshAlarm()
        if (root.suspendAfterSet) {
          root.suspendAfterSet = false
          root.message = strings.t("wake.suspending")
          suspendProc.running = true
        }
      } else {
        root.suspendAfterSet = false
        root.message = strings.t("wake.failed")
        root.alarmFailed = true
      }
    }
  }

  Process {
    id: suspendProc
    command: ["systemctl", "suspend"]
    onExited: function(code) {
      // Reaching here means the machine did not stay suspended.
      if (code !== 0) {
        root.message = strings.t("wake.suspendFailed")
        root.alarmFailed = true
      }
    }
  }

  Process {
    id: cancelProc
    command: ["pkexec", "/usr/local/bin/omarchy-wake-alarm", "cancel"]
    stdout: StdioCollector { waitForEnd: true }
    onExited: function(code) {
      root.alarmBusy = false
      if (code === 0) {
        root.message = strings.t("wake.cleared")
        root.alarmFailed = false
        root.alarmEpoch = ""
      } else {
        root.message = strings.t("wake.failed")
        root.alarmFailed = true
      }
      root.refreshAlarm()
    }
  }

  Timer {
    id: profileSettle
    interval: 600
    onTriggered: root.refreshProfile()
  }

  // pkexec waits for an agent when the polkit rule is missing; don't leave
  // the card stuck on "setting" forever.
  Timer {
    id: alarmTimeout
    interval: 20000
    running: root.alarmBusy
    onTriggered: {
      setProc.running = false
      cancelProc.running = false
      root.suspendAfterSet = false
      root.alarmBusy = false
      root.alarmFailed = true
      root.message = strings.t("wake.failed")
    }
  }

  // Only count down while the card is open.
  Timer {
    id: popupRefresh
    interval: 30000
    repeat: true
    running: root.popupOpen
    onTriggered: root.refresh()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.profileGlyph(root.profile)
    active: root.alarmSet
    tooltipText: strings.t("tooltip").arg(root.profileLabel(root.profile)).arg(root.alarmText())
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.cycleProfile()
      else root.popupOpen = !root.popupOpen
    }
  }

  // The profile can change outside the plugin (CLI, menu). Sync the glyph on
  // hover instead of running a timer on an idle bar.
  HoverHandler {
    onHoveredChanged: if (hovered) root.refreshProfile()
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    onOpenChanged: {
      if (!open) return
      root.message = ""
      root.alarmFailed = false
      root.syncField()
      root.refresh()
    }

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("profile")
        color: Qt.darker(Commons.Color.popups.text, 1.4)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Row {
        width: parent.width
        spacing: Style.space(6)

        Button {
          width: (parent.width - parent.spacing * 2) / 3
          text: strings.t("profile.power-saver")
          selected: root.profile === "power-saver"
          bordered: true
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(6)
          onClicked: root.setProfile("power-saver")
        }

        Button {
          width: (parent.width - parent.spacing * 2) / 3
          text: strings.t("profile.balanced")
          selected: root.profile === "balanced"
          bordered: true
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(6)
          onClicked: root.setProfile("balanced")
        }

        Button {
          width: (parent.width - parent.spacing * 2) / 3
          text: strings.t("profile.performance")
          selected: root.profile === "performance"
          bordered: true
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(6)
          onClicked: root.setProfile("performance")
        }
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("wake")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Row {
        width: parent.width
        spacing: Style.space(8)

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("wake.in")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        TextField {
          id: minutesField
          width: Style.space(52)
          text: String(root.wakeMinutes)
          validator: IntValidator { bottom: 1; top: root.unitMax() }
          inputMethodHints: Qt.ImhDigitsOnly
          horizontalAlignment: Qt.AlignHCenter
          onAccepted: root.setAlarm(minutesField.text)
        }

        Button {
          text: strings.t("wake.unit")
          selected: !root.wakeInHours
          bordered: true
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(4)
          onClicked: root.setUnit(false)
        }

        Button {
          text: strings.t("wake.unitHours")
          selected: root.wakeInHours
          bordered: true
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(4)
          onClicked: root.setUnit(true)
        }

        Button {
          text: strings.t("wake.set")
          bordered: true
          enabled: !root.alarmBusy
          onClicked: root.setAlarm(minutesField.text)
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: [30, 60, 240, 480]
          delegate: Button {
            required property int modelData
            width: (parent.width - parent.spacing * 3) / 4
            text: root.presetLabel(modelData)
            bordered: true
            fontSize: Style.font.bodySmall
            horizontalPadding: Style.space(6)
            enabled: !root.alarmBusy
            onClicked: root.setPreset(modelData)
          }
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.alarmText()
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
      }

      Button {
        width: parent.width
        text: strings.t("wake.setAndSleep")
        bordered: true
        enabled: !root.alarmBusy
        onClicked: root.setAlarm(minutesField.text, true)
      }

      Text {
        width: parent.width
        visible: root.message !== ""
        textFormat: Text.PlainText
        text: root.message
        color: root.alarmFailed ? Commons.Color.urgent : Qt.darker(Commons.Color.popups.text, 1.3)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
      }

      Button {
        visible: root.alarmSet
        text: strings.t("wake.cancel")
        bordered: true
        enabled: !root.alarmBusy
        onClicked: root.cancelAlarm()
      }
    }
  }
}
