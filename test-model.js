// Regression checks for Model.js — run with `node test-model.js`.
//
// Model.js is plain ES5 loaded by QML, so it can be evaluated directly here.
// The fixtures are verbatim output from asusctl 6.3.8 / hyprctl / the sensor
// script on a TUF Gaming F15 (FX507VV); every parser in Model.js reads real
// tool output, so the only useful test is against real tool output.

const fs = require("fs")
const vm = require("vm")
const assert = require("assert")
const path = require("path")

const M = {}
vm.createContext(M)
vm.runInContext(fs.readFileSync(path.join(__dirname, "Model.js"), "utf8"), M)

// Store profile changes for the power source currently in use.
assert.deepEqual(M.profileCommand("Performance", false), ["asusctl", "profile", "set", "--ac", "Performance"])
assert.deepEqual(M.profileCommand("Quiet", true), ["asusctl", "profile", "set", "--battery", "Quiet"])

// ---------------------------------------------------------------- armoury
const ARMOURY = `Multiple asusd interfaces devices found
charge_mode:
  current: [0,1,2]

dgpu_disable:
  current: [(0),1]

gpu_mux_mode:
  current: [(0),1]

nv_dynamic_boost:
  current: 5..[25]..25
  default: 25

nv_temp_target:
  current: 75..[87]..87
  default: 87

panel_overdrive:
  current: [(0),1]

ppt_pl1_spl:
  current: 28..[133]..135
  default: 115

ppt_pl2_sppt:
  current: 28..[135]..135
  default: 135
`

const a = M.parseArmoury(ARMOURY)
assert.equal(a.supported.pptPl1, true)
assert.equal(a.supported.nvTempTarget, true)
assert.equal(a.supported.panelOverdrive, true)
assert.equal(a.values.ppt_pl1_spl, 133)
assert.deepEqual(a.ranges.ppt_pl1_spl, { min: 28, max: 135 })
assert.equal(a.defaults.ppt_pl1_spl, 115)
assert.equal(a.values.gpu_mux_mode, 0)
// "Multiple asusd interfaces devices found" must not be read as an attribute.
assert.equal(a.supported["Multiple asusd interfaces devices found"], undefined)

// The current option is whichever one is parenthesised — matching only the
// first entry made every toggle read as "off" no matter its real state.
assert.equal(M.parseArmouryValue("[(0),1]").value, 0)
assert.equal(M.parseArmouryValue("[0,(1)]").value, 1)
assert.equal(M.parseArmouryValue("[0,1,2]"), null)

// ---------------------------------------------------------------- sensors
const SENSORS = `cpu_temp=63000
fan_cpu=3000
fan_gpu=3100
bat_pct=99
bat_status=Charging
bat_power=8627000
gpu_temp=51
gpu_power=6.66
gpu_util=15
gpu_runtime=active
`
const s = M.parseSensors(SENSORS)
assert.equal(s.cpuTemp, 63)      // millidegrees -> C
assert.equal(s.fanCpu, 3000)
assert.equal(s.gpuTemp, 51)
assert.equal(s.gpuPower, 7)
assert.equal(s.gpuRuntime, "active")
assert.equal(s.batPct, 99)
assert.equal(s.batStatus, "Charging")
assert.ok(Math.abs(s.batPower - 8.627) < 0.001)  // microwatts -> W

// Missing hardware reports nothing rather than a misleading zero.
const empty = M.parseSensors("")
assert.equal(empty.cpuTemp, -1)
assert.equal(empty.gpuTemp, -1)
assert.equal(empty.gpuRuntime, "")
assert.equal(M.fmtTemp(-1), "—")
assert.equal(M.fmtRpm(0), "off")

// A suspended dGPU reports its runtime state without nvidia-smi telemetry.
const sleeping = M.parseSensors("gpu_runtime=suspended\n")
assert.equal(sleeping.gpuRuntime, "suspended")
assert.equal(sleeping.gpuTemp, -1)
assert.equal(sleeping.gpuPower, -1)

// ---------------------------------------------------------------- display
const MONITORS = JSON.stringify([
    { name: "HDMI-A-1", focused: true, width: 1920, height: 1080, refreshRate: 74.973, x: 0, y: 0, scale: 1.25,
      availableModes: ["1920x1080@74.97Hz", "1920x1080@60.00Hz", "1280x720@60.00Hz"] },
    { name: "eDP-1", focused: false, width: 1920, height: 1080, refreshRate: 60.004, x: -1536, y: 0, scale: 1.25,
      availableModes: ["1920x1080@60.00Hz", "1920x1080@144.00Hz"] }
])
const mon = M.parseMonitors(MONITORS)
// The built-in panel wins even when an external monitor has focus.
assert.equal(mon.name, "eDP-1")
assert.deepEqual(mon.rates, [60, 144])
assert.equal(mon.rate, 60)
// Must be the Lua eval form: `hyprctl keyword monitor` is rejected by
// Hyprland's non-legacy (Lua) config parser. Position and scale are repeated
// because hl.monitor replaces the whole rule.
assert.deepEqual(M.monitorCommand(mon, 144), ["hyprctl", "eval",
    'hl.monitor({ output = "eDP-1", mode = "1920x1080@144", position = "-1536x0", scale = 1.25 })'])
assert.equal(M.parseMonitors("not json"), null)
assert.equal(M.parseMonitors("[]"), null)

// ------------------------------------------------------------ hyprmoncfg
// Where the daemon runs, a refresh change must also be saved into its active
// profile or it reverts; where it does not, the runtime change stands alone.
const MONCFG_RUNNING = JSON.stringify({
    schema_version: 1, version: "1.15.0",
    daemon: { running: true },
    active_profile: { name: "MonLeft" }
})
assert.deepEqual(M.parseHyprmoncfgStatus(MONCFG_RUNNING), { managed: true, profile: "MonLeft" })
assert.deepEqual(M.parseHyprmoncfgStatus(JSON.stringify({ daemon: { running: false }, active_profile: { name: "MonLeft" } })),
    { managed: false, profile: "MonLeft" })
// A running daemon with no active profile has nothing to save into — saving
// would be `hyprmoncfg save ""`, so this must not count as managed.
assert.deepEqual(M.parseHyprmoncfgStatus(JSON.stringify({ daemon: { running: true } })),
    { managed: false, profile: "" })
// Binary missing entirely: the status call produces nothing parseable.
assert.deepEqual(M.parseHyprmoncfgStatus(""), { managed: false, profile: "" })
assert.deepEqual(M.parseHyprmoncfgStatus("command not found"), { managed: false, profile: "" })

// ---------------------------------------------------------------- gpu mode
assert.equal(M.gpuModeId(0, 0), "standard")
assert.equal(M.gpuModeId(0, 1), "eco")
assert.equal(M.gpuModeId(1, 0), "ultimate")
assert.deepEqual(JSON.parse(JSON.stringify(M.parseGpuQueue("dgpu_disable i 1\ngpu_mux_mode i -1\n"))), { dgpu_disable: 1, gpu_mux_mode: -1 })
assert.deepEqual(JSON.parse(JSON.stringify(M.parseGpuQueue("dgpu_disable \ngpu_mux_mode \n"))), { dgpu_disable: -1, gpu_mux_mode: -1 })

// ---------------------------------------------------------------- features
// asusctl 6.x names the charge limit ChargeControlEndThreshold; matching only
// on the word "battery" hid the limit slider on models that support it.
const INFO = `Supported Platform Properties:
[
    ChargeControlEndThreshold,
    ThrottlePolicy,
]
Supported Aura Modes:
[
    Static,
    Breathe,
]
`
const f = M.parseSupportedFeatures(INFO)
assert.equal(f.hasBattery, true)
assert.deepEqual(f.auraModes, ["Static", "Breathe"])
assert.equal(M.supportedEffects(f.auraModes).length, 2)

// ---------------------------------------------------------------- fan curves
const pts = M.parseFanPoints("20c:6%,49c:20%,60c:40%")
assert.deepEqual(pts, [{ temp: 20, speed: 6 }, { temp: 49, speed: 20 }, { temp: 60, speed: 40 }])
assert.equal(M.serializeFanPoints(pts), "20c:6%,49c:20%,60c:40%")
// Moving a point clamps to [20..100]C / [0..100]%, keeps index stable, and pushes
// neighbours so both temp and speed stay monotonically non-decreasing for asusd.
const movedHigh = M.moveFanPoint(pts, 0, 200, 80)
assert.deepEqual(movedHigh, [{ temp: 100, speed: 80 }, { temp: 100, speed: 80 }, { temp: 100, speed: 80 }])
const movedDown = M.moveFanPoint(pts, 2, 30, 5)
assert.deepEqual(movedDown, [{ temp: 20, speed: 5 }, { temp: 30, speed: 5 }, { temp: 30, speed: 5 }])
const movedLowTemp = M.moveFanPoint(pts, 0, 10, -5)
assert.deepEqual(movedLowTemp[0], { temp: 20, speed: 0 })

// Detailed `--mod-profile` output carries both curve points AND per-fan enabled flags.
const MOD_PROFILE = `Fan curves for Quiet

[
    (
        fan: CPU,
        pwm: (17, 28, 35, 40, 48, 58, 71, 89),
        temp: (20, 44, 47, 50, 53, 56, 60, 98),
        enabled: true,
    ),
    (
        fan: GPU,
        pwm: (28, 35, 45, 53, 63, 71, 86, 102),
        temp: (20, 44, 47, 50, 53, 56, 60, 98),
        enabled: false,
    ),
]
`
const parsedMod = M.parseFanCurves(MOD_PROFILE)
assert.equal(parsedMod.hasEnabled, true)
assert.equal(parsedMod.cpuEnabled, true)
assert.equal(parsedMod.gpuEnabled, false)
assert.equal(parsedMod.cpuPoints.length, 8)
assert.deepEqual(parsedMod.cpuPoints[0], { temp: 20, speed: 7 })
assert.deepEqual(parsedMod.gpuPoints[7], { temp: 98, speed: 40 })

// Interpolation, error extraction, reset command, and point role metadata.
assert.equal(M.interpolateFanSpeed(pts, 15), 6)
assert.equal(M.interpolateFanSpeed(pts, 55), 31)
assert.equal(M.interpolateFanSpeed(pts, 95), 40)
assert.equal(M.parseFanCurveError("Error: org.freedesktop.DBus.Error.Failed: Invalid percentage", ""), "Invalid percentage")
assert.equal(M.parseFanCurveError("Version mismatch: asusd 6.4.0 vs asusctl 6.5.0\n", ""), "Version mismatch: asusd 6.4.0 vs asusctl 6.5.0")
assert.equal(M.parseFanCurveError("", "Could not get asusd version: Connection refused\n"), "Could not get asusd version: Connection refused")
assert.equal(M.parseFanCurveError("Fan curves for Quiet\n", ""), "")
assert.deepEqual(M.resetFanCurvesCommand("Quiet"), ["busctl", "call", "xyz.ljones.Asusd", "/xyz/ljones", "xyz.ljones.FanCurves", "SetCurvesToDefaults", "u", "2"])
assert.deepEqual(M.resetFanCurvesCommand("LowPower"), ["busctl", "call", "xyz.ljones.Asusd", "/xyz/ljones", "xyz.ljones.FanCurves", "SetCurvesToDefaults", "u", "3"])
assert.deepEqual(M.resetFanCurvesCommand("Custom"), ["busctl", "call", "xyz.ljones.Asusd", "/xyz/ljones", "xyz.ljones.FanCurves", "SetCurvesToDefaults", "u", "4"])
assert.equal(M.resetFanCurvesCommand("UnknownProfile"), null)
assert.equal(M.fanPointMeta(0, 8).code, "P1")
assert.equal(M.fanPointMeta(7, 8).key, "critical")

// Every built-in fan preset must have 8 points in bounds and stay monotonically
// non-decreasing in both temp and speed so asusd never rejects it.
assert.ok(M.FAN_CURVE_PRESETS.length >= 4)
assert.ok(M.fanPresetDef("macbook"))
for (const preset of M.FAN_CURVE_PRESETS) {
    for (const fan of ["cpu", "gpu", "mid"]) {
        const curve = preset[fan]
        assert.equal(curve.length, 8, `${preset.id}.${fan} must have 8 points`)
        for (let i = 0; i < curve.length; i++) {
            assert.ok(curve[i].temp >= M.FAN_TEMP_MIN && curve[i].temp <= M.FAN_TEMP_MAX)
            assert.ok(curve[i].speed >= 0 && curve[i].speed <= 100)
            if (i > 0) {
                assert.ok(curve[i].temp >= curve[i - 1].temp, `${preset.id}.${fan} temp monotonic`)
                assert.ok(curve[i].speed >= curve[i - 1].speed, `${preset.id}.${fan} speed monotonic`)
            }
        }
    }
}
const mb = M.fanPresetDef("macbook")
assert.equal(M.matchFanPreset(mb.cpu, mb.gpu), "macbook")
// Tolerance boundaries: +-1% PWM round-trip difference matches, +-2% does not.
const mbPlus1 = mb.cpu.map((p, idx) => idx === 3 ? { temp: p.temp, speed: p.speed + 1 } : p)
const mbPlus2 = mb.cpu.map((p, idx) => idx === 3 ? { temp: p.temp, speed: p.speed + 2 } : p)
assert.equal(M.matchFanPreset(mbPlus1, mb.gpu), "macbook")
assert.equal(M.matchFanPreset(mbPlus2, mb.gpu), "")
// Three-fan systems also check the Mid fan curve when hasMid is true.
assert.equal(M.matchFanPreset(mb.cpu, mb.gpu, mb.mid, true), "macbook")
const mbMidChanged = mb.mid.map((p, idx) => idx === 4 ? { temp: p.temp, speed: p.speed + 5 } : p)
assert.equal(M.matchFanPreset(mb.cpu, mb.gpu, mbMidChanged, true), "")
assert.equal(M.matchFanPreset(pts, mb.gpu), "")

// ---------------------------------------------------------------- slash
// Verbatim `asusctl slash list` output (asusctl 6.4.0, ROG Zephyrus G14
// GA403WM — the subcommand form, not the old `slash --list` flag). The order
// matters as much as the names: it is the index space `slash get`'s Mode
// name is resolved against.
const SLASH_LIST = `Static
Bounce
Slash
Loading
BitStream
Transmission
Flow
Flux
Phantom
Spectrum
Hazard
Interfacing
Ramp
GameOver
Start
Buzzer
`
const sm = M.parseSlashModes(SLASH_LIST)
assert.equal(sm.length, 16)
assert.equal(sm[0], "Static")
assert.equal(sm[15], "Buzzer")
assert.equal(sm.indexOf("Spectrum"), 9)
// Noise (a header line, an error, a blank) never becomes a mode tile.
assert.deepEqual(M.parseSlashModes("Error: no such device\n\n"), [])
assert.deepEqual(M.parseSlashModes(""), [])

// Verbatim `asusctl slash get` output (asusctl 6.4.0) — replaced the old
// busctl DeviceState workaround once the CLI grew a real `get`.
const st = M.parseSlashState(`Slash LED: enabled
Brightness: 255
Interval: 0
Mode: Buzzer
Show on boot: true
Show on shutdown: true
Show on sleep: true
Show on battery: true
Show battery warning: false
`, sm)
assert.equal(st.available, true)
assert.equal(st.enabled, true)
assert.equal(st.brightness, 255)
assert.equal(st.interval, 0)
assert.equal(st.mode, 15)
assert.equal(sm[st.mode], "Buzzer")
assert.deepEqual(M.parseSlashState(`Slash LED: disabled
Brightness: 100
Interval: 3
Mode: Spectrum
`, sm), { available: true, enabled: false, brightness: 100, interval: 3, mode: 9 })
// No ledbar, or an asusd too old to expose one, must read as unavailable
// rather than as a switched-off ledbar — the panel keeps its last known state
// on `available: false` instead of snapping to a fabricated one.
assert.equal(M.parseSlashState("", sm).available, false)
assert.equal(M.parseSlashState("Unknown object '/xyz/ljones/Slash'", sm).available, false)

// hasSlash matches the full interface name: "Slash" alone is also the name of
// one of the ledbar's own animations.
const SLASH_INFO = `Supported Core Functions:
[
    "xyz.ljones.Platform",
    "xyz.ljones.Aura",
    "xyz.ljones.Slash",
]
`
assert.equal(M.parseSupportedFeatures(SLASH_INFO).hasSlash, true)
assert.equal(M.parseSupportedFeatures(INFO).hasSlash, false)
// The word on its own (here, an animation name) is not a device.
assert.equal(M.parseSupportedFeatures("Supported Aura Modes:\n[\n    Slash,\n]").hasSlash, false)

assert.deepEqual(M.slashModeCommand("Ramp"), ["asusctl", "slash", "set", "--mode", "Ramp"])
assert.deepEqual(M.slashEnableCommand(true), ["asusctl", "slash", "set", "--enable"])
assert.deepEqual(M.slashEnableCommand(false), ["asusctl", "slash", "set", "--disable"])
// Out-of-range values are clamped to the firmware's ranges rather than passed
// through for asusctl to reject.
assert.deepEqual(M.slashBrightnessCommand(999), ["asusctl", "slash", "set", "--brightness", "255"])
assert.deepEqual(M.slashBrightnessCommand(-5), ["asusctl", "slash", "set", "--brightness", "0"])
assert.deepEqual(M.slashIntervalCommand(9), ["asusctl", "slash", "set", "--interval", "5"])

// Every mode asusctl lists has its own description and preview animation, so
// no tile falls back to the "no description for it yet" placeholder.
sm.forEach(function(name) {
    const d = M.slashModeDef(name)
    assert.equal(d.name, name)
    assert.ok(d.tip.indexOf("no description") < 0, name + " has no tooltip copy")
    assert.ok(d.icon.length > 0, name + " has no icon")
})
// A mode from a newer asusctl still gets a usable tile.
const unknown = M.slashModeDef("Wormhole")
assert.equal(unknown.anim, "static")
assert.ok(unknown.tip.indexOf("Wormhole") === 0)

// Preview frames stay in range for every animation, at every phase, and are
// deterministic — the flicker modes must not re-roll between repaints of the
// same frame or they animate into uniform mush.
sm.forEach(function(name) {
    const anim = M.slashModeDef(name).anim
    for (let ph = 0; ph < 1; ph += 0.05) {
        const lv = M.slashPreviewLevels(anim, ph, 20)
        assert.equal(lv.length, 20, name)
        lv.forEach(function(v) {
            assert.ok(v >= 0 && v <= 1 && !isNaN(v), name + " @" + ph + " -> " + v)
        })
        assert.deepEqual(M.slashPreviewLevels(anim, ph, 20), lv, name + " is not deterministic")
    }
})
// Provenance. The firmware animates the bar itself, so the real frames cannot
// be read back and each shape is either watched or guessed. The split is
// asserted so it cannot rot silently: a mode gets confirmed by dropping its
// `guess` flag, and that has to be a deliberate edit, not a drift.
;(function () {
    const confirmed = ["Static", "BitStream", "Phantom", "Interfacing", "Flow", "Spectrum", "Ramp", "GameOver", "Hazard"]
    const guessed = ["Bounce", "Slash", "Loading", "Transmission", "Flux", "Start", "Buzzer"]
    assert.equal(confirmed.length + guessed.length, sm.length, "every listed mode is accounted for")
    confirmed.forEach(function (n) { assert.equal(M.slashModeDef(n).guess, false, n + " is confirmed") })
    guessed.forEach(function (n) { assert.equal(M.slashModeDef(n).guess, true, n + " is only a guess") })
    // A guessed preview says so where the user can see it, not just in a comment.
    assert.ok(M.slashModeDef("Bounce").tip.indexOf("Preview approximate") > 0)
    assert.ok(M.slashModeDef("Phantom").tip.indexOf("Preview approximate") < 0)
})()

// Shapes corrected against the real ledbar (reported from hardware), not
// guessed. Left of the strip is the BOTTOM of the physical bar, right is the
// TOP — a travelling animation running left-to-right runs bottom-to-top.
//
// Flow is not a travelling wave: two points run in from both ends, meet in the
// middle, then head back out. So the frame is symmetric at every phase, and
// the middle is brightest exactly when the ends are dimmest.
;(function () {
    const mid = M.slashPreviewLevels("converge", 0.5, 21)
    // Compared with a tolerance: the two heads are computed from opposite ends
    // so mirrored pairs land ~1e-16 apart, which deepEqual would fail on.
    mid.forEach(function (v, i) {
        assert.ok(Math.abs(v - mid[mid.length - 1 - i]) < 1e-9, "Flow must stay symmetric")
    })
    assert.ok(mid[10] > 0.9, "Flow: the two heads must meet in the middle")
    assert.ok(mid[0] < 0.1 && mid[20] < 0.1, "Flow: ends dark once met")
    const ends = M.slashPreviewLevels("converge", 0, 21)
    assert.ok(ends[0] > 0.9 && ends[20] > 0.9, "Flow: heads start at the ends")
    assert.ok(ends[10] < 0.1, "Flow: middle dark when the heads are apart")
})()

// Spectrum opens with a wipe DOWN from the top before the cycling band. Only
// the band half was implemented at first, which read as starting mid-effect.
;(function () {
    const early = M.slashPreviewLevels("spectrum", 0.05, 20)
    assert.ok(early[19] > 0.9, "Spectrum: the wipe starts at the top")
    assert.ok(early[0] < 0.1, "Spectrum: the bottom is not lit yet")
    const later = M.slashPreviewLevels("spectrum", 0.3, 20)
    const litEarly = early.filter(function (v) { return v > 0.5 }).length
    const litLater = later.filter(function (v) { return v > 0.5 }).length
    assert.ok(litLater > litEarly, "Spectrum: the wipe must travel downwards")
})()

// Ramp climbs towards the top. A bare sawtooth put a hard reset edge mid-bar
// that read as a glitch, so the wrap falls off over a short run instead.
;(function () {
    const f = M.slashPreviewLevels("ramp", 0, 20)
    let maxJump = 0
    for (let i = 1; i < f.length; i++) maxJump = Math.max(maxJump, Math.abs(f[i] - f[i - 1]))
    assert.ok(maxJump < 0.7, "Ramp: no hard sawtooth edge (jump " + maxJump.toFixed(2) + ")")
})()

// Static is the only one fully lit at every phase; the rest actually move,
// which is the whole point of the preview. Checked across the whole loop
// rather than at two arbitrary phases — the slower blinks (Hazard, GameOver)
// hold a frame long enough for any two given samples to land on the same one.
assert.deepEqual(M.slashPreviewLevels("static", 0.4, 3), [1, 1, 1])
sm.filter(function(n) { return M.slashModeDef(n).anim !== "static" }).forEach(function(name) {
    const anim = M.slashModeDef(name).anim
    const frames = new Set()
    for (let ph = 0; ph < 1; ph += 0.02) frames.add(M.slashPreviewLevels(anim, ph, 20).join())
    assert.ok(frames.size > 1, anim + " does not animate")
})

// CPU boost: intel no_turbo is inverted (1 = off), cpufreq/boost is not.
assert.deepEqual(M.parseBoostState("intel 0\nhelper\n"), { available: true, enabled: true, helper: true })
assert.deepEqual(M.parseBoostState("intel 1\n"), { available: true, enabled: false, helper: false })
assert.deepEqual(M.parseBoostState("cpufreq 1\nhelper\n"), { available: true, enabled: true, helper: true })
assert.deepEqual(M.parseBoostState("cpufreq 0\n"), { available: true, enabled: false, helper: false })
assert.equal(M.parseBoostState("none\nhelper\n").available, false)
assert.equal(M.parseBoostState("").available, false)
assert.deepEqual(M.boostCommand(false), ["pkexec", "/usr/local/bin/omarchy-asus-boost", "off"])
assert.deepEqual(M.boostCommand(true), ["pkexec", "/usr/local/bin/omarchy-asus-boost", "on"])

assert.equal(M.boostErrorText(0, ""), "")
assert.ok(/dismissed/.test(M.boostErrorText(126, "")))
assert.ok(/not authorised/.test(M.boostErrorText(127, "")))
assert.equal(M.boostErrorText(2, "x\nno CPU boost control on this machine\n"), "CPU boost change failed (exit 2): no CPU boost control on this machine")
assert.equal(M.boostErrorText(1, ""), "CPU boost change failed (exit 1).")

console.log("ok - all Model.js checks passed")
