<h1 align="center">omarchy-asus</h1>

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="omarchy-asus: a tabbed ASUS laptop control panel for the Omarchy bar, shown as a mock of the Main tab with live CPU, GPU, battery and power readings.">
</p>

A tabbed ASUS laptop control panel for the [Omarchy](https://omarchy.org) bar,
built on [`asusctl`](https://asus-linux.org/). Power profiles, keyboard RGB,
the Zephyrus Slash ledbar, editable fan curves, and firmware limits —
organized like [G-Helper](https://github.com/seerge/g-helper), scoped to what
your specific model actually supports.

| Main | RGB |
|---|---|
| ![Main tab](docs/screenshots/main.png) | ![RGB tab](docs/screenshots/rgb.png) |

| Fan | Advanced |
|---|---|
| ![Fan tab](docs/screenshots/fan.png) | ![Advanced tab](docs/screenshots/advanced.png) |

## Why

The stock single-scroll ASUS panel dumps every `asusctl` feature into one
column regardless of whether your laptop supports it — wattage sliders with
no context, keyboard RGB effects that silently no-op on unsupported hardware,
a fan curve toggle for the master enable that never appears in the UI. This
plugin detects what your specific model reports supporting and only shows
that.

<p align="center">
  <img src="./assets/readme/detect.svg" width="100%" alt="asusctl info, armoury list and profile commands report what the laptop supports; the panel shows only those controls. Screen refresh goes to Hyprland, plus hyprmoncfg if its daemon runs.">
</p>

## Features

- **Live sensors** — CPU and GPU temperature, both fan speeds, GPU draw and
  utilisation, battery charge and charge rate, refreshed every 2 seconds while
  the panel is open. The same readings appear in the bar icon's tooltip, so
  "how hot is it right now" needs no click.
- **Main** — performance mode (Quiet/Balanced/Performance, tinted by mode),
  saved separately for AC and battery, plus GPU mode (Eco/Standard/Ultimate),
  screen refresh rate and panel overdrive,
  battery charge limit.
- **RGB** — keyboard lighting, filtered to the aura effects your laptop
  actually reports (`asusctl info --show-supported`), not a fixed list of
  twelve, plus brightness and the awake/boot/sleep power states.
- **Slash** — the lid ledbar on Zephyrus models: every animation `asusctl`
  lists, an animated preview strip that plays whichever one you point at, an
  on/off pair, a 0–255 brightness slider, and the animation interval. The
  tab is hidden on laptops without a ledbar. Needs asusctl 6.3.9+.
- **Fan** — a master "Custom Fan Curves" switch, per-profile curve previews
  with live RPM and temperature, one-click presets (**MacBook**, **Silent**,
  **Balanced**, **Max Cooling**), a fullscreen curve editor (`OverlayWindow`)
  with `20–100 °C` scaling, labelled control points (`P1–P8`), keyboard/stepper
  fine-tuning, and a per-profile reset.
- **Advanced** — firmware power limits (PL1/PL2, GPU dynamic boost, GPU temp
  target) with ranges read from the firmware and a "Defaults" button that
  replays the values `asusctl` reports as default. Each control appears only
  if `asusctl armoury list` says your laptop exposes it. Also a **CPU Boost**
  on/off switch (see [CPU boost](#cpu-boost)).
- **Bar icon** — scroll over it to cycle performance modes without opening the
  panel.

### G-Helper parity

This mirrors [G-Helper](https://github.com/seerge/g-helper)'s layout and
feature set where Linux tooling allows it. Where the two diverge:

| G-Helper feature | Status here |
|---|---|
| Slash ledbar | Implemented — see [Slash ledbar](#slash-ledbar) |
| Anime Matrix | Not implemented (no such hardware to test against) |
| CPU boost toggle | Needs root writes to `intel_pstate`/`cpufreq`; `asusctl` exposes no equivalent |
| AutoTDP, FPS limiter, overlay | Windows-only mechanisms |
| Per-key / per-zone RGB | `asusctl` exposes zones only on some models; single-colour effects only for now |
| Automatic AC/battery profile switching | `asusd` stores separate performance profiles and reapplies them when power changes |

### Performance profiles

Selecting Quiet, Balanced, or Performance saves the choice for the current
power source using `asusctl profile set --ac` or `--battery`. The other
power source keeps its saved choice. `asusd` handles applying these profiles
when the charger is connected or disconnected. Scrolling the bar icon uses
the same behavior.

### Slash ledbar

The lid strip on ROG Zephyrus (and some Strix) models, on its own tab. Three
things make it different from every other control here:

- **The mode list is read from `asusctl slash list`, not hardcoded.** A
  name's *position* in that list is the value `asusd` reports for the active
  mode, so reading the names and the active index from the same source is what
  keeps the highlighted tile honest across `asusctl` versions.
- **The current state comes from `asusctl slash get`** (asusctl 6.4+), which
  reports enabled, brightness, interval and the mode *by name*; the name is
  mapped back to its index in the `slash list` order.

- **The preview strip is drawn, not read.** `asusd` exposes no way to read the
  firmware's real frames, so each animation is a stylised impression written by
  hand. It exists so the grid can be picked from by eye instead of by guessing
  what "Interfacing" means, and it tracks the brightness slider and the on/off
  state so those read off it too.

In the preview, **the left end of the strip is the bottom of the physical
ledbar and the right end is the top** — an animation running left to right is
running bottom to top on the lid. Every travelling shape is written against
that mapping.

Why they have to be drawn by hand: the firmware animates the bar entirely on
its own. Once a mode is set, `asusd` sends nothing further — measured at zero
CPU while an animation runs — no LED device appears under `/sys/class/leds`,
and the Slash D-Bus interface carries only mode/brightness/interval/enabled.
There is no frame data to capture anywhere.

So each preview is either **confirmed** — watched on the bar, or read frame by
frame off an ASUS animation capture — or **inferred from the mode's name**.
`Model.js` marks which with a `guess` flag that the tooltip repeats to the
user. Confirmed: Static, BitStream, Phantom, Interfacing, Flow, Spectrum, Ramp,
GameOver, Hazard. Still guesses: Bounce, Slash, Loading, Transmission, Flux,
Start, Buzzer.

Guessing has been wrong every single time it was checked. Flow was written as a
travelling wave when the bar actually runs two points in from the ends to meet
in the middle. Spectrum was missing the wipe it opens with. GameOver was three
full-bar flashes when the real thing is a symmetric sequence — outer quarters
first, then the middle, then the whole bar. Hazard was alternating blocks when
bands actually spread outwards from the centre. If you own one of these
laptops, checking a guessed mode and correcting its entry is the single most
useful contribution to this tab.

### Fan curves

Clicking **Edit fullscreen** (or any fan curve preview on the Fan tab) opens a
fullscreen `OverlayWindow` editor covering `20–100 °C` × `0–100%`. Each of the
eight firmware control points (`P1`–`P8`) is labelled with its thermal role
both on the chart and in the side inspector, and can be adjusted by dragging,
using the `−`/`+` steppers, or pressing arrow keys (`Shift` for ±5, `1–8` to
select a point, `Esc` to close).

Four built-in presets (**MacBook**, **Silent**, **Balanced**, **Max Cooling**)
write tuned CPU and GPU curves (plus Mid on three-fan models) and enable custom
curves for the selected profile in one click:

- **MacBook** — zero-RPM fanless up to ~58 °C (CPU) / ~56 °C (GPU), whisper
  entry at 15–16%, gentle surge-free ramp across 64–80 °C, and full 100%
  cooling near throttling (`95 °C` CPU / `88 °C` GPU).
- **Silent** — zero-RPM at idle with a lower peak fan ceiling under load.
- **Balanced** — early gentle airflow for a cooler chassis.
- **Max Cooling** — aggressive early ramp for gaming and sustained boost.

Because `asusd` rejects curves whose temperatures or speeds are not
monotonically non-decreasing, moving a point smoothly pushes neighbours to keep
every commit valid. Per-profile reset calls `xyz.ljones.FanCurves.SetCurvesToDefaults`
for the selected profile directly (on `asusctl` 6.x, `fan-curve --default`
resets only the currently active profile).

### CPU boost

`asusctl` has no CPU boost control, and the kernel switch
(`intel_pstate/no_turbo`, or `cpufreq/boost` on AMD / acpi-cpufreq) is
root-only and resets every boot. The panel always **shows** the real state, but
changing it needs a one-time, opt-in root setup:

```bash
sh boost/install.sh            # from the plugin folder; asks for sudo
sh boost/install.sh --remove   # undo
```

This installs `/usr/local/bin/omarchy-asus-boost` (takes only `on`/`off`, no
paths), a polkit action that lets the active local session run it without a
password, and a boot unit that re-applies the saved state. The choice is
persisted in `/var/lib/omarchy-asus/cpu-boost` (present = boost off), so it
survives reboots. Without the setup the On/Off buttons stay greyed out.

### Screen refresh rate

`asusctl` has no display controls, so the refresh buttons drive Hyprland
directly. The built-in `eDP-*` panel is preferred over external monitors, since
this is a laptop-screen feature.

Two details worth knowing:

- Hyprland 0.56 parses its config as Lua, and `hyprctl keyword monitor` is
  rejected against a non-legacy parser. The mode change goes through
  `hyprctl eval "hl.monitor({ ... })"` instead — the same call
  `omarchy-hyprland-monitor-scaling` uses. Position and scale are always
  repeated, because `hl.monitor` replaces the whole rule.
- If [hyprmoncfg](https://github.com/crmne/hyprmoncfg) is installed and its
  daemon is running, it owns monitor configuration and re-applies its active
  saved profile a few seconds after any runtime change — a plain `hl.monitor`
  call silently reverts. The plugin detects this (`hyprmoncfg status --json`)
  and follows the mode change with `hyprmoncfg save <active profile>` so it
  sticks and survives a reboot. The Screen header shows the profile name when
  this is in effect.

  Note that `hyprmoncfg save` snapshots the *whole* current monitor state, not
  just the refresh rate, so it also refreshes that profile's workspace-to-output
  assignments. Without the daemon, the runtime change stands on its own and
  lasts until the Hyprland config is reloaded.

## Development

```bash
node test-model.js   # parser regression checks against real asusctl output
```

## Prerequisites

```bash
# From AUR
yay -S asusctl

# Or from the OGC Arch repo — see https://asus-linux.org for setup
sudo pacman -S asusctl

sudo systemctl enable --now asusd.service
```

The Slash tab needs **asusctl 6.3.9 or later**; everything else works on 6.x.

## Install

```bash
omarchy plugin add https://github.com/moneytosms/omarchy-asus.git --enable
```

Or clone manually into `~/.config/omarchy/plugins/io.github.moneytosms.asus`
and enable it via the Omarchy plugin menu.

## Remove

```bash
omarchy plugin remove io.github.moneytosms.asus
```

Unless you ran the optional CPU boost setup, nothing is written outside the
plugin folder and the plugin's own settings block in
`~/.config/omarchy/shell.json`, which Omarchy drops with the plugin. If you did,
run `sh boost/install.sh --remove` first.

## Configuration

`~/.config/omarchy/shell.json`, under the plugin's settings:

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| `showBatteryLimit` | boolean | `true` | Show the battery charge limit section on Main |
| `refreshIntervalSec` | integer | `10` | Poll interval while the panel is open (5–60s) |

## Compatibility

Works with any laptop `asusctl` supports (ROG, TUF, ProArt, Zenbook). Every
section — RGB effects, fan curves, individual firmware attributes — is gated
on what `asusctl` reports for your specific model; unsupported controls don't
appear rather than sitting there doing nothing — the Slash tab included, which
only shows on laptops with a ledbar. Slash needs **asusctl 6.3.9 or later**
(the `slash list/get/set` subcommands); on an older build the tab says so
instead of showing an empty grid.

## Troubleshooting

```bash
# Verify the plugin is detected
omarchy plugin validate ~/.config/omarchy/plugins/io.github.moneytosms.asus

# Check asusd is running
systemctl status asusd

# Check what your model supports
asusctl info --show-supported
asusctl armoury list

# Slash ledbar: is one detected, and what is it doing right now?
asusctl info --show-supported | grep Slash          # xyz.ljones.Slash = yes
asusctl slash list
asusctl slash get                                   # enabled, brightness, interval, mode
```

## License

MIT
