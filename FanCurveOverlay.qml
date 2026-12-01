import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Fullscreen fan-curve editor built on Omarchy's native OverlayWindow.
// Uses a single plot MouseArea + Canvas so dragging never tears down delegates,
// keeps both temperature and speed monotonically non-decreasing (required by asusd),
// and labels every point (P1–P8) with its thermal role both on the chart and in
// the side inspector.
OverlayWindow {
    id: overlay

    property bool open: false
    property var bar: null
    property var strings: null

    property var profiles: ["Quiet", "Balanced", "Performance"]
    property string currentProfile: ""
    property string fanProfile: "Balanced"
    property string selectedFan: "cpu"
    property bool hasMidFan: false

    property bool fanCurveEnabled: false
    property bool cpuFanEnabled: false
    property bool gpuFanEnabled: false
    property bool midFanEnabled: false

    property var cpuFanPoints: []
    property var gpuFanPoints: []
    property var midFanPoints: []
    property var sensors: ({ cpuTemp: -1, gpuTemp: -1, fanCpu: -1, fanGpu: -1 })

    property bool fanBusy: false
    property bool profileReady: true
    property string fanError: ""
    property string fanStatus: ""

    signal closeRequested()
    signal selectProfileRequested(string profile)
    signal selectFanRequested(string fan)
    signal toggleMasterRequested()
    signal toggleFanRequested(string fan)
    signal commitCurveRequested(string profile, string fan, var points, bool preserveEnabled)
    signal applyPresetRequested(string presetId)
    signal resetProfileRequested()

    shown: open
    WlrLayershell.namespace: "omarchy-asus-fan-curve"

    readonly property color fg: bar ? bar.foreground : "#e8e8e8"
    readonly property color fgDim: Qt.rgba(fg.r, fg.g, fg.b, 0.65)
    readonly property color fgMuted: Qt.rgba(fg.r, fg.g, fg.b, 0.42)
    readonly property color surfaceBg: Commons.Color.popups.background
    readonly property color cardBg: Qt.rgba(fg.r, fg.g, fg.b, 0.045)
    readonly property color cardBorder: Qt.rgba(fg.r, fg.g, fg.b, 0.12)
    readonly property string fontFamily: bar && bar.fontFamily ? bar.fontFamily : "monospace"

    readonly property color fanAccent: selectedFan === "gpu" ? "#4488ff" : (selectedFan === "mid" ? "#cc9944" : "#44cc44")
    readonly property string fanName: selectedFan === "gpu" ? "GPU" : (selectedFan === "mid" ? "Mid" : "CPU")
    readonly property bool activeFanEnabled: selectedFan === "gpu" ? gpuFanEnabled : (selectedFan === "mid" ? midFanEnabled : cpuFanEnabled)
    readonly property int liveTemp: selectedFan === "gpu" ? sensors.gpuTemp : (selectedFan === "cpu" ? sensors.cpuTemp : -1)
    readonly property int liveRpm: selectedFan === "gpu" ? sensors.fanGpu : (selectedFan === "cpu" ? sensors.fanCpu : -1)
    readonly property bool isAppliedCurve: profileReady && fanProfile === currentProfile && activeFanEnabled && !draftDirty && dragIndex < 0

    readonly property var sourcePoints: selectedFan === "gpu" ? gpuFanPoints : (selectedFan === "mid" ? midFanPoints : cpuFanPoints)
    readonly property string activePresetId: profileReady ? Model.matchFanPreset(cpuFanPoints, gpuFanPoints, midFanPoints, hasMidFan) : ""

    property var draftPoints: []
    property var dragOriginPoints: []
    property bool draftDirty: false
    property var pendingNudge: null
    property string draftTargetKey: ""
    property int selectedIndex: 0
    property int hoverIndex: -1
    property int dragIndex: -1

    function tr(key, fallback) {
        return strings ? strings.t(key, fallback) : (fallback || key)
    }

    function clonePoints(pts) {
        var out = []
        var src = pts || []
        for (var i = 0; i < src.length; i++) {
            out.push({ temp: Math.round(src[i].temp), speed: Math.round(src[i].speed) })
        }
        return out
    }

    function flushPendingNudge() {
        nudgeCommitTimer.stop()
        if (!pendingNudge) return
        var item = pendingNudge
        pendingNudge = null
        draftDirty = false
        if (item.points && item.points.length > 0) {
            overlay.commitCurveRequested(item.profile, item.fan, item.points, item.enabled)
        }
    }

    function syncDraftFromSource(force) {
        var key = fanProfile + ":" + selectedFan
        if (!force && key === draftTargetKey && (dragIndex >= 0 || draftDirty)) return
        draftPoints = clonePoints(sourcePoints)
        draftTargetKey = key
        draftDirty = false
        if (draftPoints.length > 0 && selectedIndex >= draftPoints.length) selectedIndex = draftPoints.length - 1
        if (selectedIndex < 0) selectedIndex = 0
        chartCanvas.requestPaint()
    }

    function scheduleNudge(nextPoints) {
        draftPoints = nextPoints
        draftDirty = true
        pendingNudge = { profile: fanProfile, fan: selectedFan, points: clonePoints(nextPoints), enabled: activeFanEnabled }
        chartCanvas.requestPaint()
        nudgeCommitTimer.restart()
    }

    function nudgeSelected(dTemp, dSpeed) {
        if (!profileReady || dragIndex >= 0 || draftPoints.length === 0) return
        var idx = Model.clamp(selectedIndex, 0, draftPoints.length - 1)
        var cur = draftPoints[idx]
        scheduleNudge(Model.moveFanPoint(draftPoints, idx, cur.temp + dTemp, cur.speed + dSpeed))
    }

    function stepPoint(idx, dTemp, dSpeed) {
        if (!profileReady || dragIndex >= 0 || idx < 0 || idx >= draftPoints.length) return
        selectedIndex = idx
        var cur = draftPoints[idx]
        scheduleNudge(Model.moveFanPoint(draftPoints, idx, cur.temp + dTemp, cur.speed + dSpeed))
    }

    function pointTitle(index) {
        var meta = Model.fanPointMeta(index, draftPoints.length)
        return tr("fan.point." + meta.key + ".title", meta.title)
    }

    function pointDesc(index) {
        var meta = Model.fanPointMeta(index, draftPoints.length)
        return tr("fan.point." + meta.key + ".desc", meta.desc)
    }

    onSourcePointsChanged: syncDraftFromSource(false)
    onLiveTempChanged: if (open) chartCanvas.requestPaint()
    onActiveFanEnabledChanged: if (open) chartCanvas.requestPaint()
    onFanProfileChanged: {
        flushPendingNudge()
        dragIndex = -1
        hoverIndex = -1
        syncDraftFromSource(true)
    }
    onSelectedFanChanged: {
        flushPendingNudge()
        dragIndex = -1
        hoverIndex = -1
        syncDraftFromSource(true)
    }
    onOpenChanged: {
        dragIndex = -1
        hoverIndex = -1
        if (open) {
            syncDraftFromSource(true)
            Qt.callLater(function() {
                if (overlay.open) {
                    keyCatcher.forceActiveFocus()
                    chartCanvas.requestPaint()
                }
            })
        } else {
            flushPendingNudge()
        }
    }

    Timer {
        id: nudgeCommitTimer
        interval: 220
        repeat: false
        onTriggered: overlay.flushPendingNudge()
    }

    // Fullscreen themed backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(overlay.surfaceBg.r, overlay.surfaceBg.g, overlay.surfaceBg.b, 0.96)
    }

    Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: {
            overlay.flushPendingNudge()
            overlay.closeRequested()
        }
        Keys.onPressed: function(event) {
            var step = (event.modifiers & Qt.ShiftModifier) ? 5 : 1
            if (event.key === Qt.Key_Left) {
                overlay.nudgeSelected(-step, 0)
                event.accepted = true
            } else if (event.key === Qt.Key_Right) {
                overlay.nudgeSelected(step, 0)
                event.accepted = true
            } else if (event.key === Qt.Key_Up) {
                overlay.nudgeSelected(0, step)
                event.accepted = true
            } else if (event.key === Qt.Key_Down) {
                overlay.nudgeSelected(0, -step)
                event.accepted = true
            } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_8) {
                var idx = event.key - Qt.Key_1
                if (idx < overlay.draftPoints.length) {
                    overlay.selectedIndex = idx
                    chartCanvas.requestPaint()
                }
                event.accepted = true
            } else if (event.key === Qt.Key_Tab && overlay.draftPoints.length > 0) {
                overlay.selectedIndex = (overlay.selectedIndex + 1) % overlay.draftPoints.length
                chartCanvas.requestPaint()
                event.accepted = true
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Style.space(22)
            spacing: Style.space(12)

            // ===================================================== TOP TITLE ROW
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(12)

                // Title + active live readout
                ColumnLayout {
                    spacing: Style.space(2)
                    Text {
                        textFormat: Text.PlainText
                        text: overlay.tr("fan.editor.title", "Fan Curve Editor")
                        color: overlay.fg
                        font.family: overlay.fontFamily
                        font.pixelSize: Style.font.title + 2
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
                        visible: overlay.liveTemp >= 0 || overlay.liveRpm >= 0
                        readonly property int targetPct: overlay.isAppliedCurve ? Model.interpolateFanSpeed(overlay.draftPoints, overlay.liveTemp) : -1
                        text: {
                            var parts = []
                            if (overlay.liveTemp >= 0) parts.push(Model.fmtTemp(overlay.liveTemp))
                            if (overlay.liveRpm >= 0) parts.push(Model.fmtRpm(overlay.liveRpm))
                            var liveStr = parts.join(" · ")
                            return targetPct >= 0
                                ? overlay.tr("fan.editor.now", "Now: %1 · target %2%").arg(liveStr).arg(targetPct)
                                : liveStr
                        }
                        color: overlay.fgDim
                        font.family: overlay.fontFamily
                        font.pixelSize: Style.font.caption
                    }
                }

                Item { Layout.fillWidth: true }

                // Reset profile button
                Button {
                    text: overlay.tr("fan.editor.reset", "Reset profile")
                    tooltipText: overlay.tr("fan.editor.resetTip", "Restore firmware default curves for the selected profile.")
                    fontSize: Style.font.bodySmall
                    foreground: overlay.fg
                    fontFamily: overlay.fontFamily
                    horizontalPadding: Style.space(12)
                    verticalPadding: Style.space(6)
                    bordered: true
                    onClicked: { overlay.flushPendingNudge(); overlay.resetProfileRequested() }
                }

                // Close button
                Button {
                    text: overlay.tr("fan.editor.close", "Close") + " (Esc)"
                    fontSize: Style.font.bodySmall
                    foreground: overlay.fg
                    fontFamily: overlay.fontFamily
                    horizontalPadding: Style.space(12)
                    verticalPadding: Style.space(6)
                    bordered: true
                    onClicked: { overlay.flushPendingNudge(); overlay.closeRequested() }
                }
            }

            // ===================================================== CONTROLS ROW
            // Split from the title row so narrow or HiDPI-scaled screens (e.g.
            // 1280px logical width) never squeeze the profile/fan controls.
            Flow {
                Layout.fillWidth: true
                spacing: Style.space(12)

                // Profile switcher
                Row {
                    spacing: Style.space(6)
                    Text {
                        textFormat: Text.PlainText
                        text: overlay.tr("fan.editor.profile", "Profile") + ":"
                        color: overlay.fgDim
                        font.family: overlay.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Repeater {
                        model: overlay.profiles
                        Button {
                            required property var modelData
                            text: String(modelData) + (overlay.currentProfile === modelData ? " •" : "")
                            fontSize: Style.font.bodySmall
                            foreground: overlay.fg
                            fontFamily: overlay.fontFamily
                            horizontalPadding: Style.space(10)
                            verticalPadding: Style.space(5)
                            bordered: true
                            active: overlay.fanProfile === modelData
                            onClicked: { overlay.flushPendingNudge(); overlay.selectProfileRequested(String(modelData)) }
                        }
                    }
                }

                // Fan switcher (CPU / GPU / Mid)
                Row {
                    spacing: Style.space(6)
                    Text {
                        textFormat: Text.PlainText
                        text: overlay.tr("fan.editor.fan", "Fan") + ":"
                        color: overlay.fgDim
                        font.family: overlay.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Button {
                        text: "CPU" + (overlay.sensors.cpuTemp >= 0 ? " " + Model.fmtTemp(overlay.sensors.cpuTemp) : "")
                        fontSize: Style.font.bodySmall
                        foreground: overlay.selectedFan === "cpu" ? "#44cc44" : overlay.fg
                        fontFamily: overlay.fontFamily
                        horizontalPadding: Style.space(10)
                        verticalPadding: Style.space(5)
                        bordered: true
                        active: overlay.selectedFan === "cpu"
                        onClicked: { overlay.flushPendingNudge(); overlay.selectFanRequested("cpu") }
                    }
                    Button {
                        text: "GPU" + (overlay.sensors.gpuTemp >= 0 ? " " + Model.fmtTemp(overlay.sensors.gpuTemp) : "")
                        fontSize: Style.font.bodySmall
                        foreground: overlay.selectedFan === "gpu" ? "#4488ff" : overlay.fg
                        fontFamily: overlay.fontFamily
                        horizontalPadding: Style.space(10)
                        verticalPadding: Style.space(5)
                        bordered: true
                        active: overlay.selectedFan === "gpu"
                        onClicked: { overlay.flushPendingNudge(); overlay.selectFanRequested("gpu") }
                    }
                    Button {
                        visible: overlay.hasMidFan
                        text: "Mid"
                        fontSize: Style.font.bodySmall
                        foreground: overlay.selectedFan === "mid" ? "#cc9944" : overlay.fg
                        fontFamily: overlay.fontFamily
                        horizontalPadding: Style.space(10)
                        verticalPadding: Style.space(5)
                        bordered: true
                        active: overlay.selectedFan === "mid"
                        onClicked: { overlay.flushPendingNudge(); overlay.selectFanRequested("mid") }
                    }
                }

                // Per-fan custom curve toggle
                Button {
                    enabled: overlay.profileReady
                    text: overlay.tr("fan.editor.fanToggle", "%1 curve").arg(overlay.fanName) + ": "
                          + (overlay.activeFanEnabled ? overlay.tr("fan.editor.on", "ON") : overlay.tr("fan.editor.off", "OFF"))
                    fontSize: Style.font.bodySmall
                    foreground: overlay.activeFanEnabled ? overlay.fanAccent : overlay.fgDim
                    fontFamily: overlay.fontFamily
                    horizontalPadding: Style.space(10)
                    verticalPadding: Style.space(5)
                    bordered: true
                    active: overlay.activeFanEnabled
                    onClicked: { overlay.flushPendingNudge(); overlay.toggleFanRequested(overlay.selectedFan) }
                }
            }

            // ===================================================== PRESETS BAR
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(8)

                Text {
                    textFormat: Text.PlainText
                    text: overlay.tr("fan.presets.label", "Presets") + ":"
                    color: overlay.fgDim
                    font.family: overlay.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                }

                Repeater {
                    model: Model.FAN_CURVE_PRESETS
                    Button {
                        required property var modelData
                        readonly property bool isCurrent: overlay.activePresetId === modelData.id
                        enabled: overlay.profileReady
                        text: overlay.tr("fan.preset." + modelData.id + ".label", modelData.label)
                        tooltipText: overlay.tr("fan.preset." + modelData.id + ".desc", modelData.desc)
                        fontSize: Style.font.bodySmall
                        foreground: isCurrent ? overlay.fanAccent : overlay.fg
                        fontFamily: overlay.fontFamily
                        horizontalPadding: Style.space(12)
                        verticalPadding: Style.space(5)
                        bordered: true
                        active: isCurrent
                        onClicked: {
                            nudgeCommitTimer.stop()
                            overlay.pendingNudge = null
                            overlay.draftDirty = false
                            overlay.applyPresetRequested(modelData.id)
                        }
                    }
                }

                Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    visible: overlay.activePresetId !== ""
                    readonly property var activeDef: Model.fanPresetDef(overlay.activePresetId)
                    text: activeDef ? overlay.tr("fan.preset." + activeDef.id + ".desc", activeDef.desc) : ""
                    color: overlay.fgDim
                    font.family: overlay.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                }
            }

            // Optional banner when custom curve is currently OFF for this fan/profile
            Rectangle {
                visible: overlay.profileReady && !overlay.activeFanEnabled
                Layout.fillWidth: true
                implicitHeight: disabledRow.implicitHeight + Style.space(14)
                radius: Style.cornerRadius
                color: Qt.rgba(0.85, 0.62, 0.18, 0.14)
                border.width: 1
                border.color: Qt.rgba(0.85, 0.62, 0.18, 0.4)

                RowLayout {
                    id: disabledRow
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(14)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(12)

                    Text {
                        textFormat: Text.PlainText
                        Layout.fillWidth: true
                        text: overlay.tr("fan.editor.disabledBanner", "Custom curve is OFF for %1 (%2) — firmware default curve is currently active.")
                                .arg(overlay.fanName).arg(overlay.fanProfile)
                        color: "#e6b450"
                        font.family: overlay.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        wrapMode: Text.WordWrap
                    }

                    Button {
                        enabled: overlay.profileReady
                        text: overlay.tr("fan.editor.enableNow", "Enable curve")
                        fontSize: Style.font.bodySmall
                        foreground: "#44cc44"
                        fontFamily: overlay.fontFamily
                        horizontalPadding: Style.space(12)
                        verticalPadding: Style.space(5)
                        bordered: true
                        active: true
                        onClicked: {
                            overlay.flushPendingNudge()
                            overlay.toggleFanRequested(overlay.selectedFan)
                        }
                    }
                }
            }

            // Error banner if asusctl returned a D-Bus error
            Rectangle {
                visible: overlay.fanError !== ""
                Layout.fillWidth: true
                implicitHeight: errText.implicitHeight + Style.space(14)
                radius: Style.cornerRadius
                color: Qt.rgba(0.85, 0.25, 0.25, 0.16)
                border.width: 1
                border.color: Qt.rgba(0.85, 0.25, 0.25, 0.45)

                Text {
                    id: errText
                    textFormat: Text.PlainText
                    anchors.fill: parent
                    anchors.margins: Style.space(10)
                    text: overlay.fanError
                    color: "#ff6b6b"
                    font.family: overlay.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    wrapMode: Text.WordWrap
                }
            }

            // =================================================== MAIN WORKSPACE
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Style.space(16)

                // -------------------- LEFT: BIG INTERACTIVE CURVE CHART (~68%)
                Rectangle {
                    id: chartCard
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 7
                    radius: Style.cornerRadius
                    color: overlay.cardBg
                    border.width: 1
                    border.color: overlay.cardBorder
                    clip: true

                    // Plot geometry constants inside chartCanvas
                    readonly property real padLeft: 70
                    readonly property real padRight: 36
                    readonly property real padTop: 42
                    readonly property real padBottom: 56

                    function plotX(temp) {
                        var w = Math.max(1, chartCanvas.width - padLeft - padRight)
                        return padLeft + ((temp - Model.FAN_TEMP_MIN) / (Model.FAN_TEMP_MAX - Model.FAN_TEMP_MIN)) * w
                    }
                    function plotY(speed) {
                        var h = Math.max(1, chartCanvas.height - padTop - padBottom)
                        return padTop + (1 - speed / 100) * h
                    }
                    function xToTemp(px) {
                        var w = Math.max(1, chartCanvas.width - padLeft - padRight)
                        return Model.FAN_TEMP_MIN + ((px - padLeft) / w) * (Model.FAN_TEMP_MAX - Model.FAN_TEMP_MIN)
                    }
                    function yToSpeed(py) {
                        var h = Math.max(1, chartCanvas.height - padTop - padBottom)
                        return (1 - (py - padTop) / h) * 100
                    }

                    Canvas {
                        id: chartCanvas
                        anchors.fill: parent
                        renderStrategy: Canvas.Immediate

                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()

                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.reset()
                            var w = width, h = height
                            var pl = chartCard.padLeft
                            var pr = chartCard.padRight
                            var pt = chartCard.padTop
                            var pb = chartCard.padBottom
                            var pw = Math.max(1, w - pl - pr)
                            var ph = Math.max(1, h - pt - pb)
                            var pts = overlay.draftPoints || []
                            var fg = overlay.fg
                            var accent = overlay.fanAccent
                            var fontFam = overlay.fontFamily

                            // Helper for rgba
                            function rgba(c, a) {
                                return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"
                            }

                            // 1. Subtle thermal zone background bands along X-axis
                            var zones = [
                                { from: 20, to: 45, col: "rgba(68, 204, 136, 0.035)" },
                                { from: 45, to: 65, col: "rgba(68, 136, 255, 0.035)" },
                                { from: 65, to: 85, col: "rgba(230, 170, 60, 0.045)" },
                                { from: 85, to: 100, col: "rgba(235, 85, 85, 0.055)" }
                            ]
                            for (var zi = 0; zi < zones.length; zi++) {
                                var zx1 = chartCard.plotX(zones[zi].from)
                                var zx2 = chartCard.plotX(zones[zi].to)
                                ctx.fillStyle = zones[zi].col
                                ctx.fillRect(zx1, pt, zx2 - zx1, ph)
                            }

                            // 2. Grid lines & axis ticks
                            ctx.lineWidth = 1
                            ctx.font = "12px \"" + fontFam + "\""

                            // Horizontal grid (0%..100% step 10%)
                            for (var sp = 0; sp <= 100; sp += 10) {
                                var gy = Math.round(chartCard.plotY(sp)) + 0.5
                                var majorY = (sp % 20 === 0)
                                ctx.strokeStyle = rgba(fg, majorY ? 0.14 : 0.06)
                                ctx.beginPath()
                                ctx.moveTo(pl, gy)
                                ctx.lineTo(pl + pw, gy)
                                ctx.stroke()
                                if (majorY) {
                                    ctx.fillStyle = rgba(fg, 0.65)
                                    ctx.textAlign = "right"
                                    ctx.textBaseline = "middle"
                                    ctx.fillText(sp + "%", pl - 12, gy)
                                }
                            }

                            // Vertical grid (20°C..100°C step 10°C)
                            for (var tp = Model.FAN_TEMP_MIN; tp <= Model.FAN_TEMP_MAX; tp += 10) {
                                var gx = Math.round(chartCard.plotX(tp)) + 0.5
                                ctx.strokeStyle = rgba(fg, tp % 20 === 0 ? 0.14 : 0.07)
                                ctx.beginPath()
                                ctx.moveTo(gx, pt)
                                ctx.lineTo(gx, pt + ph)
                                ctx.stroke()

                                ctx.fillStyle = rgba(fg, 0.65)
                                ctx.textAlign = "center"
                                ctx.textBaseline = "top"
                                ctx.fillText(tp + "°C", gx, pt + ph + 10)
                            }

                            // Plot frame border
                            ctx.strokeStyle = rgba(fg, 0.22)
                            ctx.lineWidth = 1
                            ctx.strokeRect(pl + 0.5, pt + 0.5, pw, ph)

                            // Axis titles
                            ctx.fillStyle = rgba(fg, 0.55)
                            ctx.font = "bold 12px \"" + fontFam + "\""
                            ctx.textAlign = "center"
                            ctx.textBaseline = "bottom"
                            ctx.fillText(overlay.tr("fan.editor.axisTemp", "Temperature (°C)"), pl + pw / 2, h - 10)

                            ctx.save()
                            ctx.translate(18, pt + ph / 2)
                            ctx.rotate(-Math.PI / 2)
                            ctx.textAlign = "center"
                            ctx.textBaseline = "top"
                            ctx.fillText(overlay.tr("fan.editor.axisSpeed", "Fan speed (%)"), 0, 0)
                            ctx.restore()

                            if (pts.length === 0) {
                                ctx.fillStyle = rgba(fg, 0.5)
                                ctx.font = "14px \"" + fontFam + "\""
                                ctx.textAlign = "center"
                                ctx.textBaseline = "middle"
                                ctx.fillText(overlay.tr("fan.editor.noPoints", "Waiting for fan curve data from asusd…"), pl + pw / 2, pt + ph / 2)
                                return
                            }

                            // 3. Flat extrapolation extensions (below P1 and above P8, how EC behaves)
                            var firstX = chartCard.plotX(pts[0].temp)
                            var firstY = chartCard.plotY(pts[0].speed)
                            var lastX = chartCard.plotX(pts[pts.length - 1].temp)
                            var lastY = chartCard.plotY(pts[pts.length - 1].speed)

                            // 4. Translucent gradient fill under the curve
                            var grad = ctx.createLinearGradient(0, pt, 0, pt + ph)
                            grad.addColorStop(0, rgba(accent, overlay.activeFanEnabled ? 0.30 : 0.14))
                            grad.addColorStop(1, rgba(accent, 0.02))
                            ctx.fillStyle = grad
                            ctx.beginPath()
                            ctx.moveTo(pl, pt + ph)
                            ctx.lineTo(pl, firstY)
                            ctx.lineTo(firstX, firstY)
                            for (var fi = 1; fi < pts.length; fi++) {
                                ctx.lineTo(chartCard.plotX(pts[fi].temp), chartCard.plotY(pts[fi].speed))
                            }
                            ctx.lineTo(pl + pw, lastY)
                            ctx.lineTo(pl + pw, pt + ph)
                            ctx.closePath()
                            ctx.fill()

                            // Dashed flat holds outside [P1..P8]
                            ctx.save()
                            ctx.setLineDash([5, 5])
                            ctx.strokeStyle = rgba(accent, overlay.activeFanEnabled ? 0.55 : 0.3)
                            ctx.lineWidth = 2
                            ctx.beginPath()
                            if (firstX > pl) {
                                ctx.moveTo(pl, firstY)
                                ctx.lineTo(firstX, firstY)
                            }
                            if (lastX < pl + pw) {
                                ctx.moveTo(lastX, lastY)
                                ctx.lineTo(pl + pw, lastY)
                            }
                            ctx.stroke()
                            ctx.restore()

                            // 5. Main curve polyline
                            ctx.strokeStyle = overlay.activeFanEnabled ? accent : rgba(fg, 0.55)
                            ctx.lineWidth = 3
                            ctx.lineJoin = "round"
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            for (var ci = 0; ci < pts.length; ci++) {
                                var cx = chartCard.plotX(pts[ci].temp)
                                var cy = chartCard.plotY(pts[ci].speed)
                                if (ci === 0) ctx.moveTo(cx, cy)
                                else ctx.lineTo(cx, cy)
                            }
                            ctx.stroke()

                            // 6. Live temperature vertical indicator (+ operating point ring only when this curve is live)
                            if (overlay.liveTemp >= Model.FAN_TEMP_MIN && overlay.liveTemp <= Model.FAN_TEMP_MAX) {
                                var lx = chartCard.plotX(overlay.liveTemp)
                                ctx.save()
                                ctx.setLineDash([4, 4])
                                ctx.strokeStyle = "rgba(255, 200, 80, 0.55)"
                                ctx.lineWidth = 1.5
                                ctx.beginPath()
                                ctx.moveTo(lx, pt)
                                ctx.lineTo(lx, pt + ph)
                                ctx.stroke()
                                ctx.restore()

                                if (overlay.isAppliedCurve) {
                                    var lSpeed = Model.interpolateFanSpeed(pts, overlay.liveTemp)
                                    var ly = chartCard.plotY(lSpeed)
                                    ctx.beginPath()
                                    ctx.arc(lx, ly, 6, 0, Math.PI * 2)
                                    ctx.fillStyle = "rgba(255, 200, 80, 0.25)"
                                    ctx.fill()
                                    ctx.lineWidth = 2
                                    ctx.strokeStyle = "#ffc850"
                                    ctx.stroke()
                                }
                            }

                            // 7. Crosshair for active/dragged point
                            var focusIdx = overlay.dragIndex >= 0 ? overlay.dragIndex : (overlay.hoverIndex >= 0 ? overlay.hoverIndex : overlay.selectedIndex)
                            if (focusIdx >= 0 && focusIdx < pts.length) {
                                var fx = chartCard.plotX(pts[focusIdx].temp)
                                var fy = chartCard.plotY(pts[focusIdx].speed)
                                ctx.save()
                                ctx.setLineDash([3, 4])
                                ctx.strokeStyle = rgba(fg, 0.32)
                                ctx.lineWidth = 1
                                ctx.beginPath()
                                ctx.moveTo(fx, fy)
                                ctx.lineTo(fx, pt + ph)
                                ctx.moveTo(pl, fy)
                                ctx.lineTo(fx, fy)
                                ctx.stroke()
                                ctx.restore()
                            }

                            // 8. Control point handles + smart non-overlapping P1..P8 labels
                            var labelBoxes = []
                            for (var pi = 0; pi < pts.length; pi++) {
                                var px = chartCard.plotX(pts[pi].temp)
                                var py = chartCard.plotY(pts[pi].speed)
                                var isDrag = (pi === overlay.dragIndex)
                                var isSel = (pi === overlay.selectedIndex)
                                var isHover = (pi === overlay.hoverIndex)
                                var r = isDrag ? 11 : (isSel || isHover ? 9.5 : 8)

                                // Outer halo for active point
                                if (isDrag || isSel || isHover) {
                                    ctx.beginPath()
                                    ctx.arc(px, py, r + 6, 0, Math.PI * 2)
                                    ctx.fillStyle = rgba(accent, isDrag ? 0.30 : 0.18)
                                    ctx.fill()
                                }

                                // Point circle
                                ctx.beginPath()
                                ctx.arc(px, py, r, 0, Math.PI * 2)
                                ctx.fillStyle = (overlay.activeFanEnabled || isDrag || isSel) ? accent : rgba(fg, 0.7)
                                ctx.fill()
                                ctx.lineWidth = isSel || isDrag ? 2.5 : 1.5
                                ctx.strokeStyle = isSel || isDrag ? "#ffffff" : "rgba(0,0,0,0.45)"
                                ctx.stroke()

                                // Point number inside circle
                                ctx.fillStyle = "#0d1117"
                                ctx.font = "bold 10px \"" + fontFam + "\""
                                ctx.textAlign = "center"
                                ctx.textBaseline = "middle"
                                ctx.fillText(String(pi + 1), px, py + 0.5)

                                // Compact label chip for EVERY point showing role + values
                                var meta = Model.fanPointMeta(pi, pts.length)
                                var labelTitle = meta.code + " · " + overlay.pointTitle(pi)
                                var labelVal = pts[pi].temp + "°C / " + pts[pi].speed + "%"

                                ctx.font = (isSel || isDrag ? "bold " : "") + "11px \"" + fontFam + "\""
                                var tw1 = ctx.measureText(labelTitle).width
                                ctx.font = "10px \"" + fontFam + "\""
                                var tw2 = ctx.measureText(labelVal).width
                                var bw = Math.max(tw1, tw2) + 14
                                var bh = 32

                                // Alternate above/below and resolve collisions with previous boxes
                                var preferAbove = (pi % 2 === 0)
                                var bx = Math.max(pl + 4, Math.min(pl + pw - bw - 4, px - bw / 2))
                                var by = preferAbove ? (py - r - bh - 10) : (py + r + 10)
                                if (by < pt + 4) by = py + r + 10
                                if (by + bh > pt + ph - 4) by = py - r - bh - 10

                                // Push away from already-placed label chips if overlapping
                                for (var attempt = 0; attempt < 6; attempt++) {
                                    var collides = false
                                    for (var lb = 0; lb < labelBoxes.length; lb++) {
                                        var o = labelBoxes[lb]
                                        if (bx < o.x + o.w + 4 && bx + bw + 4 > o.x && by < o.y + o.h + 4 && by + bh + 4 > o.y) {
                                            collides = true
                                            // Shift vertically away from the colliding box
                                            if (by <= o.y) by = o.y - bh - 6
                                            else by = o.y + o.h + 6
                                            if (by < pt + 4) by = o.y + o.h + 6
                                            if (by + bh > pt + ph - 4) by = o.y - bh - 6
                                            break
                                        }
                                    }
                                    if (!collides) break
                                }
                                by = Math.max(pt + 4, Math.min(pt + ph - bh - 4, by))
                                labelBoxes.push({ x: bx, y: by, w: bw, h: bh })

                                // Leader line from point to label chip
                                ctx.strokeStyle = rgba(isSel || isDrag ? accent : fg, isSel || isDrag ? 0.65 : 0.22)
                                ctx.lineWidth = 1
                                ctx.beginPath()
                                ctx.moveTo(px, py + (by + bh / 2 < py ? -r : r))
                                ctx.lineTo(bx + bw / 2, by + (by + bh / 2 < py ? bh : 0))
                                ctx.stroke()

                                // Chip background
                                var chipR = 5
                                ctx.beginPath()
                                ctx.moveTo(bx + chipR, by)
                                ctx.lineTo(bx + bw - chipR, by)
                                ctx.quadraticCurveTo(bx + bw, by, bx + bw, by + chipR)
                                ctx.lineTo(bx + bw, by + bh - chipR)
                                ctx.quadraticCurveTo(bx + bw, by + bh, bx + bw - chipR, by + bh)
                                ctx.lineTo(bx + chipR, by + bh)
                                ctx.quadraticCurveTo(bx, by + bh, bx, by + bh - chipR)
                                ctx.lineTo(bx, by + chipR)
                                ctx.quadraticCurveTo(bx, by, bx + chipR, by)
                                ctx.closePath()
                                ctx.fillStyle = (isSel || isDrag)
                                    ? "rgba(" + Math.round(overlay.surfaceBg.r * 255) + "," + Math.round(overlay.surfaceBg.g * 255) + "," + Math.round(overlay.surfaceBg.b * 255) + ",0.96)"
                                    : "rgba(" + Math.round(overlay.surfaceBg.r * 255) + "," + Math.round(overlay.surfaceBg.g * 255) + "," + Math.round(overlay.surfaceBg.b * 255) + ",0.84)"
                                ctx.fill()
                                ctx.strokeStyle = (isSel || isDrag) ? accent : rgba(fg, isHover ? 0.4 : 0.16)
                                ctx.lineWidth = (isSel || isDrag) ? 1.5 : 1
                                ctx.stroke()

                                // Chip text
                                ctx.fillStyle = (isSel || isDrag) ? fg : rgba(fg, 0.85)
                                ctx.font = (isSel || isDrag ? "bold " : "") + "11px \"" + fontFam + "\""
                                ctx.textAlign = "center"
                                ctx.textBaseline = "top"
                                ctx.fillText(labelTitle, bx + bw / 2, by + 4)

                                ctx.fillStyle = (isSel || isDrag) ? accent : rgba(fg, 0.62)
                                ctx.font = "10px \"" + fontFam + "\""
                                ctx.fillText(labelVal, bx + bw / 2, by + 17)
                            }
                        }
                    }

                    // Single unified MouseArea over the entire plot:
                    // never destroys delegates during drag, always delivers onReleased!
                    MouseArea {
                        id: plotMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: overlay.dragIndex >= 0
                            ? Qt.ClosedHandCursor
                            : (overlay.hoverIndex >= 0 ? Qt.OpenHandCursor : Qt.CrossCursor)

                        function hitTestPoint(mx, my, maxDist) {
                            var pts = overlay.draftPoints || []
                            var best = -1
                            var bestD2 = maxDist * maxDist
                            for (var i = 0; i < pts.length; i++) {
                                var dx = chartCard.plotX(pts[i].temp) - mx
                                var dy = chartCard.plotY(pts[i].speed) - my
                                var d2 = dx * dx + dy * dy
                                if (d2 <= bestD2) {
                                    bestD2 = d2
                                    best = i
                                }
                            }
                            return best
                        }

                        onPressed: function(mouse) {
                            keyCatcher.forceActiveFocus()
                            if (!overlay.profileReady) return
                            var hit = hitTestPoint(mouse.x, mouse.y, 34)
                            if (hit < 0) hit = hitTestPoint(mouse.x, mouse.y, 56)
                            if (hit >= 0) {
                                overlay.flushPendingNudge()
                                overlay.selectedIndex = hit
                                overlay.dragIndex = hit
                                overlay.dragOriginPoints = overlay.clonePoints(overlay.draftPoints)
                                overlay.draftDirty = true
                                chartCanvas.requestPaint()
                            }
                        }

                        onPositionChanged: function(mouse) {
                            if (overlay.dragIndex >= 0) {
                                var temp = chartCard.xToTemp(mouse.x)
                                var speed = chartCard.yToSpeed(mouse.y)
                                // Compute from the drag-start snapshot so crossing a neighbour
                                // and pulling back restores the neighbour's original position.
                                overlay.draftPoints = Model.moveFanPoint(overlay.dragOriginPoints, overlay.dragIndex, temp, speed)
                                chartCanvas.requestPaint()
                            } else {
                                var h = hitTestPoint(mouse.x, mouse.y, 28)
                                if (h !== overlay.hoverIndex) {
                                    overlay.hoverIndex = h
                                    chartCanvas.requestPaint()
                                }
                            }
                        }

                        onReleased: {
                            if (overlay.dragIndex >= 0) {
                                var committed = overlay.clonePoints(overlay.draftPoints)
                                overlay.dragIndex = -1
                                overlay.dragOriginPoints = []
                                overlay.draftDirty = false
                                chartCanvas.requestPaint()
                                overlay.commitCurveRequested(overlay.fanProfile, overlay.selectedFan, committed, overlay.activeFanEnabled)
                            }
                        }

                        onCanceled: {
                            if (overlay.dragIndex >= 0) {
                                overlay.draftPoints = overlay.clonePoints(overlay.dragOriginPoints)
                                overlay.dragIndex = -1
                                overlay.dragOriginPoints = []
                                overlay.draftDirty = false
                                chartCanvas.requestPaint()
                            }
                        }

                        onExited: {
                            if (overlay.hoverIndex >= 0) {
                                overlay.hoverIndex = -1
                                chartCanvas.requestPaint()
                            }
                        }
                    }
                }

                // -------------------- RIGHT: POINT LEGEND & FINE-TUNING PANEL (~30%)
                Rectangle {
                    Layout.fillHeight: true
                    Layout.preferredWidth: Math.max(Style.space(300), Math.min(Style.space(410), overlay.width * 0.28))
                    Layout.minimumWidth: Style.space(280)
                    Layout.maximumWidth: Style.space(440)
                    radius: Style.cornerRadius
                    color: overlay.cardBg
                    border.width: 1
                    border.color: overlay.cardBorder

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Style.space(14)
                        spacing: Style.space(10)

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Style.space(2)
                            Text {
                                textFormat: Text.PlainText
                                text: overlay.tr("fan.editor.pointsTitle", "Control points")
                                color: overlay.fg
                                font.family: overlay.fontFamily
                                font.pixelSize: Style.font.subtitle
                                font.bold: true
                            }
                            Text {
                                textFormat: Text.PlainText
                                Layout.fillWidth: true
                                text: overlay.tr("fan.editor.pointsSubtitle", "Click or drag any point on the chart, or fine-tune values below.")
                                color: overlay.fgDim
                                font.family: overlay.fontFamily
                                font.pixelSize: Style.font.caption
                                wrapMode: Text.WordWrap
                            }
                        }

                        Flickable {
                            id: legendFlick
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentHeight: legendCol.implicitHeight
                            clip: true
                            flickableDirection: Flickable.VerticalFlick

                            Column {
                                id: legendCol
                                width: legendFlick.width
                                spacing: Style.space(6)

                                // Use integer count model so editing a point value never destroys/recreates rows!
                                Repeater {
                                    model: overlay.draftPoints.length
                                    Rectangle {
                                        id: ptRow
                                        required property int index
                                        readonly property var pt: index < overlay.draftPoints.length ? overlay.draftPoints[index] : ({ temp: 20, speed: 0 })
                                        readonly property var meta: Model.fanPointMeta(index, overlay.draftPoints.length)
                                        readonly property bool selected: overlay.selectedIndex === index
                                        readonly property bool hovered: overlay.hoverIndex === index

                                        width: legendCol.width
                                        height: rowContent.implicitHeight + Style.space(16)
                                        radius: Style.cornerRadius
                                        color: selected
                                            ? Qt.rgba(overlay.fanAccent.r, overlay.fanAccent.g, overlay.fanAccent.b, 0.14)
                                            : (hovered ? Qt.rgba(overlay.fg.r, overlay.fg.g, overlay.fg.b, 0.08) : Qt.rgba(overlay.fg.r, overlay.fg.g, overlay.fg.b, 0.035))
                                        border.width: selected ? 1.5 : 1
                                        border.color: selected ? overlay.fanAccent : overlay.cardBorder

                                        MouseArea {
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                overlay.selectedIndex = ptRow.index
                                                chartCanvas.requestPaint()
                                            }
                                            onEntered: {
                                                overlay.hoverIndex = ptRow.index
                                                chartCanvas.requestPaint()
                                            }
                                            onExited: {
                                                if (overlay.hoverIndex === ptRow.index) {
                                                    overlay.hoverIndex = -1
                                                    chartCanvas.requestPaint()
                                                }
                                            }
                                        }

                                        Column {
                                            id: rowContent
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.margins: Style.space(10)
                                            spacing: Style.space(5)

                                            RowLayout {
                                                width: parent.width
                                                spacing: Style.space(8)

                                                // P1..P8 pill
                                                Rectangle {
                                                    width: Style.space(28)
                                                    height: Style.space(20)
                                                    radius: Style.space(10)
                                                    color: ptRow.selected ? overlay.fanAccent : Qt.rgba(overlay.fg.r, overlay.fg.g, overlay.fg.b, 0.14)
                                                    Text {
                                                        textFormat: Text.PlainText
                                                        anchors.centerIn: parent
                                                        text: ptRow.meta.code
                                                        color: ptRow.selected ? "#0d1117" : overlay.fg
                                                        font.family: overlay.fontFamily
                                                        font.pixelSize: Style.font.caption
                                                        font.bold: true
                                                    }
                                                }

                                                // Point role name
                                                Text {
                                                    textFormat: Text.PlainText
                                                    Layout.fillWidth: true
                                                    text: overlay.pointTitle(ptRow.index)
                                                    color: overlay.fg
                                                    font.family: overlay.fontFamily
                                                    font.pixelSize: Style.font.bodySmall
                                                    font.bold: true
                                                    elide: Text.ElideRight
                                                }

                                                // Value readout
                                                Text {
                                                    textFormat: Text.PlainText
                                                    text: ptRow.pt.temp + "°C  ·  " + ptRow.pt.speed + "%"
                                                    color: ptRow.selected ? overlay.fanAccent : overlay.fgDim
                                                    font.family: overlay.fontFamily
                                                    font.pixelSize: Style.font.bodySmall
                                                    font.bold: ptRow.selected
                                                }
                                            }

                                            // Point role description ("за что отвечает точка")
                                            Text {
                                                textFormat: Text.PlainText
                                                width: parent.width
                                                text: overlay.pointDesc(ptRow.index)
                                                color: overlay.fgDim
                                                font.family: overlay.fontFamily
                                                font.pixelSize: Style.font.caption
                                                wrapMode: Text.WordWrap
                                            }

                                            // Fine-tuning steppers for the selected point
                                            RowLayout {
                                                visible: ptRow.selected
                                                enabled: overlay.profileReady
                                                opacity: overlay.profileReady ? 1 : 0.45
                                                width: parent.width
                                                spacing: Style.space(8)

                                                // Temp controls
                                                RowLayout {
                                                    spacing: Style.space(4)
                                                    Text {
                                                        textFormat: Text.PlainText
                                                        text: overlay.tr("fan.editor.tempLabel", "Temp")
                                                        color: overlay.fgDim
                                                        font.family: overlay.fontFamily
                                                        font.pixelSize: Style.font.caption
                                                    }
                                                    Button {
                                                        text: "−"
                                                        fontSize: Style.font.caption
                                                        foreground: overlay.fg
                                                        fontFamily: overlay.fontFamily
                                                        horizontalPadding: Style.space(8)
                                                        verticalPadding: Style.space(2)
                                                        bordered: true
                                                        onClicked: overlay.stepPoint(ptRow.index, -1, 0)
                                                    }
                                                    Text {
                                                        textFormat: Text.PlainText
                                                        text: ptRow.pt.temp + "°C"
                                                        color: overlay.fg
                                                        font.family: overlay.fontFamily
                                                        font.pixelSize: Style.font.caption
                                                        font.bold: true
                                                        Layout.minimumWidth: Style.space(34)
                                                        horizontalAlignment: Text.AlignHCenter
                                                    }
                                                    Button {
                                                        text: "+"
                                                        fontSize: Style.font.caption
                                                        foreground: overlay.fg
                                                        fontFamily: overlay.fontFamily
                                                        horizontalPadding: Style.space(8)
                                                        verticalPadding: Style.space(2)
                                                        bordered: true
                                                        onClicked: overlay.stepPoint(ptRow.index, 1, 0)
                                                    }
                                                }

                                                Item { Layout.fillWidth: true }

                                                // Speed controls
                                                RowLayout {
                                                    spacing: Style.space(4)
                                                    Text {
                                                        textFormat: Text.PlainText
                                                        text: overlay.tr("fan.editor.speedLabel", "Speed")
                                                        color: overlay.fgDim
                                                        font.family: overlay.fontFamily
                                                        font.pixelSize: Style.font.caption
                                                    }
                                                    Button {
                                                        text: "−"
                                                        fontSize: Style.font.caption
                                                        foreground: overlay.fg
                                                        fontFamily: overlay.fontFamily
                                                        horizontalPadding: Style.space(8)
                                                        verticalPadding: Style.space(2)
                                                        bordered: true
                                                        onClicked: overlay.stepPoint(ptRow.index, 0, -2)
                                                    }
                                                    Text {
                                                        textFormat: Text.PlainText
                                                        text: ptRow.pt.speed + "%"
                                                        color: overlay.fg
                                                        font.family: overlay.fontFamily
                                                        font.pixelSize: Style.font.caption
                                                        font.bold: true
                                                        Layout.minimumWidth: Style.space(34)
                                                        horizontalAlignment: Text.AlignHCenter
                                                    }
                                                    Button {
                                                        text: "+"
                                                        fontSize: Style.font.caption
                                                        foreground: overlay.fg
                                                        fontFamily: overlay.fontFamily
                                                        horizontalPadding: Style.space(8)
                                                        verticalPadding: Style.space(2)
                                                        bordered: true
                                                        onClicked: overlay.stepPoint(ptRow.index, 0, 2)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ==================================================== BOTTOM STATUS BAR
            RowLayout {
                Layout.fillWidth: true
                spacing: Style.space(12)

                Text {
                    textFormat: Text.PlainText
                    text: overlay.tr("fan.editor.shortcuts", "Drag points · Arrows ±1 · Shift+Arrows ±5 · Keys 1–8 select point · Esc close")
                    color: overlay.fgMuted
                    font.family: overlay.fontFamily
                    font.pixelSize: Style.font.caption
                }

                Item { Layout.fillWidth: true }

                Text {
                    textFormat: Text.PlainText
                    visible: overlay.fanBusy || overlay.fanStatus !== ""
                    text: overlay.fanBusy
                        ? overlay.tr("fan.editor.saving", "Applying curve…")
                        : overlay.fanStatus
                    color: overlay.fanBusy ? overlay.fgDim : overlay.fanAccent
                    font.family: overlay.fontFamily
                    font.pixelSize: Style.font.caption
                }
            }
        }
    }
}
