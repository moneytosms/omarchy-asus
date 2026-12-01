import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
    id: root
    moduleName: "io.github.moneytosms.asus"
    ipcTarget: "io.github.moneytosms.asus"
    manageIpc: false

    Commons.Translations {
        id: strings
        directory: Qt.resolvedUrl("i18n")
    }

    // Hosts like the Plugin Drawer set this to their own bar button so a
    // hidden/collapsed widget's panel still opens under the right icon
    // instead of the (invisible, off-bar) button this plugin owns itself.
    property var anchorItem: null

    // Compact fan-curve preview shown inside the bar popup. Clicking the graph
    // or the Edit button opens the fullscreen FanCurveOverlay where points can
    // be dragged smoothly with full labels and fine-tuning controls.
    component FanCurvePreview: Column {
        id: preview
        property var points: []
        property bool enabledState: false
        property int liveTemp: -1
        property color accent: "#44cc44"
        property color foreground: "white"
        property string fontFamily: "monospace"
        property string badgeText: ""
        property string editTip: "Open fullscreen fan curve editor."
        signal editRequested()

        width: parent ? parent.width : 0
        spacing: Style.space(4)

        Rectangle {
            width: parent.width
            height: Style.space(72)
            radius: Style.cornerRadius
            color: previewMouse.containsMouse
                ? Qt.rgba(preview.foreground.r, preview.foreground.g, preview.foreground.b, 0.08)
                : Qt.rgba(preview.foreground.r, preview.foreground.g, preview.foreground.b, 0.04)
            border.width: 1
            border.color: previewMouse.containsMouse
                ? Qt.rgba(preview.accent.r, preview.accent.g, preview.accent.b, 0.55)
                : Qt.rgba(preview.foreground.r, preview.foreground.g, preview.foreground.b, 0.08)

            Canvas {
                id: canvas
                anchors.fill: parent
                anchors.margins: Style.space(8)
                renderStrategy: Canvas.Immediate

                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.reset()
                    var pts = preview.points || []
                    var w = width, h = height
                    if (pts.length < 2 || w <= 0 || h <= 0) return

                    function px(t) { return (t - Model.FAN_TEMP_MIN) / (Model.FAN_TEMP_MAX - Model.FAN_TEMP_MIN) * w }
                    function py(s) { return h - (s / 100) * h }

                    var ac = preview.accent
                    var fg = preview.foreground
                    var active = preview.enabledState

                    // Subtle reference grid
                    ctx.strokeStyle = "rgba(" + Math.round(fg.r * 255) + "," + Math.round(fg.g * 255) + "," + Math.round(fg.b * 255) + ",0.08)"
                    ctx.lineWidth = 1
                    for (var s = 25; s <= 75; s += 25) {
                        var gy = Math.round(py(s)) + 0.5
                        ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(w, gy); ctx.stroke()
                    }

                    // Translucent fill under curve
                    ctx.fillStyle = "rgba(" + Math.round(ac.r * 255) + "," + Math.round(ac.g * 255) + "," + Math.round(ac.b * 255) + "," + (active ? "0.18)" : "0.08)")
                    ctx.beginPath()
                    ctx.moveTo(0, h)
                    ctx.lineTo(0, py(pts[0].speed))
                    for (var i = 0; i < pts.length; i++) ctx.lineTo(px(pts[i].temp), py(pts[i].speed))
                    ctx.lineTo(w, py(pts[pts.length - 1].speed))
                    ctx.lineTo(w, h)
                    ctx.closePath()
                    ctx.fill()

                    // Curve polyline
                    ctx.strokeStyle = active ? ac : Qt.rgba(fg.r, fg.g, fg.b, 0.5)
                    ctx.lineWidth = 2
                    ctx.lineJoin = "round"
                    ctx.beginPath()
                    for (var j = 0; j < pts.length; j++) {
                        if (j === 0) ctx.moveTo(px(pts[j].temp), py(pts[j].speed))
                        else ctx.lineTo(px(pts[j].temp), py(pts[j].speed))
                    }
                    ctx.stroke()

                    // Live temperature vertical marker
                    if (preview.liveTemp >= Model.FAN_TEMP_MIN && preview.liveTemp <= Model.FAN_TEMP_MAX) {
                        var lx = px(preview.liveTemp)
                        ctx.strokeStyle = "rgba(255, 200, 80, 0.65)"
                        ctx.lineWidth = 1
                        ctx.beginPath(); ctx.moveTo(lx, 0); ctx.lineTo(lx, h); ctx.stroke()
                    }

                    // Point dots
                    for (var k = 0; k < pts.length; k++) {
                        ctx.beginPath()
                        ctx.arc(px(pts[k].temp), py(pts[k].speed), 3, 0, Math.PI * 2)
                        ctx.fillStyle = active ? ac : Qt.rgba(fg.r, fg.g, fg.b, 0.55)
                        ctx.fill()
                    }
                }

                Connections {
                    target: preview
                    function onPointsChanged() { canvas.requestPaint() }
                    function onEnabledStateChanged() { canvas.requestPaint() }
                    function onLiveTempChanged() { canvas.requestPaint() }
                }
            }

            MouseArea {
                id: previewMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: preview.editRequested()
            }
            PanelToolTip {
                visible: previewMouse.containsMouse
                text: preview.editTip
            }

            Text {
                textFormat: Text.PlainText
                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.margins: Style.space(4)
                text: Model.FAN_TEMP_MIN + "–" + Model.FAN_TEMP_MAX + "°C"
                color: Qt.darker(preview.foreground, 1.6)
                font.family: preview.fontFamily
                font.pixelSize: 9
            }
            Text {
                textFormat: Text.PlainText
                anchors.bottom: parent.bottom; anchors.right: parent.right; anchors.margins: Style.space(4)
                text: preview.badgeText
                color: previewMouse.containsMouse ? preview.accent : Qt.darker(preview.foreground, 1.5)
                font.family: preview.fontFamily
                font.pixelSize: 9
                font.bold: previewMouse.containsMouse
            }
        }
    }

    // Compact readout tile used by the sensor strip: a caption, a big value,
    // and an optional second line. Kept dumb so the strip can reflow it into
    // however many columns the panel width allows.
    component SensorTile: Rectangle {
        id: tile
        property string caption: ""
        property string value: ""
        property string sub: ""
        property color valueColor: "white"
        property color foreground: "white"
        property string fontFamily: "monospace"
        property string tip: ""

        height: Style.space(46)
        radius: Style.cornerRadius
        color: Qt.rgba(tile.foreground.r, tile.foreground.g, tile.foreground.b, 0.05)

        MouseArea { id: tileHelp; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
        PanelToolTip { visible: tile.tip !== "" && tileHelp.containsMouse; text: tile.tip }

        Column {
            anchors.centerIn: parent
            spacing: Style.space(1)
            Text {
                text: tile.caption
                color: Qt.darker(tile.foreground, 1.7)
                font.family: tile.fontFamily; font.pixelSize: Style.font.caption; font.bold: true
                anchors.horizontalCenter: parent.horizontalCenter
            }
            Text {
                text: tile.value
                color: tile.valueColor
                font.family: tile.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true
                anchors.horizontalCenter: parent.horizontalCenter
            }
            Text {
                visible: tile.sub !== ""
                text: tile.sub
                color: Qt.darker(tile.foreground, 1.5)
                font.family: tile.fontFamily; font.pixelSize: Style.font.caption
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    property string currentProfile: ""
    property bool profileLoaded: false
    property bool infoLoaded: false
    property var profiles: ["Quiet", "Balanced", "Performance"]
    property int profileIndex: 1
    property var acProfile: ({ ac: "", battery: "" })
    property var supported: ({ hasAura: false, hasFanCurve: false, hasBattery: false, hasProfile: false, auraModes: [] })
    property bool fanCurveEnabled: false
    property int batteryLimit: 100
    property bool asusctlAvailable: false
    property bool cursorActive: false

    // Live sensors — refreshed on a faster tick than the asusctl state, since
    // temps and fan speeds are the numbers you actually watch move.
    property var sensors: ({ cpuTemp: -1, gpuTemp: -1, gpuPower: -1, gpuUtil: -1, gpuRuntime: "", fanCpu: -1, fanGpu: -1, batPct: -1, batStatus: "", batPower: -1 })
    readonly property bool hasNvidia: sensors.gpuRuntime !== ""
    readonly property bool nvidiaSleeping: sensors.gpuRuntime === "suspended"

    // Display — the built-in panel's current/available refresh rates, read
    // from Hyprland rather than asusctl (which has no display controls).
    property var monitor: null

    // Whether hyprmoncfg is installed, and whether its daemon is actively
    // managing displays. When it is, a runtime mode change has to be saved
    // back into the active profile or the daemon reverts it seconds later.
    property bool hyprmoncfgAvailable: false
    property bool hyprmoncfgManaged: false
    property string hyprmoncfgProfile: ""

    // ---- Tabs -----------------------------------------------------------
    property string tabKey: "main"
    readonly property var tabs: {
        var t = [{ key: "main", label: "Main" }]
        if (root.supported.hasAura || !root.infoLoaded) t.push({ key: "rgb", label: "RGB" })
        if (root.supported.hasSlash || !root.infoLoaded) t.push({ key: "slash", label: "Slash" })
        if (root.supported.hasFanCurve || !root.infoLoaded) t.push({ key: "fan", label: "Fan" })
        t.push({ key: "advanced", label: "Advanced" })
        return t
    }
    readonly property int tabIndex: { for (var i = 0; i < tabs.length; i++) if (tabs[i].key === tabKey) return i; return 0 }
    function selectTab(index) {
        if (tabs.length === 0) return
        var n = tabs.length, i = ((index % n) + n) % n
        tabKey = tabs[i].key
    }

    // RGB
    property string currentEffect: "static"
    property int colorR: 255
    property int colorG: 0
    property int colorB: 0
    property int color2R: 0
    property int color2G: 0
    property int color2B: 255
    property string currentSpeed: "med"
    property string currentDirection: "left"
    property bool ledAwake: true
    property bool ledBoot: true
    property bool ledSleep: true
    property string ledBrightness: "med"
    readonly property string colorHex: Model.rgbToHex(colorR, colorG, colorB)
    readonly property string color2Hex: Model.rgbToHex(color2R, color2G, color2B)
    readonly property color liveColor: Qt.rgba(colorR / 255, colorG / 255, colorB / 255, 1)
    readonly property color liveColor2: Qt.rgba(color2R / 255, color2G / 255, color2B / 255, 1)

    readonly property var auraSupportedEffects: Model.supportedEffects(root.supported.auraModes)
    readonly property var effectDef: { for (var i = 0; i < Model.effects.length; i++) { if (Model.effects[i].id === currentEffect) return Model.effects[i] }; return Model.effects[0] }
    readonly property bool needsColor: effectDef.params.indexOf("color") >= 0
    readonly property bool needsColor2: effectDef.params.indexOf("color2") >= 0
    readonly property bool needsSpeed: effectDef.params.indexOf("speed") >= 0
    readonly property bool needsDirection: effectDef.params.indexOf("direction") >= 0

    // Slash ledbar — the lid LED strip on Zephyrus (and some Strix) models.
    // The mode list comes from `asusctl slash list` and the live state from
    // `asusctl slash get`; slashModeIndex is an index into that same list,
    // which is why the two are never mixed with a hardcoded table (see Model.js).
    property var slashModes: []
    // `slash list` came back empty on a laptop that has a ledbar: asusctl is
    // older than 6.3.9 (the slash subcommands do not exist there).
    property bool slashListFailed: false
    property bool slashEnabled: false
    property int slashBrightness: 255
    property int slashInterval: 0
    property int slashModeIndex: -1
    readonly property string slashMode: slashModeIndex >= 0 && slashModeIndex < slashModes.length ? slashModes[slashModeIndex] : ""
    // Which mode the preview strip plays: whatever the pointer is over, so the
    // grid can be browsed by eye, falling back to the active one on the way out
    // rather than going blank.
    property string slashHoverMode: ""
    readonly property var slashPreviewDef: Model.slashModeDef(slashHoverMode || slashMode || "Static")
    // Loop position of the preview animation, advanced by the timer inside
    // the preview strip while that strip is on screen.
    property real slashPhase: 0

    // Fan curves
    property bool cpuFanEnabled: false
    property bool gpuFanEnabled: false
    property bool midFanEnabled: false
    property bool hasMidFan: false
    property var cpuFanPoints: []
    property var gpuFanPoints: []
    property var midFanPoints: []
    // Fullscreen fan curve editor state
    property bool fanEditorOpen: false
    property string fanEditorFan: "cpu"
    property bool fanProfileLoaded: false
    property string fanLoadError: ""
    property string fanWriteError: ""
    readonly property string fanError: fanLoadError || fanWriteError
    property string fanStatus: ""
    property var fanCmdQueue: []
    property int nextFanOpId: 1
    property int failedFanOpId: -1
    property int fanCurveRevision: 0
    property bool fanRefreshQueued: false
    readonly property string activeFanPreset: fanProfileLoaded ? Model.matchFanPreset(cpuFanPoints, gpuFanPoints, midFanPoints, hasMidFan) : ""
    // Which profile's curves the Fan tab is editing. asusctl stores one curve
    // set per power profile, so — like G-Helper — the editor targets a chosen
    // profile rather than silently always writing the active one.
    property string fanEditProfile: ""
    readonly property string fanProfile: fanEditProfile || currentProfile || "Balanced"
    onFanProfileChanged: {
        fanProfileLoaded = false
        fanLoadError = ""
        fanWriteError = ""
        fanStatus = ""
        cpuFanEnabled = false
        gpuFanEnabled = false
        midFanEnabled = false
        fanCurveEnabled = false
        cpuFanPoints = []
        gpuFanPoints = []
        midFanPoints = []
        fanCurveRevision = fanCurveRevision + 1
        if (asusctlAvailable && supported.hasFanCurve) refreshFanCurves()
    }

    // Armoury — armourySupported gates each Advanced control per-model, since
    // `asusctl armoury list` only reports attributes the running laptop
    // actually exposes (no dGPU / no panel overdrive on some models).
    property var armourySupported: ({ panelOverdrive: false, gpuMux: false, dgpuDisable: false, pptPl1: false, pptPl2: false, nvDynBoost: false, nvTempTarget: false })
    property var armouryDefaults: ({})
    property bool panelOverdrive: false
    property bool gpuMux: false // true = MUX on dGPU (Ultimate)
    property bool dgpuDisable: false
    // asusd (6.4+) queues GPU writes until reboot instead of applying them,
    // so `armoury list` keeps reporting the old value. -1 = nothing queued.
    property int queuedMux: -1
    property int queuedDgpu: -1
    // Eco picked while running Ultimate. The kernel refuses dgpu_disable while
    // the MUX is on the dGPU, so only the MUX is queued now; the marker file
    // survives the reboot and the dGPU-off write is queued on the next boot.
    property bool ecoPending: false
    readonly property string ecoMarker: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy-asus-eco-pending"
    // CPU boost: read straight from sysfs; writes go through the optional
    // root helper in boost/ (installed once with boost/install.sh).
    property var boost: ({ available: false, enabled: true, helper: false })
    property string boostError: ""
    property int pptPl1: 115
    property int pptPl1Min: 25
    property int pptPl1Max: 45
    property int pptPl2: 135
    property int pptPl2Min: 35
    property int pptPl2Max: 60
    property int nvDynBoost: 25
    property int nvDynBoostMin: 0
    property int nvDynBoostMax: 25
    property int nvTempTarget: 87
    property int nvTempTargetMin: 75
    property int nvTempTargetMax: 87

    // GPU mode is derived from the mux/dgpu pair rather than stored, so it
    // can never drift out of sync with what the firmware actually reports.
    // gpuMode is what the next boot will use (queued value wins);
    // activeGpuMode is what is running now.
    readonly property bool targetMux: queuedMux >= 0 ? queuedMux === 0 : gpuMux
    readonly property bool targetDgpu: queuedDgpu >= 0 ? queuedDgpu === 1 : dgpuDisable
    readonly property string gpuMode: ecoPending ? "eco" : Model.gpuModeId(targetMux, targetDgpu)
    readonly property string activeGpuMode: Model.gpuModeId(gpuMux, dgpuDisable)
    readonly property bool gpuRebootPending: gpuMode !== activeGpuMode
    readonly property bool hasGpuMode: armourySupported.gpuMux || armourySupported.dgpuDisable

    readonly property bool showBatteryLimit: setting("showBatteryLimit", true) === true
    readonly property int refreshInterval: Math.max(5, Math.min(60, Number(setting("refreshIntervalSec", 10)) || 10)) * 1000

    function refresh() {
        if (!asusctlAvailable) { checkAsusctl.running = true; return }
        if (!profileProc.running) profileProc.running = true
        if (!infoProc.running) infoProc.running = true
        if (supported.hasBattery && !batteryProc.running) batteryProc.running = true
        if (!ledProc.running) ledProc.running = true
        if (supported.hasSlash && !slashStateProc.running) slashStateProc.running = true
        if (!boostProc.running) boostProc.running = true
        if (!armouryProc.running) armouryProc.running = true
        if (!monitorProc.running) monitorProc.running = true
        if (hyprmoncfgAvailable && !hyprmoncfgProc.running) hyprmoncfgProc.running = true
        if (supported.hasFanCurve) refreshFanCurves()
    }

    function setBoost(on) { if (!boost.available || !boost.helper || boostActionProc.running) return; boostError = ""; boost = { available: true, enabled: on, helper: true }; boostActionProc.command = Model.boostCommand(on); boostActionProc.running = true }
    function setProfile(p) { if (!p || actionProc.running) return; actionProc.command = Model.profileCommand(p, UPower.onBattery); actionProc.running = true }
    function cycleProfile(d) { profileIndex = Model.selectProfileIndex(profileIndex, d, profiles); setProfile(profiles[profileIndex]) }

    function applyEffect() {
        if (!supported.hasAura) return
        var params = {}
        if (needsColor) params.color = colorHex
        if (needsColor2) params.color2 = color2Hex
        if (needsSpeed) params.speed = currentSpeed
        if (needsDirection) params.direction = currentDirection
        actionProc.command = Model.buildAuraCommand(currentEffect, params); actionProc.running = true
    }
    function selectEffect(id) { currentEffect = id; applyEffect() }
    function setPresetColor(hex) { var r = Model.hexToRgb(hex); colorR = r.r; colorG = r.g; colorB = r.b; applyEffect() }
    function setPresetColor2(hex) { var r = Model.hexToRgb(hex); color2R = r.r; color2G = r.g; color2B = r.b; applyEffect() }

    // power-tuf takes all three states in one call, so each toggle resends the
    // full triple — sending only the changed flag makes asusctl default the
    // omitted ones back to false.
    function applyLedPower() {
        actionProc.command = ["asusctl", "aura", "power-tuf",
                              "--awake", ledAwake ? "true" : "false", "--keyboard",
                              "--boot", ledBoot ? "true" : "false",
                              "--sleep", ledSleep ? "true" : "false"]
        actionProc.running = true
    }
    function setLedPower(on) { ledAwake = on; applyLedPower() }
    function setLedBoot(on) { ledBoot = on; applyLedPower() }
    function setLedSleep(on) { ledSleep = on; applyLedPower() }
    function setLedBrightness(level) { ledBrightness = level; actionProc.command = ["asusctl", "leds", "set", level]; actionProc.running = true }
    function setBatteryLimit(l) { if (!supported.hasBattery) return; var c = Math.max(20, Math.min(100, Math.round(l))); actionProc.command = ["asusctl", "battery", "limit", String(c)]; actionProc.running = true }

    // Slash ledbar. Every write goes through asusctl rather than the writable
    // D-Bus properties, matching the rest of the panel; the state read that
    // follows (see actionProc.onExited) is what moves the UI, so a rejected
    // call leaves the controls showing the hardware's real state.
    function setSlashMode(name) { if (!supported.hasSlash || !name) return; actionProc.command = Model.slashModeCommand(name); actionProc.running = true }
    function setSlashEnabled(on) { if (!supported.hasSlash) return; slashEnabled = on; actionProc.command = Model.slashEnableCommand(on); actionProc.running = true }
    function setSlashBrightness(v) { if (!supported.hasSlash) return; slashBrightness = Model.clamp(Math.round(v), 0, 255); actionProc.command = Model.slashBrightnessCommand(slashBrightness); actionProc.running = true }
    function setSlashInterval(v) { if (!supported.hasSlash) return; slashInterval = Model.clamp(Math.round(v), 0, 5); actionProc.command = Model.slashIntervalCommand(slashInterval); actionProc.running = true }

    // Fan curves — dedicated FIFO process queue with per-operation failure
    // gating and profile-scoped results so drags, presets, and toggles never
    // race, write to the wrong profile, or activate a half-written preset.
    function refreshFanCurves() {
        if (!asusctlAvailable || !supported.hasFanCurve) return
        if (fanActionProc.inFlight || fanCmdQueue.length > 0) return
        if (fanModProc.running) { fanRefreshQueued = true; return }
        fanRefreshQueued = false
        fanModProc.targetProfile = fanProfile
        fanModProc.readRevision = fanCurveRevision
        fanModProc.exited = false
        fanModProc.outDone = false
        fanModProc.errDone = false
        fanModProc.outBuf = ""
        fanModProc.errBuf = ""
        fanModProc.command = ["asusctl", "fan-curve", "--mod-profile", fanProfile]
        fanModProc.running = true
    }
    function openFanEditor(fan) {
        fanEditorFan = fan || "cpu"
        fanWriteError = ""
        fanStatus = ""
        root.close()
        fanEditorOpen = true
        refreshFanCurves()
    }
    function closeFanEditor() {
        fanEditorOpen = false
    }
    function allocFanOpId() {
        var id = nextFanOpId
        nextFanOpId = id + 1
        return id
    }
    function startFanEntry(entry) {
        fanActionProc.inFlight = true
        fanActionProc.entryProfile = entry.profile
        fanActionProc.entryOpId = entry.opId
        fanActionProc.statusText = entry.status
        fanActionProc.exited = false
        fanActionProc.outDone = false
        fanActionProc.errDone = false
        fanActionProc.outBuf = ""
        fanActionProc.errBuf = ""
        fanActionProc.command = entry.cmd
        fanActionProc.running = true
    }
    function runFanCommand(cmd, statusText, profile, opId) {
        if (!profileLoaded) return
        var targetProfile = profile || fanProfile
        var entry = {
            cmd: cmd,
            status: statusText || "",
            profile: targetProfile,
            opId: opId !== undefined ? opId : allocFanOpId()
        }
        if (targetProfile === fanProfile) fanCurveRevision = fanCurveRevision + 1
        if (fanActionProc.inFlight) {
            var q = fanCmdQueue.slice()
            q.push(entry)
            fanCmdQueue = q
            return
        }
        startFanEntry(entry)
    }
    function applyFanPreset(presetId) {
        if (!profileLoaded || !fanProfileLoaded) return
        var preset = Model.fanPresetDef(presetId)
        if (!preset) return
        var targetProfile = fanProfile
        var opId = allocFanOpId()
        var cpuPts = preset.cpu.map(function(p) { return { temp: p.temp, speed: p.speed } })
        var gpuPts = preset.gpu.map(function(p) { return { temp: p.temp, speed: p.speed } })
        cpuFanPoints = cpuPts
        gpuFanPoints = gpuPts
        var presetLabel = strings.t("fan.preset." + preset.id + ".label", preset.label)
        var msg = strings.t("fan.presets.applied", "Preset \"%1\" applied to %2 (CPU + GPU)").arg(presetLabel).arg(targetProfile)
        runFanCommand(["asusctl", "fan-curve", "--mod-profile", targetProfile, "--fan", "cpu", "--data", Model.serializeFanPoints(cpuPts)], "", targetProfile, opId)
        runFanCommand(["asusctl", "fan-curve", "--mod-profile", targetProfile, "--fan", "gpu", "--data", Model.serializeFanPoints(gpuPts)], "", targetProfile, opId)
        if (hasMidFan) {
            var midPts = preset.mid.map(function(p) { return { temp: p.temp, speed: p.speed } })
            midFanPoints = midPts
            runFanCommand(["asusctl", "fan-curve", "--mod-profile", targetProfile, "--fan", "mid", "--data", Model.serializeFanPoints(midPts)], "", targetProfile, opId)
        }
        // Shares opId with the curve writes above, so if any write fails this
        // enable step is skipped rather than activating a partial mix.
        runFanCommand(["asusctl", "fan-curve", "--mod-profile", targetProfile, "--enable-fan-curves", "true"], msg, targetProfile, opId)
    }
    function toggleFanCurves() {
        if (!supported.hasFanCurve || !profileLoaded || !fanProfileLoaded) return
        var n = !fanCurveEnabled
        runFanCommand(["asusctl", "fan-curve", "--mod-profile", fanProfile, "--enable-fan-curves", n ? "true" : "false"], "", fanProfile)
    }
    function toggleFan(fan) {
        if (!profileLoaded || !fanProfileLoaded) return
        if (fan === "mid" && !hasMidFan) return
        var cur = fan === "gpu" ? gpuFanEnabled : (fan === "mid" ? midFanEnabled : cpuFanEnabled)
        runFanCommand(["asusctl", "fan-curve", "--mod-profile", fanProfile, "--enable-fan-curve", !cur ? "true" : "false", "--fan", fan], "", fanProfile)
    }
    function toggleCpuFan() { toggleFan("cpu") }
    function toggleGpuFan() { toggleFan("gpu") }
    function toggleMidFan() { toggleFan("mid") }
    function resetFanCurves() {
        if (!profileLoaded) return
        var cmd = Model.resetFanCurvesCommand(fanProfile)
        if (!cmd) {
            fanWriteError = strings.t("fan.editor.resetUnsupported", "Cannot reset unknown profile \"%1\".").arg(fanProfile)
            fanStatus = ""
            return
        }
        runFanCommand(cmd, "", fanProfile)
    }
    function applyFanCurve(profile, fan, points, preserveEnabled) {
        if (!profileLoaded || !points || points.length === 0) return
        var targetProfile = profile || fanProfile
        // Only mutate local points if the edit targets the currently viewed profile.
        if (targetProfile === fanProfile) {
            if (!fanProfileLoaded) return
            if (fan === "cpu") cpuFanPoints = points
            else if (fan === "gpu") gpuFanPoints = points
            else if (fan === "mid") midFanPoints = points
        }
        var keepEnabled = preserveEnabled !== undefined
            ? !!preserveEnabled
            : (fan === "gpu" ? gpuFanEnabled : (fan === "mid" ? midFanEnabled : cpuFanEnabled))
        var label = fan === "gpu" ? "GPU" : (fan === "mid" ? "Mid" : "CPU")
        var msg = strings.t("fan.editor.saved", "Curve applied to %1 (%2)").arg(label).arg(targetProfile)
        var opId = allocFanOpId()
        // asusctl 6.x resets enabled=false whenever --data is written (even if
        // --enable-fan-curve true is passed in the same call), so re-enable in
        // a linked follow-up step whenever the curve was previously enabled.
        runFanCommand(["asusctl", "fan-curve", "--mod-profile", targetProfile, "--fan", fan, "--data", Model.serializeFanPoints(points)], keepEnabled ? "" : msg, targetProfile, opId)
        if (keepEnabled) {
            runFanCommand(["asusctl", "fan-curve", "--mod-profile", targetProfile, "--enable-fan-curve", "true", "--fan", fan], msg, targetProfile, opId)
        }
    }
    function selectFanProfile(p) { if (!p || p === fanProfile) return; fanEditProfile = p }

    // asusctl 6.4 stores a written value for the PPT/NVIDIA tuning attributes
    // but only ever applies it once profile tuning is enabled ("PPT config
    // updated and will be applied when tuning is enabled") — silently
    // otherwise. Tuning is enabled here only if `asusctl profile tuning`
    // reports it off, so a slider drag does not rewrite it on every move.
    readonly property var tuningGatedAttrs: ["ppt_pl1_spl", "ppt_pl2_sppt", "ppt_pl3_fppt", "nv_dynamic_boost", "nv_temp_target", "nv_tgp"]
    function setArmouryAttr(a, v) {
        actionProc.command = root.tuningGatedAttrs.indexOf(a) >= 0
            ? ["sh", "-c", "(asusctl profile tuning | grep -q true || asusctl profile tuning true) && asusctl armoury set \"$1\" \"$2\"", "sh", a, String(v)]
            : ["asusctl", "armoury", "set", a, String(v)]
        actionProc.running = true
    }
    function togglePanelOverdrive() { panelOverdrive = !panelOverdrive; setArmouryAttr("panel_overdrive", panelOverdrive ? 1 : 0) }
    function setPptPl1(v) { pptPl1 = Math.round(v); setArmouryAttr("ppt_pl1_spl", pptPl1) }
    function setPptPl2(v) { pptPl2 = Math.round(v); setArmouryAttr("ppt_pl2_sppt", pptPl2) }
    function setNvDynBoost(v) { nvDynBoost = Math.round(v); setArmouryAttr("nv_dynamic_boost", nvDynBoost) }
    function setNvTempTarget(v) { nvTempTarget = Math.round(v); setArmouryAttr("nv_temp_target", nvTempTarget) }
    // Firmware ships a sane default per attribute; `asusctl armoury list`
    // reports it, so "Defaults" is just replaying those values.
    function restorePowerDefaults() {
        var d = root.armouryDefaults
        if (d.ppt_pl1_spl !== undefined) setPptPl1(d.ppt_pl1_spl)
        if (d.ppt_pl2_sppt !== undefined) setPptPl2(d.ppt_pl2_sppt)
        if (d.nv_dynamic_boost !== undefined) setNvDynBoost(d.nv_dynamic_boost)
        if (d.nv_temp_target !== undefined) setNvTempTarget(d.nv_temp_target)
    }

    // GPU mode — Eco/Standard/Ultimate collapse to the mux + dgpu_disable
    // pair. Only the attribute that actually changes is written, so an Eco
    // switch on a mux-less laptop is still a single valid call.
    function setGpuMode(id) {
        var def = Model.gpuModeDef(id)
        setEcoPending(gpuMux && id === "eco")
        if (armourySupported.gpuMux && (def.mux === 0) !== targetMux) {
            queuedMux = def.mux
            setArmouryAttr("gpu_mux_mode", def.mux)
            return
        }
        if (ecoPending) return
        if (armourySupported.dgpuDisable && (def.dgpuDisable === 1) !== targetDgpu) {
            queuedDgpu = def.dgpuDisable
            setArmouryAttr("dgpu_disable", def.dgpuDisable)
        }
    }

    function setEcoPending(on) {
        if (on === ecoPending) return
        ecoPending = on
        ecoMarkerProc.command = ["sh", "-c", on ? 'mkdir -p "$(dirname "$1")" && touch "$1"' : 'rm -f "$1"', "sh", ecoMarker]
        ecoMarkerProc.running = true
    }

    // Applying a refresh rate is two steps where hyprmoncfg is managing
    // displays: change it live, then persist it into the daemon's active
    // profile. Without that second step hyprmoncfgd re-applies its saved
    // profile a few seconds later and the change silently reverts. On a
    // machine without the daemon the first step alone is the whole job.
    function setRefreshRate(hz) {
        if (!monitor || displayProc.running || hyprmoncfgSaveProc.running) return
        displayProc.command = Model.monitorCommand(monitor, hz)
        displayProc.running = true
    }

    visible: asusctlAvailable
    implicitWidth: asusctlAvailable ? button.implicitWidth : 0
    implicitHeight: asusctlAvailable ? button.implicitHeight : 0

    BarIconButton {
        id: button; anchors.fill: parent; bar: root.bar
        text: Model.profileIcon(currentProfile); slotSize: Style.bar.iconSlot
        // Tooltip doubles as the at-a-glance sensor readout, so the common
        // "how hot is it right now" question needs no click at all.
        tooltipText: {
            var t = "ASUS — " + Model.profileLabel(root.currentProfile)
            if (root.sensors.cpuTemp >= 0) t += "\nCPU  " + Model.fmtTemp(root.sensors.cpuTemp) + "   " + Model.fmtRpm(root.sensors.fanCpu)
            if (root.nvidiaSleeping) t += "\nGPU  Sleeping"
            else if (root.sensors.gpuTemp >= 0) t += "\nGPU  " + Model.fmtTemp(root.sensors.gpuTemp) + "   " + Model.fmtRpm(root.sensors.fanGpu)
            return t
        }
        onPressed: function(b) { root.toggle() }
        // Scroll cycles profiles without opening the panel — the fastest path
        // to Silent/Turbo, and what `cycleProfile` was written for.
        onWheelMoved: function(delta) { root.cycleProfile(delta > 0 ? 1 : -1) }
    }

    KeyboardPanel {
        id: panel; anchorItem: root.anchorItem || button; owner: root; bar: root.bar
        open: root.opened && root.asusctlAvailable; focusTarget: keyCatcher
        // The Flickable inside is inset by `flickMargin` on every side, so the
        // panel has to be asked for that much extra in both axes — sizing it
        // to the raw content height clipped the final row of whichever tab was
        // showing (the last slider on Advanced, the overdrive toggle on Main).
        readonly property real flickMargin: Style.space(12)
        contentWidth: panel.fittedContentWidth(Style.space(360) + flickMargin * 2)
        contentHeight: panel.fittedContentHeight(scrollCol.implicitHeight + flickMargin * 2)

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.margins: panel.flickMargin
            contentHeight: scrollCol.implicitHeight
            clip: true
            flickableDirection: Flickable.VerticalFlick

            Column {
                id: scrollCol
                width: parent.width
                spacing: Style.space(12)

                // TABS — no hero header; the bar icon + active tab already
                // identify the panel, so the title/profile line is dropped
                // to give tab content more room before it needs to scroll.
                Row {
                    id: tabRow
                    width: parent.width
                    spacing: Style.space(4)
                    readonly property real cellWidth: root.tabs.length > 0 ? (width - spacing * (root.tabs.length - 1)) / root.tabs.length : 0
                    Repeater {
                        model: root.tabs
                        Button {
                            required property var modelData
                            required property int index
                            width: tabRow.cellWidth
                            text: modelData.label
                            fontSize: Style.font.bodySmall
                            foreground: root.bar.foreground
                            fontFamily: root.bar.fontFamily
                            horizontalPadding: Style.spacing.controlPaddingX
                            verticalPadding: Style.spacing.controlPaddingY
                            bordered: true
                            active: root.tabIndex === index
                            onClicked: root.selectTab(index)
                        }
                    }
                }

                PanelSeparator { foreground: root.bar.foreground }

                // Tab bodies are plain always-built Columns toggled by `visible`
                // rather than Loader/Component — Quickshell's incubator can take
                // multiple frames to finish building a freshly-activated Loader's
                // Component, which showed up as tab content intermittently
                // rendering blank/short right after opening. Building everything
                // up front as part of the panel's normal synchronous construction
                // avoids that race entirely.

                // ============================================================ MAIN TAB
                Column { visible: root.tabKey === "main"; width: parent.width; spacing: Style.space(12)

                    // LIVE SENSORS — G-Helper's home screen leads with temps
                    // and fan speeds, so this sits above the controls. Tiles
                    // for hardware that reports nothing stay hidden rather
                    // than showing a dash forever.
                    Grid {
                        id: sensorGrid
                        width: parent.width
                        columns: 2
                        spacing: Style.space(6)
                        readonly property real cw: (width - spacing) / 2

                        SensorTile {
                            width: sensorGrid.cw
                            caption: "CPU"
                            tip: "Package temperature and the CPU fan's current speed.\nSustained load on this laptop settles around 80–95 °C."
                            value: Model.fmtTemp(root.sensors.cpuTemp)
                            sub: Model.fmtRpm(root.sensors.fanCpu)
                            valueColor: Model.tempColor(root.sensors.cpuTemp)
                            foreground: root.bar.foreground; fontFamily: root.bar.fontFamily
                        }
                        SensorTile {
                            visible: root.hasNvidia
                            width: sensorGrid.cw
                            caption: "GPU"
                            tip: "Discrete GPU runtime state, temperature, fan speed, and utilisation.\nSleeping is detected through PCI sysfs without waking the dGPU."
                            value: root.nvidiaSleeping ? "Sleeping" : Model.fmtTemp(root.sensors.gpuTemp)
                            sub: root.nvidiaSleeping ? "dGPU runtime suspended" : Model.fmtRpm(root.sensors.fanGpu) + (root.sensors.gpuUtil >= 0 ? "   " + root.sensors.gpuUtil + "%" : "")
                            valueColor: Model.tempColor(root.sensors.gpuTemp)
                            foreground: root.bar.foreground; fontFamily: root.bar.fontFamily
                        }
                        SensorTile {
                            visible: root.sensors.batPct >= 0
                            width: sensorGrid.cw
                            caption: "BATTERY"
                            tip: "Charge level, whether it is charging, and the current\nflow in watts — draw when discharging, fill rate when charging."
                            value: root.sensors.batPct + "%"
                            sub: root.sensors.batStatus + (root.sensors.batPower > 0 ? "   " + Model.fmtWatts(root.sensors.batPower) : "")
                            valueColor: root.sensors.batPct <= 15 && root.sensors.batStatus !== "Charging" ? "#ff4444" : root.bar.foreground
                            foreground: root.bar.foreground; fontFamily: root.bar.fontFamily
                        }
                        SensorTile {
                            visible: root.hasNvidia && root.sensors.gpuPower >= 0
                            width: sensorGrid.cw
                            caption: "GPU POWER"
                            tip: "Watts the discrete GPU is currently drawing, and the\ndynamic boost ceiling set on the Advanced tab."
                            value: root.sensors.gpuPower + " W"
                            sub: "boost " + root.nvDynBoost + "W"
                            valueColor: root.bar.foreground
                            foreground: root.bar.foreground; fontFamily: root.bar.fontFamily
                        }
                    }

                    Column { width: parent.width; spacing: Style.space(8)
                        PanelSeparator { foreground: root.bar.foreground }
                        PanelSectionHeader { text: "PERFORMANCE MODE"; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily }
                        Row { id: pRow; width: parent.width; spacing: Style.space(4); readonly property real cw: root.profiles.length > 0 ? (width - spacing * (root.profiles.length - 1)) / root.profiles.length : 0
                            Repeater { model: root.profiles
                                Button { required property var modelData; required property int index; width: pRow.cw; iconText: Model.profileIcon(String(modelData)); iconSize: Style.font.title; text: String(modelData); tooltipText: Model.profileDescription(String(modelData)); fontSize: Style.font.bodySmall; foreground: root.currentProfile === modelData ? Model.profileColor(String(modelData)) : root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.currentProfile === modelData; hasCursor: root.cursorActive && root.profileIndex === index; onClicked: root.setProfile(modelData); onHovered: function(h) { if (h) { root.cursorActive = true; root.profileIndex = index } } }
                            }
                        }
                    }

                    // GPU MODE — Eco / Standard / Ultimate, mirroring G-Helper.
                    Column { visible: root.hasGpuMode; width: parent.width; spacing: Style.space(8)
                        PanelSeparator { foreground: root.bar.foreground }
                        PanelSectionHeader { text: "GPU MODE"; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily }
                        Row { id: gRow; width: parent.width; spacing: Style.space(4); readonly property real cw: (width - spacing * 2) / 3
                            Repeater { model: Model.gpuModes
                                Button {
                                    required property var modelData
                                    width: gRow.cw
                                    // Ultimate needs the mux; hiding it outright would
                                    // shuffle the row, so it is disabled instead.
                                    enabled: modelData.id !== "ultimate" ? root.armourySupported.dgpuDisable || root.armourySupported.gpuMux : root.armourySupported.gpuMux
                                    opacity: enabled ? 1 : 0.4
                                    iconText: modelData.icon; iconSize: Style.font.title
                                    text: modelData.name
                                    tooltipText: enabled ? modelData.tip : modelData.tip + "\n\nNot available: this laptop has no MUX switch."
                                    fontSize: Style.font.bodySmall
                                    foreground: root.bar.foreground; fontFamily: root.bar.fontFamily
                                    horizontalPadding: Style.spacing.controlPaddingX
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.gpuMode === modelData.id
                                    onClicked: root.setGpuMode(modelData.id)
                                }
                            }
                        }
                        Text { width: parent.width; text: Model.gpuModeDef(root.gpuMode).desc; wrapMode: Text.WordWrap; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption }
                        Text { visible: root.gpuRebootPending; width: parent.width; text: "\u{F0709}  Restart" + (root.ecoPending && root.gpuMux ? " twice" : "") + " to switch to " + Model.gpuModeDef(root.gpuMode).name + " (running " + Model.gpuModeDef(root.activeGpuMode).name + ")"; wrapMode: Text.WordWrap; color: "#cc9944"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                    }

                    // SCREEN — refresh rate comes from Hyprland, overdrive from
                    // asusctl; G-Helper pairs them in one control for the same
                    // reason (high refresh without OD looks smeary).
                    Column { visible: root.monitor !== null && root.monitor.rates.length > 1; width: parent.width; spacing: Style.space(8)
                        PanelSeparator { foreground: root.bar.foreground }
                        PanelSectionHeader { text: "SCREEN — " + (root.monitor ? root.monitor.name : "") + (root.hyprmoncfgManaged ? "  ·  " + root.hyprmoncfgProfile : ""); foreground: root.bar.foreground; fontFamily: root.bar.fontFamily }
                        Row { id: hzRow; width: parent.width; spacing: Style.space(4); readonly property int n: root.monitor ? root.monitor.rates.length : 1; readonly property real cw: (width - spacing * (n - 1)) / Math.max(1, n)
                            Repeater { model: root.monitor ? root.monitor.rates : []
                                Button { required property var modelData; width: hzRow.cw; text: modelData + " Hz"; tooltipText: "Run " + (root.monitor ? root.monitor.name : "the panel") + " at " + modelData + " Hz.\n" + (modelData >= 90 ? "Smoother motion, noticeably more battery drain." : "Lower power draw, longer battery life.") + (root.hyprmoncfgManaged ? "\n\nSaved into the hyprmoncfg profile \"" + root.hyprmoncfgProfile + "\", so it sticks." : "\n\nApplied until the Hyprland config is reloaded."); fontSize: Style.font.bodySmall; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.monitor && root.monitor.rate === modelData; onClicked: root.setRefreshRate(modelData) }
                            }
                        }
                        Toggle {
                            id: odToggle
                            visible: root.armourySupported.panelOverdrive
                            width: parent.width
                            label: "Panel Overdrive"
                            description: "Faster pixel response at high refresh"
                            checked: root.panelOverdrive
                            foreground: root.bar.foreground; accent: Color.accent; fontFamily: root.bar.fontFamily
                            onClicked: root.togglePanelOverdrive()
                            // Toggle reports hover as a signal rather than a
                            // property, so the tooltip tracks it via a flag.
                            property bool tipHovered: false
                            onHovered: function(h) { odToggle.tipHovered = h }
                            PanelToolTip { visible: odToggle.tipHovered; text: Model.armouryTips.panel_overdrive }
                        }
                    }

                    Column { visible: root.supported.hasBattery && root.showBatteryLimit; width: parent.width; spacing: Style.space(8)
                        PanelSeparator { foreground: root.bar.foreground }
                        PanelSectionHeader { text: "BATTERY CHARGE LIMIT"; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily }
                        Row { width: parent.width; spacing: Style.space(4)
                            PanelSlider { width: parent.width - Style.space(44) - Style.space(4); bar: root.bar; minimum: 20; maximum: 100; step: 5; integer: true; value: root.batteryLimit; tickCount: 9; onReleased: function(v) { root.setBatteryLimit(Math.round(v)) } }
                            Text { text: root.batteryLimit + "%"; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.body; font.bold: true; width: Style.space(44); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row { width: parent.width; spacing: Style.space(4)
                            Repeater { model: [20, 40, 60, 80, 100]
                                Button { required property var modelData; width: (parent.width - Style.space(4) * 4) / 5; text: modelData + "%"; tooltipText: modelData === 100 ? "Charge to full.\nConvenient, but hardest on long-term battery health." : "Stop charging at " + modelData + "%.\nLower limits slow battery wear; 60–80% suits a mostly plugged-in laptop."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.batteryLimit === modelData; onClicked: root.setBatteryLimit(modelData) }
                            }
                        }
                    }
                }

                // ============================================================= RGB TAB
                Column { visible: root.tabKey === "rgb"; width: parent.width; spacing: Style.space(8)

                    // Header with LED toggle
                    Row { width: parent.width
                        Text { text: "KEYBOARD RGB"; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; anchors.verticalCenter: parent.verticalCenter; width: parent.width - ledSw.width - Style.space(8) }
                        Row { id: ledSw; spacing: Style.space(4); anchors.verticalCenter: parent.verticalCenter
                            Rectangle { width: Style.space(14); height: Style.space(14); radius: Style.space(7); color: root.ledAwake ? "#44cc44" : "#cc4444"; anchors.verticalCenter: parent.verticalCenter
                                SequentialAnimation on opacity { running: root.ledAwake; loops: Animation.Infinite; NumberAnimation { from: 1; to: 0.5; duration: 800 } NumberAnimation { from: 0.5; to: 1; duration: 800 } }
                            }
                            Text { text: root.ledAwake ? "ON" : "OFF"; color: root.ledAwake ? "#44cc44" : "#cc4444"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                            MouseArea { id: ledPowerMouse; width: Style.space(40); height: Style.space(20); anchors.verticalCenter: parent.verticalCenter; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setLedPower(!root.ledAwake)
                                PanelToolTip { visible: ledPowerMouse.containsMouse; text: root.ledAwake ? "Keyboard lighting is on. Click to turn it off." : "Keyboard lighting is off. Click to turn it on." }
                            }
                        }
                    }
                    // Effect grid — only modes this laptop's asusctl actually reports supporting.
                    Grid { width: parent.width; columns: 3; spacing: Style.space(3)
                        Repeater { model: root.auraSupportedEffects
                            Rectangle { required property var modelData; width: (parent.width - Style.space(3) * 2) / 3; height: Style.space(40); radius: Style.cornerRadius; color: root.currentEffect === modelData.id ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.2) : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.06); border.width: root.currentEffect === modelData.id ? 2 : 1; border.color: root.currentEffect === modelData.id ? root.bar.foreground : "transparent"
                                Row { anchors.centerIn: parent; spacing: Style.space(4)
                                    Text { text: modelData.icon; color: root.currentEffect === modelData.id ? root.bar.foreground : Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.body }
                                    Text { text: modelData.name; color: root.currentEffect === modelData.id ? root.bar.foreground : Qt.darker(root.bar.foreground, 1.6); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                                }
                                MouseArea { id: fxMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.selectEffect(modelData.id) }
                                PanelToolTip { visible: fxMouse.containsMouse; text: modelData.tip }
                            }
                        }
                    }
                    // Effect params
                    Column { visible: root.needsColor || root.needsColor2 || root.needsSpeed || root.needsDirection; width: parent.width; spacing: Style.space(6)
                        Column { visible: root.needsColor; width: parent.width; spacing: Style.space(4)
                            Row { width: parent.width; spacing: Style.space(6)
                                Rectangle { width: Style.space(20); height: Style.space(20); radius: Style.space(10); color: root.liveColor; border.width: 1; border.color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.3); anchors.verticalCenter: parent.verticalCenter }
                                Text { text: "Color  #" + root.colorHex.toUpperCase(); color: root.bar.foreground; font.family: "monospace"; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                                Item { width: parent.width - Style.space(20) - Style.space(60) - Style.space(6) * 2; height: 1 }
                                Button { text: "Set"; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: true; anchors.verticalCenter: parent.verticalCenter; onClicked: root.applyEffect() }
                            }
                            Row { width: parent.width; spacing: Style.space(4)
                                Text { text: "R"; color: "#ff4444"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(12); anchors.verticalCenter: parent.verticalCenter }
                                PanelSlider { width: parent.width - Style.space(12) - Style.space(24) - Style.space(4) * 2; bar: root.bar; minimum: 0; maximum: 255; step: 1; integer: true; value: root.colorR; fillColor: Qt.rgba(1, 0.2, 0.2, 1); knobColor: Qt.rgba(1, 0.3, 0.3, 1); onReleased: function(v) { root.colorR = Math.round(v) } }
                                Text { text: root.colorR; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(24); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Row { width: parent.width; spacing: Style.space(4)
                                Text { text: "G"; color: "#44cc44"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(12); anchors.verticalCenter: parent.verticalCenter }
                                PanelSlider { width: parent.width - Style.space(12) - Style.space(24) - Style.space(4) * 2; bar: root.bar; minimum: 0; maximum: 255; step: 1; integer: true; value: root.colorG; fillColor: Qt.rgba(0.2, 1, 0.2, 1); knobColor: Qt.rgba(0.3, 1, 0.3, 1); onReleased: function(v) { root.colorG = Math.round(v) } }
                                Text { text: root.colorG; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(24); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Row { width: parent.width; spacing: Style.space(4)
                                Text { text: "B"; color: "#4488ff"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(12); anchors.verticalCenter: parent.verticalCenter }
                                PanelSlider { width: parent.width - Style.space(12) - Style.space(24) - Style.space(4) * 2; bar: root.bar; minimum: 0; maximum: 255; step: 1; integer: true; value: root.colorB; fillColor: Qt.rgba(0.2, 0.2, 1, 1); knobColor: Qt.rgba(0.3, 0.3, 1, 1); onReleased: function(v) { root.colorB = Math.round(v) } }
                                Text { text: root.colorB; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(24); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                            }
                        }
                        Column { visible: root.needsColor2; width: parent.width; spacing: Style.space(4)
                            Row { width: parent.width; spacing: Style.space(6)
                                Rectangle { width: Style.space(20); height: Style.space(20); radius: Style.space(10); color: root.liveColor2; border.width: 1; border.color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.3); anchors.verticalCenter: parent.verticalCenter }
                                Text { text: "Color 2  #" + root.color2Hex.toUpperCase(); color: root.bar.foreground; font.family: "monospace"; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Row { width: parent.width; spacing: Style.space(4)
                                Text { text: "R"; color: "#ff4444"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(12); anchors.verticalCenter: parent.verticalCenter }
                                PanelSlider { width: parent.width - Style.space(12) - Style.space(24) - Style.space(4) * 2; bar: root.bar; minimum: 0; maximum: 255; step: 1; integer: true; value: root.color2R; fillColor: Qt.rgba(1, 0.2, 0.2, 1); knobColor: Qt.rgba(1, 0.3, 0.3, 1); onReleased: function(v) { root.color2R = Math.round(v) } }
                                Text { text: root.color2R; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(24); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Row { width: parent.width; spacing: Style.space(4)
                                Text { text: "G"; color: "#44cc44"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(12); anchors.verticalCenter: parent.verticalCenter }
                                PanelSlider { width: parent.width - Style.space(12) - Style.space(24) - Style.space(4) * 2; bar: root.bar; minimum: 0; maximum: 255; step: 1; integer: true; value: root.color2G; fillColor: Qt.rgba(0.2, 1, 0.2, 1); knobColor: Qt.rgba(0.3, 1, 0.3, 1); onReleased: function(v) { root.color2G = Math.round(v) } }
                                Text { text: root.color2G; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(24); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Row { width: parent.width; spacing: Style.space(4)
                                Text { text: "B"; color: "#4488ff"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(12); anchors.verticalCenter: parent.verticalCenter }
                                PanelSlider { width: parent.width - Style.space(12) - Style.space(24) - Style.space(4) * 2; bar: root.bar; minimum: 0; maximum: 255; step: 1; integer: true; value: root.color2B; fillColor: Qt.rgba(0.2, 0.2, 1, 1); knobColor: Qt.rgba(0.3, 0.3, 1, 1); onReleased: function(v) { root.color2B = Math.round(v) } }
                                Text { text: root.color2B; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(24); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                            }
                        }
                        Row { visible: root.needsSpeed; width: parent.width; spacing: Style.space(4)
                            Text { text: "Speed"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter; width: Style.space(40) }
                            Repeater { model: Model.speeds
                                Button { required property var modelData; width: (parent.width - Style.space(40) - Style.space(4) * 2) / 3; text: Model.speedLabels[modelData]; tooltipText: "How fast the " + root.effectDef.name + " effect animates."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.currentSpeed === modelData; onClicked: { root.currentSpeed = modelData; root.applyEffect() } }
                            }
                        }
                        Row { visible: root.needsDirection; width: parent.width; spacing: Style.space(4)
                            Text { text: "Dir"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter; width: Style.space(40) }
                            Repeater { model: Model.directions
                                Button { required property var modelData; width: (parent.width - Style.space(40) - Style.space(4) * 3) / 4; text: modelData.charAt(0).toUpperCase() + modelData.slice(1); tooltipText: "Animate the effect towards the " + modelData + "."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.currentDirection === modelData; onClicked: { root.currentDirection = modelData; root.applyEffect() } }
                            }
                        }
                        Grid { visible: root.needsColor; width: parent.width; columns: 6; spacing: Style.space(3)
                            Repeater {
                                model: ["ff0000", "ff8800", "ffff00", "00ff00", "00ffff", "0088ff", "aa00ff", "ff00ff", "ffffff", "ffaa44", "44ccff", "88ff00"]
                                Rectangle {
                                    required property string modelData
                                    property color swatchColor: Qt.rgba(
                                        parseInt(modelData.substring(0, 2), 16) / 255,
                                        parseInt(modelData.substring(2, 4), 16) / 255,
                                        parseInt(modelData.substring(4, 6), 16) / 255,
                                        1
                                    )
                                    width: (parent.width - Style.space(3) * 5) / 6
                                    height: Style.space(22)
                                    radius: Style.space(4)
                                    color: swatchColor
                                    border.width: root.colorHex === modelData ? 2 : 1
                                    border.color: root.colorHex === modelData ? root.bar.foreground : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.15)
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setPresetColor(modelData) }
                                }
                            }
                        }
                    }
                    // LED Brightness
                    Column { width: parent.width; spacing: Style.space(4)
                        Text { text: "LED Brightness"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        Row { width: parent.width; spacing: Style.space(4)
                            Repeater { model: ["off", "low", "med", "high"]
                                Button { required property var modelData; width: (parent.width - Style.space(4) * 3) / 4; text: modelData.charAt(0).toUpperCase() + modelData.slice(1); tooltipText: modelData === "off" ? "Turn the keyboard backlight off entirely." : "Set keyboard backlight brightness to " + modelData + "."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.ledBrightness === modelData; onClicked: root.setLedBrightness(modelData) }
                            }
                        }
                    }

                    // Power states — G-Helper's "keyboard lighting on
                    // boot/sleep/awake". asusctl exposes these as one call, so
                    // each toggle resends the whole set (see applyLedPower).
                    Column { width: parent.width; spacing: Style.space(4)
                        PanelSeparator { foreground: root.bar.foreground }
                        Text { text: "Lighting active while"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        Row { width: parent.width; spacing: Style.space(4)
                            Button { width: (parent.width - Style.space(4) * 2) / 3; text: "Awake"; tooltipText: "Keep the keyboard lit while the laptop is in normal use."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.ledAwake; onClicked: root.setLedPower(!root.ledAwake) }
                            Button { width: (parent.width - Style.space(4) * 2) / 3; text: "Boot"; tooltipText: "Play the lighting animation during power-on and shutdown."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.ledBoot; onClicked: root.setLedBoot(!root.ledBoot) }
                            Button { width: (parent.width - Style.space(4) * 2) / 3; text: "Sleep"; tooltipText: "Keep a breathing light going while the laptop is suspended."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.ledSleep; onClicked: root.setLedSleep(!root.ledSleep) }
                        }
                        Text { width: parent.width; text: "asusctl does not report these back, so they show what this panel last set."; wrapMode: Text.WordWrap; color: Qt.darker(root.bar.foreground, 1.6); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption }
                    }
                }

                // =========================================================== SLASH TAB
                // Its own tab rather than the tail of RGB: it is a separate
                // device with its own power, brightness and animation set, and
                // it was landing below enough keyboard controls to need
                // scrolling to find at all.
                // The lid strip on Zephyrus models. Greyed rather than hidden
                // on hardware without one, so the panel says "your laptop
                // hasn't got this" instead of quietly omitting a feature the
                // model line is known for.
                Column {
                    id: slashSection
                    visible: root.tabKey === "slash"
                    width: parent.width
                    spacing: Style.space(6)

                        Row { width: parent.width
                            Text { text: "SLASH LEDBAR"; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; anchors.verticalCenter: parent.verticalCenter; width: parent.width - slashSw.width - Style.space(8) }
                            Row { id: slashSw; spacing: Style.space(4); anchors.verticalCenter: parent.verticalCenter
                                Rectangle { width: Style.space(14); height: Style.space(14); radius: Style.space(7); color: root.slashEnabled ? "#44cc44" : "#cc4444"; anchors.verticalCenter: parent.verticalCenter
                                    SequentialAnimation on opacity { running: root.slashEnabled; loops: Animation.Infinite; NumberAnimation { from: 1; to: 0.5; duration: 800 } NumberAnimation { from: 0.5; to: 1; duration: 800 } }
                                }
                                Text { text: root.slashEnabled ? "ON" : "OFF"; color: root.slashEnabled ? "#44cc44" : "#cc4444"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                                MouseArea { id: slashPowerMouse; width: Style.space(40); height: Style.space(20); anchors.verticalCenter: parent.verticalCenter; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setSlashEnabled(!root.slashEnabled)
                                    PanelToolTip { visible: slashPowerMouse.containsMouse; text: root.slashEnabled ? "The Slash ledbar is on. Click to turn it off." : "The Slash ledbar is off. Click to turn it on." }
                                }
                            }
                        }

                        // Slash subcommands (list/get/set) arrived in asusctl 6.3.9;
                        // on anything older the grid would just sit empty.
                        Text {
                            visible: root.slashListFailed
                            width: parent.width
                            text: "Slash control needs asusctl 6.3.9 or later — `asusctl slash list` returned no modes. Update asusctl."
                            wrapMode: Text.WordWrap
                            color: "#cc4444"
                            font.family: root.bar.fontFamily
                            font.pixelSize: Style.font.caption
                        }

                        // Animated preview of the hovered (or active) mode.
                        // One shared canvas rather than one per tile: sixteen
                        // simultaneous animations is a lot of repainting for a
                        // bar panel, and only the mode under the pointer is
                        // being considered anyway.
                        Rectangle {
                            width: parent.width
                            height: Style.space(30)
                            radius: Style.cornerRadius
                            color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.05)

                            Canvas {
                                id: slashCanvas
                                anchors.fill: parent
                                anchors.margins: Style.space(5)
                                renderStrategy: Canvas.Immediate

                                readonly property int segments: 20

                                onPaint: {
                                    var ctx = getContext("2d")
                                    ctx.reset()
                                    var n = segments
                                    var levels = Model.slashPreviewLevels(root.slashPreviewDef.anim, root.slashPhase, n)
                                    var gap = 2
                                    var w = (width - gap * (n - 1)) / n
                                    if (w <= 0) return
                                    // The strip tracks brightness and the on/off
                                    // state, so those two controls read off this
                                    // preview as well. Floored below "off" so the
                                    // mode is still legible with the bar dark.
                                    var gain = root.slashEnabled ? 0.3 + 0.7 * (root.slashBrightness / 255) : 0.12
                                    var fg = root.bar.foreground
                                    for (var i = 0; i < n; i++) {
                                        var a = 0.06 + 0.94 * levels[i] * gain
                                        ctx.fillStyle = Qt.rgba(fg.r, fg.g, fg.b, a)
                                        ctx.fillRect(i * (w + gap), 0, w, height)
                                    }
                                }
                            }

                            // Advances the loop. Runs only while this strip is
                            // actually on screen — `visible` is the effective
                            // one in Qt Quick, so switching tabs or closing the
                            // panel stops the repaints.
                            Timer {
                                interval: 40
                                running: root.opened && slashCanvas.visible
                                repeat: true
                                onTriggered: { root.slashPhase = (root.slashPhase + 0.02) % 1; slashCanvas.requestPaint() }
                            }

                            Text {
                                anchors.bottom: parent.bottom; anchors.right: parent.right; anchors.margins: Style.space(2)
                                text: root.slashPreviewDef.name
                                color: Qt.darker(root.bar.foreground, 1.6)
                                font.family: root.bar.fontFamily
                                font.pixelSize: 8
                            }
                        }

                        // Explicit power buttons. The coloured ON/OFF dot in the
                        // header is a status readout that happens to be clickable,
                        // which is not discoverable — this is the control.
                        Row { width: parent.width; spacing: Style.space(4)
                            Text { text: "Power"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter; width: Style.space(52) }
                            Button { width: (parent.width - Style.space(52) - Style.space(4) * 2) / 2; text: "On"; tooltipText: "Light the Slash ledbar."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.slashEnabled; onClicked: root.setSlashEnabled(true) }
                            Button { width: (parent.width - Style.space(52) - Style.space(4) * 2) / 2; text: "Off"; tooltipText: "Turn the Slash ledbar off completely."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: !root.slashEnabled; onClicked: root.setSlashEnabled(false) }
                        }

                        // Mode grid — whatever `asusctl slash list` reports,
                        // in its own order, so the index sent back by asusd
                        // lines up with the tile that is highlighted.
                        Grid { width: parent.width; columns: 3; spacing: Style.space(3)
                            Repeater { model: root.slashModes
                                Rectangle {
                                    required property var modelData
                                    required property int index
                                    readonly property string modeName: String(modelData)
                                    readonly property var def: Model.slashModeDef(modeName)
                                    readonly property bool current: root.slashModeIndex === index
                                    width: (parent.width - Style.space(3) * 2) / 3
                                    height: Style.space(34)
                                    radius: Style.cornerRadius
                                    color: current ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.2) : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.06)
                                    border.width: current ? 2 : 1
                                    border.color: current ? root.bar.foreground : "transparent"
                                    Row { anchors.centerIn: parent; spacing: Style.space(4)
                                        Text { text: def.icon; color: current ? root.bar.foreground : Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.body }
                                        Text { text: def.name; color: current ? root.bar.foreground : Qt.darker(root.bar.foreground, 1.6); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                                    }
                                    MouseArea {
                                        id: slashMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.setSlashMode(modeName)
                                        onEntered: root.slashHoverMode = modeName
                                        // Guarded so the pointer leaving one tile
                                        // after entering the next does not clear
                                        // the preview the next tile just set.
                                        onExited: if (root.slashHoverMode === modeName) root.slashHoverMode = ""
                                    }
                                    PanelToolTip { visible: slashMouse.containsMouse; text: def.tip }
                                }
                            }
                        }

                        // Brightness is a 0-255 firmware value here, not the
                        // keyboard's four steps, so it gets a slider.
                        Column { width: parent.width; spacing: Style.space(4)
                            Text { text: "Ledbar Brightness"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                            Row { width: parent.width; spacing: Style.space(4)
                                PanelSlider { width: parent.width - Style.space(44) - Style.space(4); bar: root.bar; minimum: 0; maximum: 255; step: 5; integer: true; value: root.slashBrightness; onReleased: function(v) { root.setSlashBrightness(v) } }
                                Text { text: root.slashBrightness; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.body; font.bold: true; width: Style.space(44); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                            }
                        }

                        // Interval paces the animation, the way Speed does for
                        // the aura effects above. 0 is the firmware default.
                        Row { width: parent.width; spacing: Style.space(4)
                            Text { text: "Interval"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter; width: Style.space(52) }
                            Repeater { model: [0, 1, 2, 3, 4, 5]
                                Button { required property var modelData; width: (parent.width - Style.space(52) - Style.space(4) * 6) / 6; text: String(modelData); tooltipText: modelData === 0 ? "Default pacing for the animation." : "Slow the animation down by " + modelData + " step" + (modelData === 1 ? "" : "s") + "."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.slashInterval === modelData; onClicked: root.setSlashInterval(modelData) }
                            }
                        }
                }

                // ============================================================= FAN TAB
                Column { visible: root.tabKey === "fan"; width: parent.width; spacing: Style.space(10)

                    Row { width: parent.width; spacing: Style.space(6)
                        Text { textFormat: Text.PlainText; text: strings.t("fan.tab.title", "CUSTOM FAN CURVES"); color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.subtitle; font.bold: true; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, parent.width - masterSw.width - resetAllBtn.width - Style.space(12)) }
                        Rectangle { id: masterSw; width: Style.space(48); height: Style.space(20); radius: Style.space(10); anchors.verticalCenter: parent.verticalCenter; opacity: root.fanProfileLoaded ? 1 : 0.45; color: (root.fanProfileLoaded && root.fanCurveEnabled) ? Qt.rgba(0.27, 0.8, 0.27, 0.3) : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.08)
                            MouseArea { id: masterSwMouse; anchors.fill: parent; hoverEnabled: true; enabled: root.profileLoaded && root.fanProfileLoaded; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleFanCurves() }
                            PanelToolTip { visible: masterSwMouse.containsMouse; text: strings.t("fan.tab.masterTip", "Master switch for custom fan curves.\nOff means the firmware's own curves run instead.") }
                            Text { textFormat: Text.PlainText; text: !root.fanProfileLoaded ? "—" : (root.fanCurveEnabled ? strings.t("fan.editor.on", "ON") : strings.t("fan.editor.off", "OFF")); color: (root.fanProfileLoaded && root.fanCurveEnabled) ? "#44cc44" : Qt.darker(root.bar.foreground, 1.6); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; anchors.centerIn: parent }
                        }
                        Button { id: resetAllBtn; text: strings.t("fan.tab.resetShort", "Reset"); tooltipText: strings.t("fan.editor.resetTip", "Restore firmware default curves for the selected profile."); fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; anchors.verticalCenter: parent.verticalCenter; onClicked: root.resetFanCurves() }
                    }
                    Text { textFormat: Text.PlainText; visible: root.fanError !== ""; width: parent.width; text: root.fanError; wrapMode: Text.WordWrap; color: "#ff6b6b"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption }

                    // Curves are stored per power profile. Editing whichever
                    // profile is active is rarely what you want when tuning,
                    // so the target is picked explicitly here.
                    Column { width: parent.width; spacing: Style.space(4)
                        Text { textFormat: Text.PlainText; text: strings.t("fan.tab.editingFor", "Editing curves for"); color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        Row { id: fpRow; width: parent.width; spacing: Style.space(4); readonly property real cw: root.profiles.length > 0 ? (width - spacing * (root.profiles.length - 1)) / root.profiles.length : 0
                            Repeater { model: root.profiles
                                Button {
                                    required property var modelData
                                    width: fpRow.cw
                                    text: String(modelData) + (root.currentProfile === modelData ? " •" : "")
                                    tooltipText: (root.currentProfile === modelData
                                        ? strings.t("fan.tab.profileTipActive", "Edit the fan curves stored for the %1 profile.\nThis is the profile currently active (•).")
                                        : strings.t("fan.tab.profileTipInactive", "Edit the fan curves stored for the %1 profile.\nChanges apply when you switch to that profile.")
                                    ).arg(String(modelData))
                                    fontSize: Style.font.caption
                                    foreground: root.bar.foreground
                                    fontFamily: root.bar.fontFamily
                                    horizontalPadding: Style.spacing.controlPaddingX
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.fanProfile === modelData
                                    onClicked: root.selectFanProfile(String(modelData))
                                }
                            }
                        }
                    }

                    // Quick curve presets (2x2 grid so longer localized labels never clip in the 360px popup)
                    Column { width: parent.width; spacing: Style.space(4)
                        Text { textFormat: Text.PlainText; text: strings.t("fan.presets.label", "Presets"); color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        Grid { id: presetGrid; width: parent.width; columns: 2; spacing: Style.space(4); readonly property real cw: (width - spacing) / 2
                            Repeater { model: Model.FAN_CURVE_PRESETS
                                Button {
                                    required property var modelData
                                    width: presetGrid.cw
                                    enabled: root.profileLoaded && root.fanProfileLoaded
                                    text: strings.t("fan.preset." + modelData.id + ".label", modelData.label)
                                    tooltipText: strings.t("fan.preset." + modelData.id + ".desc", modelData.desc)
                                    fontSize: Style.font.caption
                                    foreground: root.activeFanPreset === modelData.id ? "#44cc44" : root.bar.foreground
                                    fontFamily: root.bar.fontFamily
                                    horizontalPadding: Style.spacing.controlPaddingX
                                    verticalPadding: Style.spacing.controlPaddingY
                                    bordered: true
                                    active: root.activeFanPreset === modelData.id
                                    onClicked: root.applyFanPreset(modelData.id)
                                }
                            }
                        }
                    }

                    // Primary button to open the fullscreen editor directly
                    Button {
                        width: parent.width
                        text: strings.t("fan.editor.open", "Edit fullscreen") + " ↗"
                        tooltipText: strings.t("fan.editor.openTip", "Open the fullscreen fan curve editor with point descriptions and fine tuning.")
                        fontSize: Style.font.bodySmall
                        foreground: root.bar.foreground
                        fontFamily: root.bar.fontFamily
                        horizontalPadding: Style.spacing.controlPaddingX
                        verticalPadding: Style.space(6)
                        bordered: true
                        active: true
                        onClicked: root.openFanEditor("cpu")
                    }

                    // CPU Fan
                    Column { width: parent.width; spacing: Style.space(4)
                        Row { width: parent.width; spacing: Style.space(6)
                            Rectangle { id: cpuDot; width: Style.space(10); height: Style.space(10); radius: Style.space(5); color: (root.fanProfileLoaded && root.cpuFanEnabled) ? "#44cc44" : "#666"; anchors.verticalCenter: parent.verticalCenter }
                            Text { id: cpuLbl; textFormat: Text.PlainText; text: strings.t("fan.tab.cpuFan", "CPU Fan"); color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                            Text { textFormat: Text.PlainText; text: Model.fmtRpm(root.sensors.fanCpu) + "  " + Model.fmtTemp(root.sensors.cpuTemp); color: Qt.darker(root.bar.foreground, 1.5); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; width: Math.max(0, parent.width - cpuDot.width - cpuLbl.implicitWidth - cpuSw.width - Style.space(18)) }
                            Rectangle { id: cpuSw; width: Style.space(48); height: Style.space(20); radius: Style.space(10); opacity: root.fanProfileLoaded ? 1 : 0.45; color: (root.fanProfileLoaded && root.cpuFanEnabled) ? Qt.rgba(0.27, 0.8, 0.27, 0.3) : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.08); anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: cpuSwMouse; anchors.fill: parent; hoverEnabled: true; enabled: root.profileLoaded && root.fanProfileLoaded; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleCpuFan() }
                                PanelToolTip { visible: cpuSwMouse.containsMouse; text: strings.t("fan.tab.cpuTip", "Use the custom curve below for the CPU fan.") }
                                Text { textFormat: Text.PlainText; text: !root.fanProfileLoaded ? "—" : (root.cpuFanEnabled ? strings.t("fan.editor.on", "ON") : strings.t("fan.editor.off", "OFF")); color: (root.fanProfileLoaded && root.cpuFanEnabled) ? "#44cc44" : Qt.darker(root.bar.foreground, 1.6); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; anchors.centerIn: parent }
                            }
                        }
                        FanCurvePreview {
                            width: parent.width
                            points: root.cpuFanPoints
                            enabledState: root.fanProfileLoaded && root.cpuFanEnabled
                            liveTemp: root.sensors.cpuTemp
                            accent: "#44cc44"
                            foreground: root.bar.foreground
                            fontFamily: root.bar.fontFamily
                            badgeText: root.fanProfileLoaded ? strings.t("fan.preview.badge", "%1 pts · %2 ↗").arg(root.cpuFanPoints.length).arg(strings.t("fan.editor.openShort", "Edit")) : "…"
                            editTip: strings.t("fan.editor.openTip", "Open the fullscreen fan curve editor with point descriptions and fine tuning.")
                            onEditRequested: root.openFanEditor("cpu")
                        }
                    }
                    // GPU Fan
                    Column { width: parent.width; spacing: Style.space(4)
                        Row { width: parent.width; spacing: Style.space(6)
                            Rectangle { id: gpuDot; width: Style.space(10); height: Style.space(10); radius: Style.space(5); color: (root.fanProfileLoaded && root.gpuFanEnabled) ? "#4488ff" : "#666"; anchors.verticalCenter: parent.verticalCenter }
                            Text { id: gpuLbl; textFormat: Text.PlainText; text: strings.t("fan.tab.gpuFan", "GPU Fan"); color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                            Text { textFormat: Text.PlainText; text: Model.fmtRpm(root.sensors.fanGpu) + (root.sensors.gpuTemp >= 0 ? "  " + Model.fmtTemp(root.sensors.gpuTemp) : ""); color: Qt.darker(root.bar.foreground, 1.5); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; width: Math.max(0, parent.width - gpuDot.width - gpuLbl.implicitWidth - gpuSw.width - Style.space(18)) }
                            Rectangle { id: gpuSw; width: Style.space(48); height: Style.space(20); radius: Style.space(10); opacity: root.fanProfileLoaded ? 1 : 0.45; color: (root.fanProfileLoaded && root.gpuFanEnabled) ? Qt.rgba(0.27, 0.53, 1, 0.3) : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.08); anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: gpuSwMouse; anchors.fill: parent; hoverEnabled: true; enabled: root.profileLoaded && root.fanProfileLoaded; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleGpuFan() }
                                PanelToolTip { visible: gpuSwMouse.containsMouse; text: strings.t("fan.tab.gpuTip", "Use the custom curve below for the GPU fan.") }
                                Text { textFormat: Text.PlainText; text: !root.fanProfileLoaded ? "—" : (root.gpuFanEnabled ? strings.t("fan.editor.on", "ON") : strings.t("fan.editor.off", "OFF")); color: (root.fanProfileLoaded && root.gpuFanEnabled) ? "#4488ff" : Qt.darker(root.bar.foreground, 1.6); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; anchors.centerIn: parent }
                            }
                        }
                        FanCurvePreview {
                            width: parent.width
                            points: root.gpuFanPoints
                            enabledState: root.fanProfileLoaded && root.gpuFanEnabled
                            liveTemp: root.sensors.gpuTemp
                            accent: "#4488ff"
                            foreground: root.bar.foreground
                            fontFamily: root.bar.fontFamily
                            badgeText: root.fanProfileLoaded ? strings.t("fan.preview.badge", "%1 pts · %2 ↗").arg(root.gpuFanPoints.length).arg(strings.t("fan.editor.openShort", "Edit")) : "…"
                            editTip: strings.t("fan.editor.openTip", "Open the fullscreen fan curve editor with point descriptions and fine tuning.")
                            onEditRequested: root.openFanEditor("gpu")
                        }
                    }
                    // Mid Fan — only laptops with a third fan report this.
                    Column { visible: root.hasMidFan; width: parent.width; spacing: Style.space(4)
                        Row { width: parent.width; spacing: Style.space(6)
                            Rectangle { id: midDot; width: Style.space(10); height: Style.space(10); radius: Style.space(5); color: (root.fanProfileLoaded && root.midFanEnabled) ? "#cc9944" : "#666"; anchors.verticalCenter: parent.verticalCenter }
                            Text { textFormat: Text.PlainText; text: strings.t("fan.tab.midFan", "Mid Fan"); color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.bodySmall; font.bold: true; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, parent.width - midDot.width - midSw.width - Style.space(12)) }
                            Rectangle { id: midSw; width: Style.space(48); height: Style.space(20); radius: Style.space(10); opacity: root.fanProfileLoaded ? 1 : 0.45; color: (root.fanProfileLoaded && root.midFanEnabled) ? Qt.rgba(0.8, 0.6, 0.27, 0.3) : Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.08); anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: midSwMouse; anchors.fill: parent; hoverEnabled: true; enabled: root.profileLoaded && root.fanProfileLoaded; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleMidFan() }
                                PanelToolTip { visible: midSwMouse.containsMouse; text: strings.t("fan.tab.midTip", "Use the custom curve below for the middle fan.") }
                                Text { textFormat: Text.PlainText; text: !root.fanProfileLoaded ? "—" : (root.midFanEnabled ? strings.t("fan.editor.on", "ON") : strings.t("fan.editor.off", "OFF")); color: (root.fanProfileLoaded && root.midFanEnabled) ? "#cc9944" : Qt.darker(root.bar.foreground, 1.6); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; anchors.centerIn: parent }
                            }
                        }
                        FanCurvePreview {
                            width: parent.width
                            points: root.midFanPoints
                            enabledState: root.fanProfileLoaded && root.midFanEnabled
                            accent: "#cc9944"
                            foreground: root.bar.foreground
                            fontFamily: root.bar.fontFamily
                            badgeText: root.fanProfileLoaded ? strings.t("fan.preview.badge", "%1 pts · %2 ↗").arg(root.midFanPoints.length).arg(strings.t("fan.editor.openShort", "Edit")) : "…"
                            editTip: strings.t("fan.editor.openTip", "Open the fullscreen fan curve editor with point descriptions and fine tuning.")
                            onEditRequested: root.openFanEditor("mid")
                        }
                    }
                }

                // ======================================================== ADVANCED TAB
                Column { visible: root.tabKey === "advanced"; width: parent.width; spacing: Style.space(8)
                    Row { width: parent.width
                        Text { width: parent.width - defaultsBtn.width - Style.space(8); text: "Firmware power limits. Only the controls this laptop actually reports are shown."; wrapMode: Text.WordWrap; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
                        Button { id: defaultsBtn; text: "Defaults"; tooltipText: "Put every power limit below back to the value\nthe firmware reports as its default."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; anchors.verticalCenter: parent.verticalCenter; onClicked: root.restorePowerDefaults() }
                    }
                    Column { visible: root.boost.available; width: parent.width; spacing: Style.space(4)
                        Row { width: parent.width; spacing: Style.space(4); opacity: root.boost.helper ? 1 : 0.5
                            Text { text: "CPU Boost"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; anchors.verticalCenter: parent.verticalCenter; width: Style.space(72) }
                            Button { enabled: root.boost.helper; width: (parent.width - Style.space(72) - Style.space(4) * 2) / 2; text: "On"; tooltipText: "Let the CPU turbo above its base clock.\nRemembered across reboots."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: root.boost.enabled; onClicked: root.setBoost(true) }
                            Button { enabled: root.boost.helper; width: (parent.width - Style.space(72) - Style.space(4) * 2) / 2; text: "Off"; tooltipText: "Cap the CPU at its base clock: cooler, quieter,\nbetter battery life. Remembered across reboots."; fontSize: Style.font.caption; foreground: root.bar.foreground; fontFamily: root.bar.fontFamily; horizontalPadding: Style.spacing.controlPaddingX; verticalPadding: Style.spacing.controlPaddingY; bordered: true; active: !root.boost.enabled; onClicked: root.setBoost(false) }
                        }
                        Text { visible: root.boostError !== ""; width: parent.width; text: root.boostError; wrapMode: Text.WordWrap; color: "#cc4444"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption }
                        Text { visible: !root.boost.helper; width: parent.width; text: "Changing CPU boost needs a one-time setup: run `sh ~/.config/omarchy/plugins/io.github.moneytosms.asus/boost/install.sh`."; wrapMode: Text.WordWrap; color: "#cc9944"; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption }
                    }
                    Column { visible: root.armourySupported.pptPl1 || root.armourySupported.pptPl2; width: parent.width; spacing: Style.space(4)
                        Text { text: "CPU Power"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        Row { visible: root.armourySupported.pptPl1; width: parent.width; spacing: Style.space(4)
                            Text { text: "PL1"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(40); anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: pl1Help; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                PanelToolTip { visible: pl1Help.containsMouse; text: Model.armouryTips.ppt_pl1_spl }
                            }
                            PanelSlider { width: parent.width - Style.space(40) - Style.space(32) - Style.space(4) * 2; bar: root.bar; minimum: root.pptPl1Min; maximum: root.pptPl1Max; step: 1; integer: true; value: root.pptPl1; onReleased: function(v) { root.setPptPl1(v) } }
                            Text { text: root.pptPl1 + "W"; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(32); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row { visible: root.armourySupported.pptPl2; width: parent.width; spacing: Style.space(4)
                            Text { text: "PL2"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(40); anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: pl2Help; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                PanelToolTip { visible: pl2Help.containsMouse; text: Model.armouryTips.ppt_pl2_sppt }
                            }
                            PanelSlider { width: parent.width - Style.space(40) - Style.space(32) - Style.space(4) * 2; bar: root.bar; minimum: root.pptPl2Min; maximum: root.pptPl2Max; step: 1; integer: true; value: root.pptPl2; onReleased: function(v) { root.setPptPl2(v) } }
                            Text { text: root.pptPl2 + "W"; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(32); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                    Column { visible: root.armourySupported.nvDynBoost || root.armourySupported.nvTempTarget; width: parent.width; spacing: Style.space(4)
                        Text { text: "GPU Power"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                        Row { visible: root.armourySupported.nvDynBoost; width: parent.width; spacing: Style.space(4)
                            Text { text: "Boost"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(40); anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: boostHelp; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                PanelToolTip { visible: boostHelp.containsMouse; text: Model.armouryTips.nv_dynamic_boost }
                            }
                            PanelSlider { width: parent.width - Style.space(40) - Style.space(32) - Style.space(4) * 2; bar: root.bar; minimum: root.nvDynBoostMin; maximum: root.nvDynBoostMax; step: 1; integer: true; value: root.nvDynBoost; onReleased: function(v) { root.setNvDynBoost(v) } }
                            Text { text: root.nvDynBoost + "W"; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(32); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Row { visible: root.armourySupported.nvTempTarget; width: parent.width; spacing: Style.space(4)
                            Text { text: "Temp"; color: Qt.darker(root.bar.foreground, 1.4); font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; width: Style.space(40); anchors.verticalCenter: parent.verticalCenter
                                MouseArea { id: tempHelp; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                PanelToolTip { visible: tempHelp.containsMouse; text: Model.armouryTips.nv_temp_target }
                            }
                            PanelSlider { width: parent.width - Style.space(40) - Style.space(32) - Style.space(4) * 2; bar: root.bar; minimum: root.nvTempTargetMin; maximum: root.nvTempTargetMax; step: 1; integer: true; value: root.nvTempTarget; onReleased: function(v) { root.setNvTempTarget(v) } }
                            Text { text: root.nvTempTarget + "°C"; color: root.bar.foreground; font.family: root.bar.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; width: Style.space(32); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }
            }
        }

        PanelKeyCatcher {
            id: keyCatcher
            anchors.fill: parent
            onCloseRequested: root.close()
            onMoveRequested: function(dx, dy) { if (dy !== 0) flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY - dy * 40)) }
        }
    }

    FanCurveOverlay {
        id: fanCurveOverlay
        open: root.fanEditorOpen && root.asusctlAvailable
        bar: root.bar
        strings: strings
        profiles: root.profiles
        currentProfile: root.currentProfile
        fanProfile: root.fanProfile
        selectedFan: root.fanEditorFan
        hasMidFan: root.hasMidFan
        fanCurveEnabled: root.fanCurveEnabled
        cpuFanEnabled: root.cpuFanEnabled
        gpuFanEnabled: root.gpuFanEnabled
        midFanEnabled: root.midFanEnabled
        cpuFanPoints: root.cpuFanPoints
        gpuFanPoints: root.gpuFanPoints
        midFanPoints: root.midFanPoints
        sensors: root.sensors
        fanBusy: fanActionProc.inFlight
        profileReady: root.fanProfileLoaded
        fanError: root.fanError
        fanStatus: root.fanStatus
        onCloseRequested: root.closeFanEditor()
        onSelectProfileRequested: function(p) { root.selectFanProfile(p) }
        onSelectFanRequested: function(f) { root.fanEditorFan = f }
        onToggleMasterRequested: root.toggleFanCurves()
        onToggleFanRequested: function(f) { root.toggleFan(f) }
        onCommitCurveRequested: function(p, f, pts, en) { root.applyFanCurve(p, f, pts, en) }
        onApplyPresetRequested: function(id) { root.applyFanPreset(id) }
        onResetProfileRequested: root.resetFanCurves()
    }

    IpcHandler { target: "io.github.moneytosms.asus"; function open() { root.open() } function close() { root.close() } function show() { root.open() } function hide() { root.close() } function toggle() { root.toggle() } function refresh() { root.refresh() } }
    onOpenedChanged: { if (opened) { Qt.callLater(refresh); cursorActive = false } }
    Component.onCompleted: { checkEcoMarker.running = true; checkHyprmoncfg.running = true }

    // Marker must be read before the first armoury refresh, so it gates checkAsusctl.
    Process { id: checkEcoMarker; command: ["test", "-f", root.ecoMarker]; onExited: function(ec) { root.ecoPending = ec === 0; checkAsusctl.running = true } }
    Process { id: ecoMarkerProc }
    Process { id: checkAsusctl; command: ["which", "asusctl"]; onExited: function(ec) { root.asusctlAvailable = ec === 0; if (root.asusctlAvailable) refresh() } }
    Process { id: profileProc; command: ["asusctl", "profile", "get"]; stdout: StdioCollector { waitForEnd: true; onStreamFinished: { var p = Model.parseCurrentProfile(text); if (p) { root.currentProfile = p; var i = root.profiles.indexOf(p); if (i >= 0) root.profileIndex = i }; root.acProfile = Model.parseProfiles(text); root.profileLoaded = true } } }
    Process { id: infoProc; command: ["asusctl", "info", "--show-supported"]; stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
        root.supported = Model.parseSupportedFeatures(text)
        root.infoLoaded = true
        // Kick the slash & fan-curve reads here rather than waiting for the next
        // refresh: hasSlash/hasFanCurve are only known once this has landed.
        if (root.supported.hasSlash && root.slashModes.length === 0 && !slashListProc.running) slashListProc.running = true
        if (root.supported.hasSlash && !slashStateProc.running) slashStateProc.running = true
        if (root.supported.hasFanCurve) root.refreshFanCurves()
    } } }
    Process { id: boostProc; command: Model.boostStatusCommand(); stdout: StdioCollector { waitForEnd: true; onStreamFinished: { root.boost = Model.parseBoostState(text) } } }
    // Re-read afterwards so a dismissed or failed auth leaves the UI showing the real state.
    Process { id: boostActionProc; stderr: StdioCollector { id: boostErr; waitForEnd: true }
        onExited: function(code) { root.boostError = Model.boostErrorText(code, boostErr.text); if (!boostProc.running) boostProc.running = true } }
    Process { id: batteryProc; command: ["asusctl", "battery", "info"]; stdout: StdioCollector { waitForEnd: true; onStreamFinished: { root.batteryLimit = Model.parseBatteryInfo(text).limit } } }
    Process { id: ledProc; command: ["asusctl", "leds", "get"]; stdout: StdioCollector { waitForEnd: true; onStreamFinished: { root.ledBrightness = Model.parseLedBrightness(text) } } }
    // Fetched once — the animation list is a property of the asusctl build,
    // not of anything that changes while the bar is running, and not of
    // whether this particular laptop has a ledbar to play them on.
    Process { id: slashListProc; command: Model.slashListCommand(); stdout: StdioCollector { waitForEnd: true; onStreamFinished: { root.slashModes = Model.parseSlashModes(text); root.slashListFailed = root.slashModes.length === 0 } } }
    Process { id: slashStateProc; command: Model.slashStateCommand(); stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
        var st = Model.parseSlashState(text, root.slashModes)
        // A call that returned nothing leaves the last known state alone: the
        // controls keep reading what the hardware last reported instead of
        // snapping to a fabricated "off, brightness 255, no mode".
        if (!st.available) return
        root.slashEnabled = st.enabled
        root.slashBrightness = st.brightness
        root.slashInterval = st.interval
        root.slashModeIndex = st.mode
    } } }
    // Single source of truth for the selected profile's fan curves: `--mod-profile`
    // returns points AND per-fan enabled flags for that exact profile, unlike
    // `--get-enabled` which only ever reports the currently active profile.
    // Finalizes only after stdout, stderr, and exit have all arrived, and
    // discards stale snapshots whose targetProfile no longer matches fanProfile.
    Process {
        id: fanModProc
        property string targetProfile: ""
        property int readRevision: 0
        property bool exited: false
        property int exitCode: 0
        property bool outDone: false
        property bool errDone: false
        property string outBuf: ""
        property string errBuf: ""

        function finalize() {
            if (!exited || !outDone || !errDone) return
            var matchesActive = (targetProfile === root.fanProfile)
            var staleDueToWrite = (readRevision !== root.fanCurveRevision) || fanActionProc.inFlight || root.fanCmdQueue.length > 0
            if (matchesActive && !staleDueToWrite) {
                var err = Model.parseFanCurveError(outBuf, errBuf)
                if (!err && exitCode !== 0) err = String(errBuf || "").trim() || ("Command exited with code " + exitCode)
                var info = Model.parseFanCurves(outBuf)
                var hasAnyPoints = info.cpuPoints.length > 0 || info.gpuPoints.length > 0 || info.midPoints.length > 0
                if (err || !hasAnyPoints) {
                    root.fanProfileLoaded = false
                    root.fanLoadError = err || strings.t("fan.editor.loadError", "Failed to load fan curves for %1.").arg(targetProfile)
                } else {
                    if (info.hasEnabled) {
                        root.cpuFanEnabled = info.cpuEnabled
                        root.gpuFanEnabled = info.gpuEnabled
                        root.hasMidFan = info.hasMid
                        root.midFanEnabled = info.midEnabled
                        root.fanCurveEnabled = info.cpuEnabled || info.gpuEnabled || (info.hasMid && info.midEnabled)
                    }
                    if (info.cpuPoints.length > 0) root.cpuFanPoints = info.cpuPoints
                    if (info.gpuPoints.length > 0) root.gpuFanPoints = info.gpuPoints
                    if (info.midPoints.length > 0) { root.midFanPoints = info.midPoints; root.hasMidFan = true }
                    root.fanProfileLoaded = true
                    root.fanLoadError = ""
                }
            }
            if ((root.fanRefreshQueued || !matchesActive || (staleDueToWrite && !fanActionProc.inFlight && root.fanCmdQueue.length === 0))) {
                root.fanRefreshQueued = false
                root.refreshFanCurves()
            }
        }

        command: ["asusctl", "fan-curve", "--mod-profile", root.fanProfile]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: { fanModProc.outBuf = text; fanModProc.outDone = true; fanModProc.finalize() }
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: { fanModProc.errBuf = text; fanModProc.errDone = true; fanModProc.finalize() }
        }
        onExited: function(code) { fanModProc.exitCode = code; fanModProc.exited = true; fanModProc.finalize() }
    }
    Process {
        id: fanActionProc
        property bool inFlight: false
        property string entryProfile: ""
        property int entryOpId: -1
        property string statusText: ""
        property bool exited: false
        property int exitCode: 0
        property bool outDone: false
        property bool errDone: false
        property string outBuf: ""
        property string errBuf: ""

        function finalize() {
            if (!exited || !outDone || !errDone) return
            var err = Model.parseFanCurveError(outBuf, errBuf)
            if (!err && exitCode !== 0) err = String(errBuf || "").trim() || ("Command exited with code " + exitCode)
            var isCurrentProfile = (entryProfile === root.fanProfile)
            if (err) {
                root.failedFanOpId = entryOpId
                if (isCurrentProfile) {
                    root.fanWriteError = err
                    root.fanStatus = ""
                }
            } else if (isCurrentProfile && root.failedFanOpId !== entryOpId) {
                // Check whether this was the final step of entryOpId.
                var hasMoreForOp = false
                for (var i = 0; i < root.fanCmdQueue.length; i++) {
                    if (root.fanCmdQueue[i].opId === entryOpId) { hasMoreForOp = true; break }
                }
                if (!hasMoreForOp) {
                    root.fanWriteError = ""
                    root.fanStatus = statusText
                }
            }

            // Drain queue, skipping any remaining steps belonging to a failed opId
            // (e.g. skip `--enable-fan-curves true` if a preset's CPU/GPU write failed).
            var q = root.fanCmdQueue.slice()
            var next = null
            while (q.length > 0) {
                var cand = q.shift()
                if (cand.opId === root.failedFanOpId) continue
                next = cand
                break
            }
            root.fanCmdQueue = q
            if (next) {
                root.startFanEntry(next)
                return
            }
            inFlight = false
            root.failedFanOpId = -1
            root.fanCurveRevision = root.fanCurveRevision + 1
            root.refreshFanCurves()
        }

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: { fanActionProc.outBuf = text; fanActionProc.outDone = true; fanActionProc.finalize() }
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: { fanActionProc.errBuf = text; fanActionProc.errDone = true; fanActionProc.finalize() }
        }
        onExited: function(code) { fanActionProc.exitCode = code; fanActionProc.exited = true; fanActionProc.finalize() }
    }
    Process { id: armouryProc; command: ["asusctl", "armoury", "list"]; stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
        var a = Model.parseArmoury(text)
        root.armourySupported = a.supported
        root.armouryDefaults = a.defaults
        var v = a.values, r = a.ranges
        if (v.panel_overdrive !== undefined) root.panelOverdrive = v.panel_overdrive === 1
        if (v.gpu_mux_mode !== undefined) root.gpuMux = v.gpu_mux_mode === 0
        if (v.dgpu_disable !== undefined) root.dgpuDisable = v.dgpu_disable === 1
        if (v.ppt_pl1_spl !== undefined) root.pptPl1 = v.ppt_pl1_spl
        if (r.ppt_pl1_spl) { root.pptPl1Min = r.ppt_pl1_spl.min; root.pptPl1Max = r.ppt_pl1_spl.max }
        if (v.ppt_pl2_sppt !== undefined) root.pptPl2 = v.ppt_pl2_sppt
        if (r.ppt_pl2_sppt) { root.pptPl2Min = r.ppt_pl2_sppt.min; root.pptPl2Max = r.ppt_pl2_sppt.max }
        if (v.nv_dynamic_boost !== undefined) root.nvDynBoost = v.nv_dynamic_boost
        if (r.nv_dynamic_boost) { root.nvDynBoostMin = r.nv_dynamic_boost.min; root.nvDynBoostMax = r.nv_dynamic_boost.max }
        if (v.nv_temp_target !== undefined) root.nvTempTarget = v.nv_temp_target
        if (r.nv_temp_target) { root.nvTempTargetMin = r.nv_temp_target.min; root.nvTempTargetMax = r.nv_temp_target.max }
        if ((a.supported.gpuMux || a.supported.dgpuDisable) && !gpuQueueProc.running) gpuQueueProc.running = true
    } } }
    Process { id: gpuQueueProc; command: Model.gpuQueueCommand(); stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
        var q = Model.parseGpuQueue(text)
        root.queuedDgpu = q.dgpu_disable
        root.queuedMux = q.gpu_mux_mode
        // Rebooted out of Ultimate: finish the pending Eco switch.
        if (root.ecoPending && !root.gpuMux) { root.setEcoPending(false); root.setGpuMode("eco") }
    } } }
    Process { id: monitorProc; command: ["hyprctl", "-j", "monitors"]; stdout: StdioCollector { waitForEnd: true; onStreamFinished: { var m = Model.parseMonitors(text); if (m) root.monitor = m } } }
    Process { id: checkHyprmoncfg; command: ["which", "hyprmoncfg"]; onExited: function(ec) { root.hyprmoncfgAvailable = ec === 0; if (root.hyprmoncfgAvailable && !hyprmoncfgProc.running) hyprmoncfgProc.running = true } }
    // Re-read on every refresh: the active profile changes when monitors are
    // plugged or unplugged, and saving into a stale profile name would either
    // fail or overwrite the wrong one.
    Process { id: hyprmoncfgProc; command: ["hyprmoncfg", "status", "--json"]; stdout: StdioCollector { waitForEnd: true; onStreamFinished: {
        var s = Model.parseHyprmoncfgStatus(text)
        root.hyprmoncfgManaged = s.managed
        root.hyprmoncfgProfile = s.profile
    } } }
    Process {
        id: displayProc
        onExited: function(ec) {
            if (ec === 0 && root.hyprmoncfgManaged && root.hyprmoncfgProfile !== "" && !hyprmoncfgSaveProc.running) {
                hyprmoncfgSaveProc.command = ["hyprmoncfg", "save", root.hyprmoncfgProfile]
                hyprmoncfgSaveProc.running = true
                return
            }
            if (!monitorProc.running) monitorProc.running = true
        }
    }
    Process { id: hyprmoncfgSaveProc; onExited: function() { if (!monitorProc.running) monitorProc.running = true } }
    Process { id: sensorProc; command: Model.sensorCommand(); stdout: StdioCollector { waitForEnd: true; onStreamFinished: { root.sensors = Model.parseSensors(text) } } }
    Process { id: actionProc; onExited: function() { if (!profileProc.running) profileProc.running = true; if (!batteryProc.running) batteryProc.running = true; if (!ledProc.running) ledProc.running = true; if (root.supported.hasSlash && !slashStateProc.running) slashStateProc.running = true; if (!armouryProc.running) armouryProc.running = true; if (!monitorProc.running) monitorProc.running = true; root.refreshFanCurves() } }
    Timer { interval: root.refreshInterval; running: (root.opened || root.fanEditorOpen) && root.asusctlAvailable; repeat: true; onTriggered: root.refresh() }

    // Sensors run on their own, faster tick — the asusctl round-trip is much
    // heavier and its values barely move. Backs off while the panel is closed,
    // where the readings only feed the bar tooltip.
    Timer {
        interval: (root.opened || root.fanEditorOpen) ? 2000 : 20000
        running: root.asusctlAvailable
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!sensorProc.running) sensorProc.running = true
    }
}
