// Model.js — asusctl v6.x command wrappers and data parsing

// ============================================================
// Effect definitions
// ============================================================
// `auraName` matches the strings asusctl reports under "Supported Aura
// Modes:" (from `asusctl info --show-supported`) — used to hide effects the
// current hardware doesn't actually support, instead of listing all twelve
// regardless of model.
var effects = [
    { id: "static",        name: "Static",        auraName: "Static",       icon: "\u{F05A8}", params: ["color"],
      tip: "One steady colour across the keyboard." },
    { id: "breathe",       name: "Breathe",       auraName: "Breathe",      icon: "\u{F01C8}", params: ["color", "color2", "speed"],
      tip: "Fades slowly between two colours." },
    { id: "pulse",         name: "Pulse",         auraName: "Pulse",        icon: "\u{F04DA}", params: ["color"],
      tip: "Sharp on/off throb in one colour." },
    { id: "rainbow-cycle", name: "Rainbow Cycle", auraName: "RainbowCycle", icon: "\u{F0764}", params: ["speed"],
      tip: "Whole keyboard shifts through the spectrum together." },
    { id: "rainbow-wave",  name: "Rainbow Wave",  auraName: "RainbowWave",  icon: "\u{F053E}", params: ["speed", "direction"],
      tip: "Rainbow sweeps across the keys in one direction." },
    { id: "stars",         name: "Stars",         auraName: "Stars",        icon: "\u{F0165}", params: ["color", "color2", "speed"],
      tip: "Random keys twinkle between two colours." },
    { id: "rain",          name: "Rain",          auraName: "Rain",         icon: "\u{F0276}", params: ["speed"],
      tip: "Streaks fall down the keyboard." },
    { id: "highlight",     name: "Highlight",     auraName: "Highlight",    icon: "\u{F030D}", params: ["color", "speed"],
      tip: "Only the key you press lights up." },
    { id: "laser",         name: "Laser",         auraName: "Laser",        icon: "\u{F0330}", params: ["color", "speed"],
      tip: "A pressed key fires a beam across the row." },
    { id: "ripple",        name: "Ripple",        auraName: "Ripple",       icon: "\u{F053E}", params: ["color", "speed"],
      tip: "A pressed key sends rings outward." },
    { id: "comet",         name: "Comet",         auraName: "Comet",        icon: "\u{F0361}", params: ["color"],
      tip: "A lit streak runs across the keyboard and fades." },
    { id: "flash",         name: "Flash",         auraName: "Flash",        icon: "\u{F0192}", params: ["color"],
      tip: "Brief full-keyboard flashes." }
]

function supportedEffects(auraModes) {
    if (!auraModes || auraModes.length === 0) return effects
    return effects.filter(function(e) { return auraModes.indexOf(e.auraName) >= 0 })
}

var speeds = ["low", "med", "high"]
var speedLabels = { low: "Slow", med: "Medium", high: "Fast" }
var directions = ["up", "down", "left", "right"]

function buildAuraCommand(effectId, params) {
    var cmd = ["asusctl", "aura", "effect", effectId]
    var effect = null
    for (var i = 0; i < effects.length; i++) { if (effects[i].id === effectId) { effect = effects[i]; break } }
    if (!effect) return cmd
    for (var j = 0; j < effect.params.length; j++) {
        var p = effect.params[j], val = params[p]
        if (val === undefined || val === null || val === "") continue
        if (p === "color")  { cmd.push("--colour"); cmd.push(String(val)) }
        if (p === "color2") { cmd.push("--colour2"); cmd.push(String(val)) }
        if (p === "speed")  { cmd.push("--speed"); cmd.push(String(val)) }
        if (p === "direction") { cmd.push("--direction"); cmd.push(String(val)) }
    }
    return cmd
}

// ============================================================
// Profile
// ============================================================
function profileIcon(name) {
    var n = String(name || "").toLowerCase()
    if (n.indexOf("quiet") >= 0 || n.indexOf("silent") >= 0) return "\u{F032A}"
    if (n.indexOf("balanced") >= 0) return "\u{F029A}"
    if (n.indexOf("performance") >= 0 || n.indexOf("turbo") >= 0) return "\u{F04C5}"
    return "\u{F0244}"
}

// G-Helper tints each performance mode; the same three-colour language is
// reused here so the active profile reads at a glance from the bar icon
// and the mode buttons.
// Tooltip copy for the three throttle policies. Says what each one does to
// fans and power rather than restating its name.
function profileDescription(name) {
    var n = String(name || "").toLowerCase()
    if (n.indexOf("quiet") >= 0 || n.indexOf("silent") >= 0)
        return "Lowest power limits and fan speeds.\nQuietest and coolest, longest battery, slowest under load."
    if (n.indexOf("balanced") >= 0)
        return "Default policy. Power and fans scale with load.\nWhat you want for everyday use."
    if (n.indexOf("performance") >= 0 || n.indexOf("turbo") >= 0)
        return "Highest power limits and fan speeds.\nLoud and hot, but the best sustained performance."
    return "Set the platform throttle policy to " + name + "."
}

function profileColor(name) {
    var n = String(name || "").toLowerCase()
    if (n.indexOf("quiet") >= 0 || n.indexOf("silent") >= 0) return "#44aaff"
    if (n.indexOf("balanced") >= 0) return "#44cc66"
    if (n.indexOf("performance") >= 0 || n.indexOf("turbo") >= 0) return "#ff6644"
    return "#888888"
}

function profileLabel(name) {
    var n = String(name || "").toLowerCase()
    if (n.indexOf("quiet") >= 0 || n.indexOf("silent") >= 0) return "Quiet"
    if (n.indexOf("balanced") >= 0) return "Balanced"
    if (n.indexOf("performance") >= 0 || n.indexOf("turbo") >= 0) return "Performance"
    return name || "\u2014"
}

function parseCurrentProfile(raw) {
    var text = String(raw || "").trim()
    var idx = text.indexOf("Active profile:")
    if (idx >= 0) { var fl = text.substring(idx + 16).trim().split("\n")[0].trim(); if (fl) return fl }
    var lines = text.split("\n")
    if (lines.length > 0) { var parts = lines[0].trim().split(/\s+/); if (parts.length > 0) return parts[0] }
    return ""
}

function parseProfiles(raw) {
    var text = String(raw || "").trim()
    var r = { ac: "", battery: "" }
    var lines = text.split("\n")
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i].trim()
        if (l.indexOf("AC profile") >= 0) r.ac = l.replace("AC profile", "").trim()
        if (l.indexOf("Battery profile") >= 0) r.battery = l.replace("Battery profile", "").trim()
    }
    return r
}

function profileCommand(profile, onBattery) {
    return ["asusctl", "profile", "set", onBattery ? "--battery" : "--ac", profile]
}

// ============================================================
// Feature detection
// ============================================================
function parseSupportedFeatures(raw) {
    var text = String(raw || "")
    return {
        hasAura: text.indexOf("Aura") >= 0,
        hasFanCurve: text.indexOf("FanCurves") >= 0,
        // asusctl 6.x reports the charge limit as a platform property named
        // ChargeControlEndThreshold rather than anything containing "battery",
        // so matching only on the word hid the limit slider on models that do
        // support it.
        hasBattery: text.indexOf("ChargeControlEndThreshold") >= 0 || text.indexOf("battery") >= 0 || text.indexOf("Battery") >= 0,
        hasProfile: text.indexOf("Platform") >= 0,
        hasAniMe: text.indexOf("anime") >= 0,
        // Matched on the full interface name: "Slash" on its own also names
        // one of the ledbar's own animations, so the bare word would report a
        // ledbar on any machine whose output happens to mention it.
        hasSlash: text.indexOf("xyz.ljones.Slash") >= 0,
        auraModes: parseListSection(text, "Supported Aura Modes:")
    }
}

// Pulls a bracketed list section out of `asusctl info --show-supported`, e.g.
//   Supported Aura Modes:
//   [
//       Static,
//       Breathe,
//   ]
// -> ["Static", "Breathe"]
function parseListSection(text, header) {
    var idx = text.indexOf(header)
    if (idx < 0) return []
    var rest = text.substring(idx + header.length)
    var open = rest.indexOf("[")
    var close = rest.indexOf("]")
    if (open < 0 || close < 0 || close < open) return []
    return rest.substring(open + 1, close).split(",")
        .map(function(s) { return s.trim() })
        .filter(function(s) { return s.length > 0 })
}

// ============================================================
// Battery
// ============================================================
function parseBatteryInfo(raw) {
    var text = String(raw || "").trim()
    var r = { limit: 100 }
    var m = text.match(/(\d+)%/)
    if (m) r.limit = parseInt(m[1])
    return r
}

// ============================================================
// Fan curves — parse per-fan data from `asusctl fan-curve --get-enabled`
// and `asusctl fan-curve --mod-profile <name>`
// ============================================================
var FAN_TEMP_MIN = 20
var FAN_TEMP_MAX = 100

var FAN_POINT_ROLES = [
    { key: "idle", title: "Idle / Minimum", desc: "Baseline speed at low temperatures and idle" },
    { key: "light", title: "Light Load", desc: "Start of ramp-up during browsing or video" },
    { key: "warmup", title: "Warm-up", desc: "Transition from silent operation to active cooling" },
    { key: "medium", title: "Medium Load", desc: "Sustained everyday work and multitasking" },
    { key: "active", title: "Active Load", desc: "Heavy CPU/GPU tasks, builds, or light gaming" },
    { key: "high", title: "High Load", desc: "Intensive sustained load and gaming" },
    { key: "peak", title: "Peak Load", desc: "Near-maximum cooling before thermal limits" },
    { key: "critical", title: "Critical / Max", desc: "Thermal safety ceiling near throttling" }
]

// Curated 8-point presets (all monotonically non-decreasing in temp & speed).
// CPU curves target Ryzen/Intel ~95°C limit; GPU curves target ~87–88°C limit.
var FAN_CURVE_PRESETS = [
    {
        id: "macbook",
        label: "MacBook",
        desc: "Zero-RPM fanless up to ~58 °C, whisper-quiet entry, smooth surge-free ramp, full safety at throttling limit.",
        cpu: [
            { temp: 20, speed: 0 }, { temp: 45, speed: 0 }, { temp: 58, speed: 0 }, { temp: 64, speed: 16 },
            { temp: 72, speed: 28 }, { temp: 80, speed: 48 }, { temp: 88, speed: 74 }, { temp: 95, speed: 100 }
        ],
        gpu: [
            { temp: 20, speed: 0 }, { temp: 44, speed: 0 }, { temp: 56, speed: 0 }, { temp: 62, speed: 15 },
            { temp: 69, speed: 26 }, { temp: 76, speed: 46 }, { temp: 82, speed: 72 }, { temp: 88, speed: 100 }
        ],
        mid: [
            { temp: 20, speed: 0 }, { temp: 45, speed: 0 }, { temp: 58, speed: 0 }, { temp: 65, speed: 15 },
            { temp: 73, speed: 28 }, { temp: 81, speed: 48 }, { temp: 88, speed: 72 }, { temp: 95, speed: 95 }
        ]
    },
    {
        id: "silent",
        label: "Silent",
        desc: "Zero-RPM at idle and low noise ceiling even under load.",
        cpu: [
            { temp: 20, speed: 0 }, { temp: 42, speed: 0 }, { temp: 55, speed: 0 }, { temp: 62, speed: 14 },
            { temp: 70, speed: 22 }, { temp: 78, speed: 34 }, { temp: 86, speed: 52 }, { temp: 95, speed: 75 }
        ],
        gpu: [
            { temp: 20, speed: 0 }, { temp: 42, speed: 0 }, { temp: 54, speed: 0 }, { temp: 60, speed: 14 },
            { temp: 68, speed: 22 }, { temp: 75, speed: 35 }, { temp: 82, speed: 54 }, { temp: 88, speed: 78 }
        ],
        mid: [
            { temp: 20, speed: 0 }, { temp: 42, speed: 0 }, { temp: 55, speed: 0 }, { temp: 62, speed: 12 },
            { temp: 70, speed: 20 }, { temp: 78, speed: 32 }, { temp: 86, speed: 48 }, { temp: 95, speed: 70 }
        ]
    },
    {
        id: "balanced",
        label: "Balanced",
        desc: "Early gentle airflow for a cooler chassis with steady linear ramp.",
        cpu: [
            { temp: 20, speed: 0 }, { temp: 42, speed: 10 }, { temp: 50, speed: 18 }, { temp: 58, speed: 28 },
            { temp: 66, speed: 40 }, { temp: 74, speed: 56 }, { temp: 84, speed: 78 }, { temp: 94, speed: 100 }
        ],
        gpu: [
            { temp: 20, speed: 0 }, { temp: 40, speed: 10 }, { temp: 48, speed: 18 }, { temp: 56, speed: 28 },
            { temp: 64, speed: 42 }, { temp: 72, speed: 58 }, { temp: 80, speed: 80 }, { temp: 88, speed: 100 }
        ],
        mid: [
            { temp: 20, speed: 0 }, { temp: 42, speed: 10 }, { temp: 50, speed: 18 }, { temp: 58, speed: 26 },
            { temp: 66, speed: 38 }, { temp: 74, speed: 54 }, { temp: 84, speed: 75 }, { temp: 94, speed: 95 }
        ]
    },
    {
        id: "cooling",
        label: "Max Cooling",
        desc: "Aggressive early airflow for gaming, rendering, and sustained boost.",
        cpu: [
            { temp: 20, speed: 15 }, { temp: 40, speed: 25 }, { temp: 50, speed: 36 }, { temp: 58, speed: 48 },
            { temp: 66, speed: 62 }, { temp: 74, speed: 78 }, { temp: 82, speed: 92 }, { temp: 90, speed: 100 }
        ],
        gpu: [
            { temp: 20, speed: 15 }, { temp: 40, speed: 26 }, { temp: 48, speed: 38 }, { temp: 56, speed: 52 },
            { temp: 64, speed: 66 }, { temp: 72, speed: 82 }, { temp: 78, speed: 94 }, { temp: 84, speed: 100 }
        ],
        mid: [
            { temp: 20, speed: 15 }, { temp: 40, speed: 24 }, { temp: 50, speed: 35 }, { temp: 58, speed: 48 },
            { temp: 66, speed: 60 }, { temp: 74, speed: 76 }, { temp: 82, speed: 90 }, { temp: 90, speed: 100 }
        ]
    }
]

function fanPresetDef(id) {
    for (var i = 0; i < FAN_CURVE_PRESETS.length; i++) {
        if (FAN_CURVE_PRESETS[i].id === id) return FAN_CURVE_PRESETS[i]
    }
    return null
}

function fanPointsMatch(a, b) {
    if (!a || !b || a.length !== b.length || a.length === 0) return false
    for (var i = 0; i < a.length; i++) {
        if (Math.round(a[i].temp) !== Math.round(b[i].temp)) return false
        // Allow +-1% tolerance for 0-100% -> 0-255 PWM -> 0-100% round-trip rounding.
        if (Math.abs(Math.round(a[i].speed) - Math.round(b[i].speed)) > 1) return false
    }
    return true
}

function matchFanPreset(cpuPoints, gpuPoints, midPoints, hasMid) {
    for (var i = 0; i < FAN_CURVE_PRESETS.length; i++) {
        var p = FAN_CURVE_PRESETS[i]
        var cpuOk = fanPointsMatch(cpuPoints, p.cpu)
        var gpuOk = (!gpuPoints || gpuPoints.length === 0) ? true : fanPointsMatch(gpuPoints, p.gpu)
        var midOk = !hasMid ? true : fanPointsMatch(midPoints, p.mid)
        if (cpuOk && gpuOk && midOk) return p.id
    }
    return ""
}

function fanPointMeta(index, total) {
    var count = total > 0 ? total : FAN_POINT_ROLES.length
    var roleIdx = index
    if (count !== FAN_POINT_ROLES.length && count > 1) {
        roleIdx = Math.round(index * (FAN_POINT_ROLES.length - 1) / (count - 1))
    }
    var role = FAN_POINT_ROLES[clamp(roleIdx, 0, FAN_POINT_ROLES.length - 1)]
    return {
        index: index,
        code: "P" + (index + 1),
        key: role.key,
        title: role.title,
        desc: role.desc
    }
}

function parseNumberList(line, prefix) {
    return line.replace(prefix, "").replace(/[()]/g, "").split(",")
        .map(function(s) { return parseInt(s.trim()) })
        .filter(function(n) { return !isNaN(n) })
}

function parseFanCurves(raw) {
    var text = String(raw || "")
    var result = {
        cpuEnabled: false, gpuEnabled: false, midEnabled: false,
        hasMid: false, hasEnabled: false,
        cpuPoints: [], gpuPoints: [], midPoints: []
    }

    // Parse compact lines from `asusctl fan-curve --get-enabled`:
    //   "CPU: enabled: false, 20c:6%,44c:10%,..."
    var lines = text.split("\n")
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        var targets = [
            { prefix: "CPU:", enKey: "cpuEnabled", ptsKey: "cpuPoints", mid: false },
            { prefix: "GPU:", enKey: "gpuEnabled", ptsKey: "gpuPoints", mid: false },
            { prefix: "MID:", enKey: "midEnabled", ptsKey: "midPoints", mid: true }
        ]
        for (var ti = 0; ti < targets.length; ti++) {
            var t = targets[ti]
            if (line.indexOf(t.prefix) >= 0) {
                if (t.mid) result.hasMid = true
                result.hasEnabled = true
                result[t.enKey] = line.indexOf("enabled: true") >= 0
                var commaIdx = line.indexOf(",")
                if (commaIdx >= 0) {
                    result[t.ptsKey] = parseFanPoints(line.substring(commaIdx + 1).trim())
                }
            }
        }
    }

    // Parse detailed per-profile output from `asusctl fan-curve --mod-profile <name>`:
    //   fan: CPU,
    //   pwm: (17, 28, ...),
    //   temp: (20, 44, ...),
    //   enabled: false,
    var blockTargets = [
        { match: "fan: CPU", enKey: "cpuEnabled", ptsKey: "cpuPoints", mid: false },
        { match: "fan: GPU", enKey: "gpuEnabled", ptsKey: "gpuPoints", mid: false },
        { match: "fan: MID", enKey: "midEnabled", ptsKey: "midPoints", mid: true }
    ]
    for (var j = 0; j < lines.length; j++) {
        var ln = lines[j].trim()
        for (var bi = 0; bi < blockTargets.length; bi++) {
            var bt = blockTargets[bi]
            if (ln.indexOf(bt.match) >= 0) {
                if (bt.mid) result.hasMid = true
                var pwms = null, temps = null
                for (var k = j + 1; k < Math.min(j + 7, lines.length); k++) {
                    var sub = lines[k].trim()
                    if (sub.indexOf("),") === 0 || sub === ")") break
                    if (sub.indexOf("pwm:") >= 0) pwms = parseNumberList(sub, "pwm:")
                    else if (sub.indexOf("temp:") >= 0) temps = parseNumberList(sub, "temp:")
                    else if (sub.indexOf("enabled:") >= 0) {
                        result[bt.enKey] = sub.indexOf("true") >= 0
                        result.hasEnabled = true
                    }
                }
                if (pwms && temps) {
                    var pts = []
                    for (var m = 0; m < Math.min(pwms.length, temps.length); m++) {
                        pts.push({ temp: temps[m], speed: Math.round(pwms[m] / 255 * 100) })
                    }
                    result[bt.ptsKey] = pts
                }
            }
        }
    }

    return result
}

// Serializes curve points back into asusctl's --data format: "20c:6%,44c:10%,...".
function serializeFanPoints(points) {
    return points.map(function(p) { return Math.round(p.temp) + "c:" + Math.round(p.speed) + "%" }).join(",")
}

// Moves point[index] to a new temp/speed, clamped to [20..100]C / [0..100]%.
// Keeps point indices stable and enforces non-decreasing temp AND speed across
// the entire curve (pushing neighbors smoothly) because asusd rejects any curve
// where a later point has a lower temperature or lower PWM than an earlier one.
function moveFanPoint(points, index, temp, speed) {
    var pts = points.map(function(p) { return { temp: Math.round(p.temp), speed: Math.round(p.speed) } })
    if (index < 0 || index >= pts.length) return pts
    var newTemp = clamp(Math.round(temp), FAN_TEMP_MIN, FAN_TEMP_MAX)
    var newSpeed = clamp(Math.round(speed), 0, 100)
    pts[index].temp = newTemp
    pts[index].speed = newSpeed
    for (var i = index - 1; i >= 0; i--) {
        if (pts[i].temp > pts[i + 1].temp) pts[i].temp = pts[i + 1].temp
        if (pts[i].speed > pts[i + 1].speed) pts[i].speed = pts[i + 1].speed
    }
    for (var j = index + 1; j < pts.length; j++) {
        if (pts[j].temp < pts[j - 1].temp) pts[j].temp = pts[j - 1].temp
        if (pts[j].speed < pts[j - 1].speed) pts[j].speed = pts[j - 1].speed
    }
    return pts
}

// Linearly interpolates the target fan speed (%) at a given temperature.
function interpolateFanSpeed(points, temp) {
    if (!points || points.length === 0 || temp < 0) return -1
    if (temp <= points[0].temp) return points[0].speed
    var last = points[points.length - 1]
    if (temp >= last.temp) return last.speed
    for (var i = 1; i < points.length; i++) {
        var a = points[i - 1], b = points[i]
        if (temp <= b.temp) {
            if (b.temp === a.temp) return b.speed
            var t = (temp - a.temp) / (b.temp - a.temp)
            return Math.round(a.speed + (b.speed - a.speed) * t)
        }
    }
    return last.speed
}

// asusctl prints D-Bus failures ("Error: ...") and pre-dispatch diagnostics
// ("Version mismatch: ...", "Could not get asusd version: ...") and still
// exits with code 0.
function parseFanCurveError(stdout, stderr) {
    var combined = (String(stderr || "") + "\n" + String(stdout || "")).split("\n")
    for (var i = 0; i < combined.length; i++) {
        var line = combined[i].trim()
        if (line.indexOf("Error:") === 0) {
            return line.replace(/^Error:\s*(org\.freedesktop\.DBus\.Error\.Failed:\s*)?/, "").trim()
        }
        if (line.indexOf("Version mismatch:") === 0 || line.indexOf("Could not get asusd version:") === 0) {
            return line
        }
    }
    return ""
}

// Maps profile name to asusd's ThrottlePolicy enum
// (0=Balanced, 1=Performance, 2=Quiet, 3=LowPower, 4=Custom).
function fanProfileId(profile) {
    if (profile === "Balanced") return 0
    if (profile === "Performance") return 1
    if (profile === "Quiet") return 2
    if (profile === "LowPower") return 3
    if (profile === "Custom") return 4
    return -1
}

// `asusctl fan-curve --default` ignores --mod-profile on asusctl 6.x and always
// resets the currently active profile. Calling SetCurvesToDefaults over D-Bus
// resets the exact profile selected in the editor; unmapped profiles return null
// rather than risking resetting the wrong profile.
function resetFanCurvesCommand(profile) {
    var id = fanProfileId(profile)
    if (id >= 0) {
        return ["busctl", "call", "xyz.ljones.Asusd", "/xyz/ljones", "xyz.ljones.FanCurves", "SetCurvesToDefaults", "u", String(id)]
    }
    return null
}

function parseFanPoints(str) {
    var points = []
    var parts = str.split(/[,;\s]+/)
    for (var i = 0; i < parts.length; i++) {
        var p = parts[i].replace(/[c%]/g, "").trim()
        var kv = p.split(/[:\s]+/)
        if (kv.length >= 2) {
            var temp = parseInt(kv[0]), speed = parseInt(kv[1])
            if (!isNaN(temp) && !isNaN(speed)) points.push({ temp: temp, speed: speed })
        }
    }
    return points
}

// ============================================================
// Armoury / Firmware
// ============================================================
// Walks the whole `asusctl armoury list` output once and returns everything
// the panel needs about every attribute:
//
//   attr_name:
//     current: 28..[133]..135
//     default: 115
//
// -> supported.attr_name = true, values.attr_name = 133,
//    ranges.attr_name = {min:28,max:135}, defaults.attr_name = 115
//
// Toggles ("[(0),1]") land in values as 0/1 with no range. Doing this in one
// pass here keeps Panel.qml free of the per-attribute if-chain it used to
// carry, so adding an attribute is a one-line change at the call site.
function parseArmoury(raw) {
    var lines = String(raw || "").split("\n")
    var out = { supported: {}, values: {}, ranges: {}, defaults: {} }
    var cur = ""
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i].trim()
        if (l.length === 0 || l.indexOf(":") < 0) continue
        if (l.indexOf("Multiple") >= 0 || l.indexOf("devices") >= 0) continue

        if (l.indexOf("current:") === 0) {
            if (!cur) continue
            var p = parseArmouryValue(l.substring(8).trim())
            if (p) {
                out.values[cur] = p.value
                if (p.type === "range") out.ranges[cur] = { min: p.min, max: p.max }
            }
            continue
        }
        if (l.indexOf("default:") === 0) {
            if (!cur) continue
            var d = parseInt(l.substring(8).trim())
            if (!isNaN(d)) out.defaults[cur] = d
            continue
        }
        cur = l.replace(":", "").trim()
        out.supported[cur] = true
    }
    // Keep the legacy camelCase flags the panel's `visible:` bindings read.
    out.supported.panelOverdrive = !!out.supported["panel_overdrive"]
    out.supported.gpuMux         = !!out.supported["gpu_mux_mode"]
    out.supported.dgpuDisable    = !!out.supported["dgpu_disable"]
    out.supported.pptPl1         = !!out.supported["ppt_pl1_spl"]
    out.supported.pptPl2         = !!out.supported["ppt_pl2_sppt"]
    out.supported.nvDynBoost     = !!out.supported["nv_dynamic_boost"]
    out.supported.nvTempTarget   = !!out.supported["nv_temp_target"]
    return out
}

function parseArmouryValue(raw) {
    var text = String(raw || "").trim()
    // Range: "25..[115]..45" — checked first, since it also uses brackets.
    var rm = text.match(/(\d+)\.\.\[(\d+)\]\.\.(\d+)/)
    if (rm) return { type: "range", value: parseInt(rm[2]), min: parseInt(rm[1]), max: parseInt(rm[3]) }
    // Enum/toggle: "[(0),1]" or "[0,(1)]" — parentheses mark the *current*
    // option, and they can sit on any entry, so scan rather than assuming the
    // first one is selected (assuming that made every toggle read as "off").
    var tm = text.match(/^\[(.+)\]$/)
    if (tm) {
        var opts = tm[1].split(",").map(function(s) { return s.trim() })
        for (var i = 0; i < opts.length; i++) {
            var pm = opts[i].match(/^\((\d+)\)$/)
            if (pm) return { type: "toggle", value: parseInt(pm[1]) }
        }
    }
    return null
}

// ============================================================
// LED brightness
// ============================================================
function parseLedBrightness(raw) {
    var text = String(raw || "").trim().toLowerCase()
    if (text.indexOf("off") >= 0) return "off"
    if (text.indexOf("high") >= 0) return "high"
    if (text.indexOf("med") >= 0) return "med"
    if (text.indexOf("low") >= 0) return "low"
    return "off"
}

// ============================================================
// Slash ledbar (the lid LED strip on Zephyrus and some Strix models)
// ============================================================
// The animation list is read from asusctl itself (`asusctl slash list`)
// rather than hardcoded, because a name's *position* in that list is the value
// asusd reports for the active mode. Reading both from the same source keeps
// the name -> index mapping correct on an asusctl that adds an animation.
//
// slashModeInfo is presentation only: an icon, a sentence of tooltip copy, and
// which preview animation to draw. A mode asusctl reports that is missing here
// still appears in the grid, with a neutral icon and a steady preview.
//
// PROVENANCE. The firmware animates the bar entirely on its own — after a mode
// is set, asusd sends nothing further (measured: zero CPU while an animation
// runs), no LED device appears in sysfs, and the Slash D-Bus interface carries
// only mode/brightness/interval/enabled. So the real frames cannot be read
// back from anywhere, and every shape below is either confirmed by watching
// the hardware or inferred from the mode's name.
//
//   confirmed — watched on the bar, or read frame by frame off an ASUS
//   animation capture:
//     Static, BitStream, Phantom, Interfacing, Flow, Spectrum, Ramp,
//     GameOver, Hazard
//   inferred from the name only, NOT yet checked (marked `guess: true`):
//     Bounce, Slash, Loading, Transmission, Flux, Start, Buzzer
//
// Guessing badly is not hypothetical, and it has been wrong every single time
// it was checked: Flow was written as a travelling wave when the bar actually
// runs two points in from the ends; Spectrum was missing the wipe it opens
// with; GameOver was three full-bar flashes when the real thing is a symmetric
// ends-then-middle sequence; Hazard was alternating blocks when bands actually
// spread outwards from the centre. Keep the flag honest — drop `guess` from an
// entry when, and only when, someone has watched that mode run.
var slashModeInfo = {
    Static:       { icon: "\u{F05A8}", anim: "static",   tip: "The bar sits lit at a steady level." },
    Bounce:       { icon: "\u{F0361}", anim: "bounce", guess: true,   tip: "A lit block runs to one end of the bar and back." },
    Slash:        { icon: "\u{F0330}", anim: "sweep", guess: true,    tip: "A bright slash sweeps across the bar and repeats." },
    Loading:      { icon: "\u{F0764}", anim: "fill", guess: true,     tip: "The bar fills from one end, then starts over." },
    BitStream:    { icon: "\u{F0244}", anim: "bits",     tip: "Scattered segments flicker like scrolling data." },
    Transmission: { icon: "\u{F035B}", anim: "burst", guess: true,    tip: "Blocks of segments pulse in bursts." },
    Flow:         { icon: "\u{F0276}", anim: "converge", tip: "Two points run in from the ends, meet in the middle,\nthen head back out." },
    Flux:         { icon: "\u{F01C8}", anim: "breathe", guess: true,  tip: "The whole bar breathes up and down." },
    Phantom:      { icon: "\u{F032A}", anim: "phantom",  tip: "A soft, wide glow drifts back and forth." },
    Spectrum:     { icon: "\u{F053E}", anim: "spectrum", tip: "Wipes down from the top, then a bright band cycles\nalong the whole bar." },
    Hazard:       { icon: "\u{F0192}", anim: "hazard",   tip: "Bands spread outwards from the middle to both ends,\nwith a flash partway through." },
    Interfacing:  { icon: "\u{F029A}", anim: "flicker",  tip: "Rapid, restless flicker across the segments." },
    Ramp:         { icon: "\u{F04C5}", anim: "ramp",     tip: "A brightness ramp slides up the bar and restarts." },
    GameOver:     { icon: "\u{F030D}", anim: "gameover", tip: "Ends light up and hold, the middle takes over, then the\nwhole bar flashes and settles." },
    Start:        { icon: "\u{F0709}", anim: "sweep", guess: true,    tip: "A single sweep, then the bar settles." },
    Buzzer:       { icon: "\u{F04DA}", anim: "strobe", guess: true,   tip: "Fast full-bar strobe." }
}

function slashModeDef(name) {
    var n = String(name || "")
    var i = slashModeInfo[n]
    if (i) return { name: n, icon: i.icon, anim: i.anim, guess: !!i.guess,
                    // Said out loud in the tooltip rather than kept as a code
                    // comment: an unchecked preview that presents itself as
                    // fact is worse than no preview at all.
                    tip: i.tip + (i.guess ? "\n\n(Preview approximate — not yet checked against the bar.)" : "") }
    return { name: n, icon: "\u{F0244}", anim: "static", guess: true,
             tip: n + "\nReported by asusctl; this panel has no description for it yet." }
}

// asusctl 6.3.9 changed the slash CLI from flags on the bare `slash` command
// to subcommands (`list`/`get`/`set`) — these build the new argv.
function slashListCommand() { return ["asusctl", "slash", "list"] }

// `asusctl slash list` prints one name per line (quoted on older asusctl).
// Anything that is not a bare identifier (a header, an error, a stray blank)
// is dropped, so a failed call yields an empty list rather than a grid of
// garbage.
function parseSlashModes(raw) {
    var out = []
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        var l = lines[i].trim().replace(/,$/, "").replace(/^"/, "").replace(/"$/, "").trim()
        if (!/^[A-Za-z][A-Za-z0-9]*$/.test(l)) continue
        out.push(l)
    }
    return out
}

// asusctl 6.4 added a real `slash get`, which reports the mode by name and
// no longer goes stale the way the old D-Bus .Mode property did on asusd
// 6.3.8 — so the state read no longer needs the busctl DeviceState workaround
// that used to live here.
function slashStateCommand() { return ["asusctl", "slash", "get"] }

// "Slash LED: disabled\nBrightness: 255\nInterval: 0\nMode: BitStream\n..."
// `modes` (the `slash list` order) turns the mode name into the index
// Panel.qml keys slashModeIndex off. `available` stays false when the call
// produced nothing, which is how a laptop with no ledbar — or an asusd too
// old to expose it — is told apart from one that is simply switched off.
function parseSlashState(raw, modes) {
    var r = { available: false, enabled: false, brightness: 255, interval: 0, mode: -1 }
    var text = String(raw || "")
    if (text.indexOf("Slash LED:") < 0) return r
    r.available = true
    r.enabled = /Slash LED:\s*enabled/i.test(text)
    var b = text.match(/Brightness:\s*(\d+)/); if (b) r.brightness = clamp(parseInt(b[1]), 0, 255)
    var iv = text.match(/Interval:\s*(\d+)/); if (iv) r.interval = clamp(parseInt(iv[1]), 0, 5)
    var m = text.match(/Mode:\s*(\S+)/)
    if (m && Array.isArray(modes)) r.mode = modes.indexOf(m[1])
    return r
}

function slashModeCommand(name) { return ["asusctl", "slash", "set", "--mode", String(name)] }
function slashEnableCommand(on) { return ["asusctl", "slash", "set", on ? "--enable" : "--disable"] }
function slashBrightnessCommand(v) { return ["asusctl", "slash", "set", "--brightness", String(clamp(Math.round(v), 0, 255))] }
function slashIntervalCommand(v) { return ["asusctl", "slash", "set", "--interval", String(clamp(Math.round(v), 0, 5))] }

// ---------------------------------------------------------------- preview
// Deterministic pseudo-noise. The flicker animations need scatter that holds
// still between repaints of the same frame — Math.random() would re-roll on
// every paint and turn them into uniform mush.
function slashNoise(i, step) {
    var v = Math.sin(i * 12.9898 + step * 78.233) * 43758.5453
    return v - Math.floor(v)
}

// One frame of the preview strip: `n` segment brightnesses in [0,1] for
// animation `anim` at loop position `phase`.
//
// ORIENTATION: index 0 (the left end of the strip) is the BOTTOM of the
// physical ledbar, and index n-1 (the right end) is the TOP. Every travelling
// animation here is written against that mapping, so a preview running left to
// right is running bottom to top on the lid. Getting this backwards is the
// easiest way to make a correct animation look wrong.
//
// These are stylised impressions, not the firmware's real frames — asusd
// exposes no way to read those back. They exist so the grid can be picked from
// by eye instead of by guessing what "Interfacing" means. Where a mode below
// carries a note, it is because the shape was corrected against the real
// ledbar rather than guessed.
function slashPreviewLevels(anim, phase, n) {
    var p = phase - Math.floor(phase)
    var out = []
    for (var i = 0; i < n; i++) {
        var x = n > 1 ? i / (n - 1) : 0
        var v = 0
        if (anim === "bounce") {
            var head = p < 0.5 ? p * 2 : (1 - p) * 2
            v = 1 - Math.abs(x - head) / 0.16
        } else if (anim === "sweep") {
            // Bright head with a tail trailing behind it, wrapping at the end.
            var tail = (p - x + 1) % 1
            v = tail < 0.3 ? 1 - tail / 0.3 : 0
        } else if (anim === "fill") {
            v = x <= p ? 1 : 0.06
        } else if (anim === "bits") {
            v = slashNoise(i, Math.floor(p * 12)) > 0.55 ? 1 : 0.06
        } else if (anim === "flicker") {
            v = slashNoise(i, Math.floor(p * 24)) > 0.35 ? 1 : 0.04
        } else if (anim === "burst") {
            v = slashNoise(Math.floor(i / 3), Math.floor(p * 8)) > 0.4 ? 1 : 0.06
        } else if (anim === "converge") {
            // Flow. Not a travelling wave: on the real bar two points run in
            // from both ends, meet in the middle, and run back out.
            var t = p < 0.5 ? p * 2 : (1 - p) * 2
            var lo = t * 0.5, hi = 1 - t * 0.5
            v = Math.max(1 - Math.abs(x - lo) / 0.16, 1 - Math.abs(x - hi) / 0.16)
        } else if (anim === "breathe") {
            v = 0.15 + 0.85 * (0.5 + 0.5 * Math.sin(p * 2 * Math.PI))
        } else if (anim === "phantom") {
            var soft = p < 0.5 ? p * 2 : (1 - p) * 2
            v = 1 - Math.abs(x - soft) / 0.5
        } else if (anim === "spectrum") {
            // Two beats. The first was missing entirely: the real effect opens
            // with a wipe down from the top of the bar and only then settles
            // into the cycling band. Top is the right-hand end, so the wipe
            // fills from x = 1 downwards.
            if (p < 0.4) {
                var head = 1 - p / 0.4
                v = x >= head ? 1 : 0.06
            } else {
                var q = (p - 0.4) / 0.6
                v = 0.35 + 0.65 * (0.5 + 0.5 * Math.cos((x - q) * 2 * Math.PI))
            }
        } else if (anim === "hazard") {
            // Read off an ASUS animation capture. Not the alternating blocks
            // the name suggests: bands are born at the middle and migrate out
            // to both ends, mirrored about the centre, with a full-bar flash
            // partway through and dark stretches at each end of the cycle.
            var d = Math.abs(x - 0.5) * 2
            if (p < 0.20 || p > 0.88) v = 0.05
            else if (p > 0.55 && p < 0.62) v = 1
            else {
                var band = (d - (p - 0.20) * 1.5 + 4) % 0.42
                v = band < 0.14 ? 1 : 0.05
            }
        } else if (anim === "ramp") {
            // Ramp climbs towards the top and drops back. A bare sawtooth put
            // the reset as a hard edge mid-bar, which read as a glitch rather
            // than as the ramp restarting; the short fall-off softens it.
            var r = (x - p + 1) % 1
            v = r < 0.9 ? r / 0.9 : (1 - r) / 0.1
        } else if (anim === "gameover") {
            // Read frame by frame off an ASUS animation capture. Nothing like
            // the full-bar flashing the name suggests: it stays symmetric
            // about the middle throughout and runs in beats — the outer
            // quarters light and hold, the middle then takes over, the whole
            // bar joins, and it blinks down to a stub before settling full.
            var outer = x < 0.28 || x > 0.72
            var inner = x >= 0.25 && x <= 0.75
            if (p < 0.07)      v = 0.05
            else if (p < 0.45) v = outer ? 1 : 0.05
            else if (p < 0.63) v = inner ? 1 : 0.05
            else if (p < 0.72) v = 1
            else if (p < 0.76) v = (x > 0.42 && x < 0.58) ? 1 : 0.05
            else if (p < 0.80) v = 0.05
            else               v = 1
        } else if (anim === "strobe") {
            v = (Math.floor(p * 20) % 2) === 0 ? 1 : 0.05
        } else {
            v = 1
        }
        out.push(clamp(v, 0, 1))
    }
    return out
}

// ============================================================
// CPU boost (optional root helper in boost/, see README)
// ============================================================
var boostHelper = "/usr/local/bin/omarchy-asus-boost"

// Reading needs no root, so the toggle shows the real state even before the
// helper is installed. Prints "intel 0|1" (no_turbo, 1 = boost off),
// "cpufreq 0|1" (boost, 1 = boost on) or "none", then "helper" if installed.
function boostStatusCommand() {
    return ["sh", "-c",
        'a=/sys/devices/system/cpu/intel_pstate/no_turbo; b=/sys/devices/system/cpu/cpufreq/boost; ' +
        'if [ -r "$a" ]; then echo "intel $(cat "$a")"; elif [ -r "$b" ]; then echo "cpufreq $(cat "$b")"; else echo none; fi; ' +
        '[ -x "$1" ] && echo helper; true', "sh", boostHelper]
}

function parseBoostState(raw) {
    var text = String(raw || "")
    var r = { available: false, enabled: true, helper: /^helper$/m.test(text) }
    var m = text.match(/^(intel|cpufreq) ([01])$/m)
    if (!m) return r
    r.available = true
    r.enabled = m[1] === "intel" ? m[2] === "0" : m[2] === "1"
    return r
}

// pkexec runs the root-owned helper; the polkit action allows the active
// local session without a password. Only "on"/"off" are ever sent.
// "" on success, otherwise a message for the panel: a failed boost change must
// be visible, never swallowed. pkexec exits 126 when the auth dialog was
// dismissed and 127 when not authorised.
function boostErrorText(code, stderr) {
    if (code === 0) return ""
    var why = String(stderr || "").trim().split("\n").pop()
    if (code === 126) return "CPU boost not changed: authentication was dismissed."
    if (code === 127) return "CPU boost not changed: not authorised (re-run boost/install.sh)."
    return "CPU boost change failed (exit " + code + ")" + (why ? ": " + why : ".")
}
function boostCommand(on) { return ["pkexec", boostHelper, on ? "on" : "off"] }

// ============================================================
// Color helpers
// ============================================================
function rgbToHex(r, g, b) {
    var rh = Math.max(0, Math.min(255, Math.round(r))).toString(16)
    var gh = Math.max(0, Math.min(255, Math.round(g))).toString(16)
    var bh = Math.max(0, Math.min(255, Math.round(b))).toString(16)
    if (rh.length < 2) rh = "0" + rh
    if (gh.length < 2) gh = "0" + gh
    if (bh.length < 2) bh = "0" + bh
    return rh + gh + bh
}

function hexToRgb(hex) {
    var h = String(hex).replace("#", "")
    if (h.length === 3) h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2]
    if (h.length !== 6) return { r: 255, g: 255, b: 255 }
    return { r: parseInt(h.substring(0, 2), 16) || 0, g: parseInt(h.substring(2, 4), 16) || 0, b: parseInt(h.substring(4, 6), 16) || 0 }
}

var presetColors = [
    { name: "Red",    hex: "ff0000" }, { name: "Orange", hex: "ff8800" },
    { name: "Yellow", hex: "ffff00" }, { name: "Green",  hex: "00ff00" },
    { name: "Cyan",   hex: "00ffff" }, { name: "Blue",   hex: "0088ff" },
    { name: "Purple", hex: "aa00ff" }, { name: "Pink",   hex: "ff00ff" },
    { name: "White",  hex: "ffffff" }, { name: "Warm",   hex: "ffaa44" },
    { name: "Ice",    hex: "44ccff" }, { name: "Lime",   hex: "88ff00" }
]

// ============================================================
// Live sensors
// ============================================================
// One shell round-trip per tick instead of a Process per reading. hwmon
// indices are not stable across boots, so chips are matched by their `name`
// file rather than a hardcoded hwmonN path. Reading PCI runtime_status does
// not wake a suspended dGPU; nvidia-smi is only queried when the card is
// already active, since querying it unconditionally can wake the card.
var sensorScript =
    'for h in /sys/class/hwmon/*; do n=$(cat "$h/name" 2>/dev/null); case "$n" in ' +
    'coretemp|k10temp|zenpower) echo "cpu_temp=$(cat "$h/temp1_input" 2>/dev/null)";; ' +
    'asus) echo "fan_cpu=$(cat "$h/fan1_input" 2>/dev/null)"; echo "fan_gpu=$(cat "$h/fan2_input" 2>/dev/null)";; ' +
    'esac; done; ' +
    'for b in /sys/class/power_supply/BAT*; do [ -d "$b" ] || continue; ' +
    'echo "bat_pct=$(cat $b/capacity 2>/dev/null)"; ' +
    'echo "bat_status=$(cat $b/status 2>/dev/null)"; ' +
    'echo "bat_power=$(cat $b/power_now 2>/dev/null)"; break; done; ' +
    'g=""; for d in /sys/bus/pci/devices/*; do ' +
    '[ "$(cat "$d/vendor" 2>/dev/null)" = "0x10de" ] || continue; ' +
    'case "$(cat "$d/class" 2>/dev/null)" in 0x03*) g="$d"; break;; esac; done; ' +
    'if [ -n "$g" ]; then s=$(cat "$g/power/runtime_status" 2>/dev/null); echo "gpu_runtime=$s"; ' +
    'if [ "$s" = "active" ] && command -v nvidia-smi >/dev/null 2>&1; then ' +
    'nvidia-smi --query-gpu=temperature.gpu,power.draw,utilization.gpu --format=csv,noheader,nounits 2>/dev/null ' +
    '| head -1 | tr -d " " | { IFS=, read t p u; echo "gpu_temp=$t"; echo "gpu_power=$p"; echo "gpu_util=$u"; }; fi; fi'

function sensorCommand() { return ["sh", "-c", sensorScript] }

// -1 means "not reported" throughout; callers hide the tile rather than
// printing a bogus zero.
function parseSensors(raw) {
    var r = { cpuTemp: -1, gpuTemp: -1, gpuPower: -1, gpuUtil: -1, gpuRuntime: "", fanCpu: -1, fanGpu: -1, batPct: -1, batStatus: "", batPower: -1 }
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        var eq = lines[i].indexOf("=")
        if (eq < 0) continue
        var k = lines[i].substring(0, eq).trim(), v = lines[i].substring(eq + 1).trim()
        if (v === "") continue
        var n = parseFloat(v)
        if (k === "cpu_temp" && !isNaN(n)) r.cpuTemp = Math.round(n / 1000)
        else if (k === "gpu_temp" && !isNaN(n)) r.gpuTemp = Math.round(n)
        else if (k === "gpu_power" && !isNaN(n)) r.gpuPower = Math.round(n)
        else if (k === "gpu_util" && !isNaN(n)) r.gpuUtil = Math.round(n)
        else if (k === "gpu_runtime") r.gpuRuntime = v
        else if (k === "fan_cpu" && !isNaN(n)) r.fanCpu = Math.round(n)
        else if (k === "fan_gpu" && !isNaN(n)) r.fanGpu = Math.round(n)
        else if (k === "bat_pct" && !isNaN(n)) r.batPct = Math.round(n)
        else if (k === "bat_power" && !isNaN(n)) r.batPower = n / 1000000
        else if (k === "bat_status") r.batStatus = v
    }
    return r
}

// Cool -> hot ramp shared by every temperature readout.
function tempColor(c) {
    if (c < 0) return "#888888"
    if (c >= 90) return "#ff4444"
    if (c >= 80) return "#ff8844"
    if (c >= 65) return "#ffcc44"
    return "#44cc66"
}

function fmtTemp(c) { return c < 0 ? "—" : c + "°C" }
function fmtRpm(r) { return r < 0 ? "—" : (r === 0 ? "off" : r + " rpm") }
function fmtWatts(w) { return w < 0 ? "—" : (Math.round(w * 10) / 10) + " W" }

// ============================================================
// GPU mode (G-Helper's Eco / Standard / Ultimate)
// ============================================================
// asusctl has no single "gpu mode" knob, so the three modes are expressed as
// the pair of armoury attributes G-Helper drives on Windows:
//   Eco      dGPU powered down, iGPU drives the panel
//   Standard hybrid / Optimus, dGPU available on demand
//   Ultimate MUX hands the panel straight to the dGPU (reboot required)
// `mux` is the raw gpu_mux_mode value: the kernel uses 0 = discrete (dGPU
// drives the panel), 1 = hybrid/Optimus.
var gpuModes = [
    { id: "eco",      name: "Eco",      icon: "\u{F06C0}", desc: "iGPU only, dGPU off",  mux: 1, dgpuDisable: 1, reboot: false,
      tip: "Powers the discrete GPU down completely.\nBest battery life; games and CUDA will not see a dGPU." },
    { id: "standard", name: "Standard", icon: "\u{F035B}", desc: "Hybrid (Optimus)",     mux: 1, dgpuDisable: 0, reboot: false,
      tip: "Hybrid graphics. The iGPU drives the screen and the\ndiscrete GPU wakes on demand. The normal setting." },
    { id: "ultimate", name: "Ultimate", icon: "\u{F04C5}", desc: "dGPU direct — needs reboot", mux: 0, dgpuDisable: 0, reboot: true,
      tip: "MUX switch: the discrete GPU drives the internal panel\ndirectly. Fastest for games, costs battery life.\nTakes effect after a reboot." }
]

// Tooltip copy for the firmware attributes on the Advanced tab. Keyed by the
// asusctl armoury attribute name.
var armouryTips = {
    ppt_pl1_spl: "Sustained CPU power limit (PL1).\nThe wattage the CPU settles at under a long load.",
    ppt_pl2_sppt: "Short-burst CPU power limit (PL2).\nThe wattage the CPU may pull briefly before dropping to PL1.",
    nv_dynamic_boost: "NVIDIA Dynamic Boost.\nExtra watts the GPU may borrow from the CPU's budget when the CPU is idle.",
    nv_temp_target: "GPU temperature target.\nThe GPU throttles itself to stay at or below this. Lower is cooler and quieter, and slower.",
    panel_overdrive: "Speeds up pixel transitions to cut ghosting at high refresh rates.\nCan cause slight overshoot artefacts on some panels."
}

function gpuModeId(mux, dgpuDisabled) {
    if (mux) return "ultimate"
    return dgpuDisabled ? "eco" : "standard"
}

// asusd 6.4+ holds GPU writes in QueuedGpuValue until reboot. One busctl
// call per attribute, printed as "<name> i <value>"; -1 means nothing queued.
function gpuQueueCommand() {
    var get = "busctl get-property xyz.ljones.Asusd /xyz/ljones/asus_armoury/$a xyz.ljones.AsusArmoury QueuedGpuValue"
    return ["sh", "-c", "for a in dgpu_disable gpu_mux_mode; do printf '%s ' $a; " + get + " 2>/dev/null || echo; done"]
}

function parseGpuQueue(raw) {
    var out = { dgpu_disable: -1, gpu_mux_mode: -1 }
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        var m = lines[i].trim().match(/^(\w+) i (-?\d+)$/)
        if (m && out[m[1]] !== undefined) out[m[1]] = parseInt(m[2])
    }
    return out
}

function gpuModeDef(id) {
    for (var i = 0; i < gpuModes.length; i++) if (gpuModes[i].id === id) return gpuModes[i]
    return gpuModes[1]
}

// ============================================================
// Display (G-Helper's 60Hz / max-Hz screen toggle)
// ============================================================
// Picks the built-in panel (eDP-*) when present — the refresh toggle is a
// laptop-screen feature, and on a docked machine the focused monitor is
// usually the external one. Falls back to the focused monitor otherwise.
function parseMonitors(rawJson) {
    var list
    try { list = JSON.parse(String(rawJson || "[]")) } catch (e) { return null }
    if (!Array.isArray(list) || list.length === 0) return null
    var m = null
    for (var i = 0; i < list.length; i++) if (String(list[i].name || "").indexOf("eDP") === 0) { m = list[i]; break }
    if (!m) for (var j = 0; j < list.length; j++) if (list[j].focused) { m = list[j]; break }
    if (!m) m = list[0]

    // availableModes entries look like "1920x1080@144.00Hz"; keep only the
    // rates offered at the resolution currently in use, deduped and sorted.
    var res = m.width + "x" + m.height
    var rates = [], seen = {}
    var modes = Array.isArray(m.availableModes) ? m.availableModes : []
    for (var k = 0; k < modes.length; k++) {
        var parts = String(modes[k]).split("@")
        if (parts.length !== 2 || parts[0] !== res) continue
        var hz = Math.round(parseFloat(parts[1]))
        if (isNaN(hz) || seen[hz]) continue
        seen[hz] = true
        rates.push(hz)
    }
    rates.sort(function(a, b) { return a - b })
    return {
        name: m.name, width: m.width, height: m.height,
        x: m.x, y: m.y, scale: m.scale,
        rate: Math.round(m.refreshRate), rates: rates
    }
}

// hyprmoncfg (a third-party monitor-profile daemon, not part of Omarchy) takes
// ownership of monitor config where it is installed: its daemon re-applies the
// active saved profile a few seconds after any runtime change, so a plain
// hl.monitor call silently snaps back. Where it is running, the new mode has to
// be saved into that profile as well — see setRefreshRate in Panel.qml.
function parseHyprmoncfgStatus(raw) {
    var r = { managed: false, profile: "" }
    var d
    try { d = JSON.parse(String(raw || "{}")) } catch (e) { return r }
    r.managed = !!(d && d.daemon && d.daemon.running)
    if (d && d.active_profile && d.active_profile.name) r.profile = String(d.active_profile.name)
    // A running daemon with no active profile has nothing to save back into,
    // so treat that as unmanaged rather than issuing a `save ""`.
    if (r.profile === "") r.managed = false
    return r
}

// Hyprland 0.56 parses its config as Lua, and `hyprctl keyword monitor`
// against it fails outright with "keyword can't work with non-legacy parsers.
// Use eval." — so the mode change goes through the Lua monitor API instead,
// the same call omarchy-hyprland-monitor-scaling uses.
//
// Position and scale are repeated explicitly: hl.monitor replaces the whole
// rule, so omitting them would reset the monitor's placement and scaling while
// changing only the rate.
function monitorCommand(mon, hz) {
    return ["hyprctl", "eval",
            'hl.monitor({ output = "' + mon.name + '"' +
            ', mode = "' + mon.width + "x" + mon.height + "@" + hz + '"' +
            ', position = "' + mon.x + "x" + mon.y + '"' +
            ", scale = " + mon.scale + " })"]
}

// ============================================================
// Index helpers
// ============================================================
function clampIndex(i, l) { return l <= 0 ? 0 : Math.max(0, Math.min(l - 1, i)) }
function selectProfileIndex(i, d, p) { var v = Array.isArray(p) ? p : []; return v.length === 0 ? 0 : clampIndex(i + d, v.length) }
function clamp(v, mn, mx) { return Math.max(mn, Math.min(mx, v)) }
