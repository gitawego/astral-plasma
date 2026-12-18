# Astral Plasma Runtime Benchmark & Resource Audit — 2026-12-18

> **Remediation status:** all high-priority findings below were implemented and
> re-verified later the same day; see **§7 Remediation applied & verified** for the
> before/after measurements, test gate result, and remaining follow-ups. The sections
> above are the original baseline audit, retained as the record.

Live benchmark and static resource audit of the running Astral Plasma session on the
workspace checkout (`/mnt/data/workspace/astral-plasma`, HEAD `4cac5f8`).

No application code was changed for this audit. Raw samples and proof screenshots were
written outside the repository under `/tmp/opencode/`.

---

## 1. Executive summary

The shell is functionally rich and responsive (warm IPC round trips are 19–27 ms; all
surfaces rendered correctly in screenshots), but it is **not close to idle at rest**.

| Area | Measured result | Assessment |
| --- | --- | --- |
| Idle CPU, Astral processes only | `quickshell` **3.6–7.2%** of one core (5.8% final 10 s sample); `astral-plasma watch` **0.6–1.2%**; async daemons 0.0% | High for an idle shell |
| Hidden helper-process CPU | **~3.9% of one core** (measured per-call CPU × timer cadence), **~179 subprocess spawns/min (~3/s, ~258k/day)** | **Critical audit finding** |
| Idle memory (resident+swapped) | Quickshell **687–708 MB PSS+Swap**; whole Astral fleet **731 MB PSS+Swap** (575 MB resident at snapshot, 165 threads, 170 FDs) | Very high |
| Memory growth after opening surfaces | Quickshell `Pss_Anon` **504 MB → 661 MB** (+157 MB, +31%); threads **41 → 58**; FDs **99 → 109** | One-time lazy-window retention, not an unbounded per-toggle leak in 5× toggle tests |
| Overview per-window thumbnails | **~30 `astral-plasma preview` processes / 5 s** (6/s, ~360/min), **+22% core child CPU**, `quickshell` **8.0%**, **59 MB/s** `rchar` | **Critical interactive hotspot** |
| Performance tab telemetry | 1 s spawn of `astral-plasma metrics` costs **0.115–0.140 CPU-seconds per call**; `quickshell` **9.5–11.5%** avg (max 17–19.6%) | Tab total ≈ **21–25% of one core** while open |
| KWin frameless rule | Reconciler rewrites `kwinrulesrc` and calls `KWin.reconfigure` **every 5 s**, because KWin strips the `[General] count/rules` keys 222 ms after each write | **Feedback loop** (wasted writes + compositor reconfigures) |
| Deployed daemon binary | `bin/astral-plasma` is the **168 MB debug binary** (SHA-256 equals `target/debug`), not the **23 MB stripped release** | Debug helper costs 15–65% more CPU per call |
| Build hygiene | Release profile has LTO + `strip = true`; `make test` passes | Good, but `run.sh` defeats it by preferring the newest debug build |
| Warm IPC latency | Median 19.4–26.7 ms open/close per surface; first cold `assistant open` **1249 ms** | Good warm response |

**Highest-impact fixes:** ship the release binary, collapse helper loops into event-driven
D-Bus/PipeWire watchers, stop the `kwinrulesrc` rewrite loop, slow the overview preview
cycle, and move performance telemetry out of a per-second subprocess.

---

## 2. Environment and method

- Host: 12th Gen Intel Core i9-12900HX, 24 logical CPUs, 31 GiB RAM, 46 GiB zram swap,
  KDE Plasma 6 / KWin Wayland, Intel i915 + NVIDIA RTX 4060 Laptop GPU.
- Live processes at measurement: `quickshell -n -p /mnt/data/workspace/astral-plasma`
  (PID 21951, started from `run.sh`), plus child processes `astral-plasma watch`,
  `plasma watchdog`, `notifs`, `downloads watch`, and the reparented `aria2c` daemon.
- `bin/astral-plasma`: 167,989,112 bytes, SHA-256 `922230e8…`, identical to
  `daemon/target/debug/astral-plasma`. Existing `target/release/astral-plasma` is 23 MB
  (built 2026-12-13, slightly older than HEAD; comparisons below are labelled accordingly).
- Per-process CPU comes from `/proc/<pid>/stat` jiffies (100 Hz); memory from
  `/proc/<pid>/smaps_rollup` (`Pss`, `Pss_Anon`, `Pss_File`, `Swap`, `Rss`). Because the
  machine entered severe memory pressure during the run, **PSS+Swap is used as the stable
  footprint metric**; resident RSS/PSS alone under-reports swapped pages.
- Interactive surfaces were opened/closed through the real Quickshell IPC endpoints, with
  Spectacle captures for each state. The settings config hash was identical before and
  after (`2d833060…`).
- **Environment caveat (important):** an external FreeVideo resident worker (PID 60606,
  ~11.9 GB RSS, ~120% CPU) and ComfyUI/Torch workers started at 09:24–09:25, driving zram
  swap from ~3.5 MiB to ~6.3 GiB and contaminating system-wide CPU. During the later
  replay (~09:37) a native Wine NetEase Cloud Music session was also running, launched by
  the desktop user (four processes, ~1.3 GB RSS, >100% CPU), and playing music. Therefore
  system-wide CPU percentages are not used for conclusions; process-level Astral CPU,
  helper cadence, and PSS+Swap are.
- Full shell cold-start time was **not measured**, because restarting the live session
  would interrupt the user's desktop. Daemon command startup cost was measured instead.
- Verification: `make test` was run after the audit; it exited `0` (Rust unit tests `ok`,
  `ALL QML TESTS PASSED`, app boundaries clean).

---

## 3. Live runtime benchmark

### 3.1 Idle footprint (final 10 s snapshot, both music and swap active)

| Process | Role | CPU (% of 1 core) | PSS+Swap | RSS | Threads | FDs |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `quickshell` (21951) | shell renderer + all QML | **5.80%** (range 3.3–7.2%) | **687.1 MB** | 499.0 MB | **58** | 109 |
| `astral-plasma watch` (27354) | window/tray/desktop daemon | **1.20%** (range 0.6–1.2%) | 22.3 MB | 28.9 MB | **30** | 16 |
| `astral-plasma plasma watchdog` (27792) | panel restore watchdog | 0.00% | 4.0 MB | 11.0 MB | **25** | 11 |
| `astral-plasma notifs` (22274) | notification monitor | 0.00% | 5.9 MB | 15.5 MB | **25** | 14 |
| `astral-plasma downloads watch` (22462) | download event bridge | 0.00% | 6.1 MB | 16.2 MB | **26** | 11 |
| `aria2c` (22879) | download engine | 0.00% | 5.3 MB | 4.2 MB | 1 | 9 |
| **Total** | | **7.00%** own + ~3.9% children | **730.8 MB** | **574.8 MB** | **165** | **170** |

Notes:
- Quickshell virtual size is ~7.3 GB (`VmSize`), and every helper daemon maps ~1.6 GB
  virtual — mostly thread stacks and glibc arenas, not resident, but a symptom of many
  threads.
- Quickshell anonymous memory is **661 MB** (358.8 MB resident + 301.8 MB swapped), plus
  ~26–45 MB file-backed PSS. Resident memory shrinks under pressure while PSS+Swap stays
  ~687–708 MB.
- All four auxiliary `astral-plasma` processes run the default multi-threaded Tokio
  runtime (`#[tokio::main]` in `daemon/src/main.rs:3`), idling with 25–30 threads each
  (~106 threads total) despite doing no measurable work.

### 3.2 Hidden idle CPU: helper-process storm

The QML side is built from **109 `Process` objects** and **123 timers**; several timers
repeatedly fork the daemon or `qdbus6`/`busctl` even when the UI is completely idle.
The table below uses the timer cadence in source plus median CPU per helper call measured
on this host with the currently deployed debug binary.

| Loop (source) | Period | Public calls/min | CPU per call (debug) | Estimated CPU (% of 1 core) | Spawns/day |
| --- | ---: | ---: | ---: | ---: | ---: |
| `AudioStreams` poll (`AudioStreams.qml:54–73`, 2 s) | 2 s | 30 | 21.9 ms (+`pactl`) | **1.095%** | 43,200 |
| `ClipboardService` read (`ClipboardService.qml:68–71, 188–198`, 2 s) | 2 s | 30 | 7.3 ms | **0.365%** | 43,200 |
| `KWinWorkspaces` query (`KWinWorkspaces.qml:21, 122–130`, 6 s) | 6 s | 10 | 45.8 ms | **0.763%** | 14,400 |
| `PowerService` profile + battery (`PowerService.qml:170–200, 217–225`, 10 s) | 10 s | 12 (2 cmds) | 75.4 + 3.1 ms | **0.785%** | 17,280 |
| `AssistantService` crash scan (`AssistantService.qml:607, 951–959`, 15 s) | 15 s | 4 | 12.9 ms | **0.086%** | 5,760 |
| `Updates` status + changelog (`Updates.qml:110–136, 195–200`, 120 s) | 120 s | 1 (2 cmds/event) | 121.7 ms/event | **0.101%** | 1,440 |
| **Quickshell children subtotal** | | **87** | | **3.195%** | **125,280** |
| Watcher tray registration `qdbus6` (`watch_events.rs:528, 984`; `tray_adapter.rs:37–47`, 3 s) | 3 s | 20 | 5.5 ms | **0.183%** | 28,800 |
| Watcher tray poll `qdbus6` + `fcitx5-remote` (`watch_events.rs:1256`; `tray_adapter.rs:652–735`, 5 s) | 5 s | 24 (2 cmds) | 7.4 ms/cycle | **0.148%** | 34,560 |
| KWin script watchdog `qdbus6` (`watch_events.rs:1160–1178`, 5 s) | 5 s | 12 | 4.9 ms | **0.098%** | 17,280 |
| Desktop reconciler, 3 `qdbus6` calls (`desktop_reconciler.rs:18, 79–105`; 5 s) | 5 s | 36 | 13.3 ms/cycle | **0.266%** | 51,840 |
| **Watcher children subtotal** | | **92** | | **0.695%** | **132,480** |
| **Total helper spawns / CPU** | | **179/min ≈ 3/s** | | **3.890%** | **257,760/day** |

Caveats:
- The watcher tray poll's 30 s metadata cache expiry additionally triggers a multi-call
  `query_tray()` burst (`busctl`/`qdbus6` per tray item); this is **not** included above,
  so 179/min and 3.89% are lower bounds.
- `InputMethodService` (`InputMethodService.qml:242`, 3 s) did not appear in the earliest
  idle child capture, but its Fcitx `busctl` refresh chain was observed after surfaces had
  been opened; when live it can add up to 3 `busctl` spawns per 3 s (≈60/min, ~0.45% core)
  and is therefore another candidate for the event-driven cleanup.
- Parent-side `fork`/`exec`/reaping overhead is billed to the parent and is not in the
  child CPU figures either.
- **Granularity:** each helper call starts `#[tokio::main]` (24-worker Tokio runtime),
  e.g. `audio streams` 17–22 ms CPU for a 3-byte JSON list; `clipboard read` 4.4 ms wall
  for a 17-byte result. `preview` costs 36.2 ms CPU debug vs 12.7 ms release.

**Combined idle estimate:** ~**8–12% of one logical core** for the full Astral stack
(`quickshell` 3.6–7.2% + watcher 0.6–1.2% + measured child helpers 3.9%), i.e. roughly
0.08–0.12 CPU cores continuously at idle before music playback/animations.

### 3.3 Root causes behind specific idle helpers

1. **`AudioStreams` polls forever while any MPRIS player exists.** `needsPolling` checks
   `MprisMedia.players.length > 0` (`AudioStreams.qml:54–58`), not whether anything is
   actually playing. Two player names are always present here: the user's Chromium/T3
   media session and **Astral's own Wine MPRIS bridge**
   `org.mpris.MediaPlayer2.cloudmusic` (owned by `astral-plasma watch`;
   `wine_mpris.rs:20, 430`; attached at startup/unconditionally in `watch_events.rs:909–940`).
   Even when playback is stopped and `pactl list sink-inputs` is empty, the 2 s loop keeps
   spawning the 168 MB debug binary and `pactl`.
2. **`MprisMedia` heartbeat runs at 1 Hz** while any player exists
   (`MprisMedia.qml:426–433`), calling `updateActivePlayer()` every second; the 5 s timer
   (`MprisMedia.qml:603–608`) additionally spawns `qdbus6 UpdateWinePlaybackStatus` every
   5 s while the Wine player is active (observed during music playback).
3. **Reconciler/KWin rule feedback loop (see §4.4)** keeps 3 `qdbus6` calls per 5 s alive
   and makes KWin reconfigure every cycle.
4. **Python `powerprofilesctl` is expensive:** 77.5 ms wall / 75.4 ms CPU per call because
   it starts a Python interpreter; the 10 s `PowerService` timer pays this forever even
   though the profile can be read from D-Bus (`org.freedesktop.UPower.PowerProfiles`) or
   `/sys/firmware/acpi/platform_profile` in the daemon.

### 3.4 Interactive surface benchmark

Captured before the later Wine/music replay unless noted. Open/close IPC calls return to
Quickshell immediately; per-surface sampling began 1.8 s after the call, with a Spectacle
confirmation capture between open and sampling.

| Surface | Open / close IPC (ms) | Quickshell CPU avg / max (% 1 core) | Quickshell PSS sampled | Notes |
| --- | ---: | ---: | ---: | --- |
| Idle baseline (20 s) | — | 7.23 / 9.72 | 568 MB | Pre-interaction; no music yet |
| Launcher | 21.1 / 16.0 | 6.86 / 9.68 | 570 MB | No significant overhead |
| Overview (4 windows then) | 36.9 / 24.0 | 5.61 / 7.81 | 583 MB | Re-measured with 6 windows + music: **8.0% QS, 59 MB/s rchar, 30 previews/5 s** |
| Dashboard → Workspaces | 18.1 / 20.0 | 8.73 / 11.62 | 604 MB | +36 MB resident over idle |
| Dashboard → Performance | 28.9 / 19.2 | 9.51 / 17.10 | 604 MB | Re-measured with music: **11.54% avg / 19.62% max**; plus 1 s `metrics` child ≈ 11.5–14% core |
| Settings | 17.7 / 39.1 | 3.65 / 5.83 | 635 MB | First load adds ~68 MB resident |
| Right edge control | 25.6 / 32.4 | 4.83 / 7.53 | 636 MB | Stable |
| Downloads window | 33.3 / 91.9 | 7.48 / 23.22 | 581 MB avg | Cold open/lazy window; memory readings affected by zram swap |
| Assistant (Copilot) | **1248.6 cold** / 23.8 | 3.27 / 4.00 | 475 MB | Cold first open >1 s; warm IPC 24.5 / 25.4 ms |
| Recovery idle (15 s, after closing all) | — | 2.93 / 5.76 | 484 MB | CPU settled; resident memory stayed elevated as swap |

Warm IPC medians over five open/close cycles per surface (ms):

| Operation | Open median | Close median |
| --- | ---: | ---: |
| Dashboard | 20.9 | 23.7 |
| Dashboard → Performance | 20.5 | 24.2 |
| Launcher | 22.1 | 21.3 |
| Overview | 21.4 | 26.7 |
| Settings | 19.4 | 20.9 |
| Right edge | 21.8 | 20.3 |
| Downloads | 20.7 | 21.1 |
| Assistant | 24.5 | 25.4 |

Screenshots (`/tmp/opencode/proof_*.png`, `overview_retest.png`) confirmed each surface
opened and that the session returned to a clean desktop. The settings config hash was
unchanged after all opens/closes.

### 3.5 Memory growth and retained windows

- Before interactions: quickshell `Pss = 568 MB` (`Pss_Anon = 504 MB`, `Pss_File = 64 MB`),
  41 threads, 99 FDs; watcher PSS 33 MB resident (with file pages warm).
- After opening/closing all eight surfaces and five repeated open/close cycles:
  `Pss + Swap = 687–708 MB`, `Pss_Anon + Swap = 661 MB` (+157 MB anonymous, +31%),
  **58 threads**, **109 FDs**. Thread names show **9 `QSGRenderThread`s** (plus 18
  `traceq` and 18 `gdrv` threads), indicating multiple lazily created QML windows remain
  instantiated after close. Thread count did not keep growing across repeated toggles, so
  this is one-time retention per surface rather than a per-toggle leak; none of the closed
  windows' memory was released.
- Total fleet footprint at final snapshot: **731 MB PSS+Swap**, 575 MB resident, 165
  threads, 170 FDs.

### 3.6 Overview preview loop (critical interactive finding)

`WindowService.qml:612–620` sets `PreviewCycle.interval: 120` ms and rotates through all
windows while overview is open, spawning `astral-plasma preview <window> 480` for each one.
With 6 windows open:

- **30 `preview` spawns in 5 s = 6/s (≈360/min, ≈518k/day if left open)**.
- Per-call cost (debug binary): **37.5 ms wall / 36.2 ms CPU**, 25 MB max RSS; release
  binary: **14.2 ms wall / 12.7 ms CPU**, 15 MB max RSS (65% lower CPU).
- Child CPU alone ≈ **21.7% of one core**; plus `quickshell` **8.0%** (live thumbnails
  decode/repaint) and KWin ScreenShot2 capture/compositing. Total >30% of one core.
- `quickshell` `rchar` during overview: **59–77 MB/s** (616 MB read in 8 s in the 4-window
  run; 59 MB/s in the 6-window retest), with preview PNGs (`~0.21–0.43 MB` each, two
  alternating slots per window) rewritten under `/tmp`.
- `PreviewCycle` interval 120 ms is the pacing knob; it is not gated on whether a window
  changed or is even visible.

### 3.7 Performance tab telemetry (critical while open)

- `SystemService.qml:287–299` runs `astral-plasma metrics` every 1000 ms while the
  Performance tab is visible (`interval: root.isPerfTabVisibleInConfig ? 1000 : 5000`).
- `metrics` costs **116–142 ms wall / 115–140 ms CPU** (debug) or **97–125 ms wall /
  91–116 ms CPU** (release), ~30 MB max RSS. `nvidia-smi` alone accounts for ~17 ms CPU;
  the rest is `/proc`/sysfs scanning including per-client `/proc/<pid>/fdinfo` fallback
  when GPU PMU counters are unavailable.
- At 1 Hz that is **11.5–14% of one core in the child alone**, plus quickshell's own
  **9.5–11.5%** rendering the graphs and parsing telemetry: roughly **21–25% of one core**
  while the tab is open, and one process spawn per second.
- Idle gating is otherwise good: when no monitoring client is active, `SystemService`
  stops telemetry (positive finding).

### 3.8 CLI / daemon microbenchmarks

Median of repeated runs, warm; wait4 child CPU includes `astral-plasma`'s own children.
Release binary is the older 2026-12-13 build, so treat it as indicative rather than
HEAD-exact.

| Command | Debug wall / CPU | Release wall / CPU | Max RSS (debug / release) |
| --- | ---: | ---: | ---: |
| `metrics` | 116.8 / 115.1 ms (later 142.0 / 139.6) | 97.0 / 90.8 ms (later 125.0 / 115.9) | ~30 MB / ~30 MB |
| `clipboard read` | 4.4 / 7.3 ms | 7.9 / 13.5 ms (noisy) | 15.4 MB |
| `workspaces query` | 40.5 / 45.8 ms | 33.5 / 36.6 ms | 17.9 / 15.4 MB |
| `audio streams` | 19.3 / 21.9 ms | 17.0 / 17.1 ms | 15.6 MB |
| `apps` | 47.9 / 51.8 ms | 23.0 / 25.4 ms | 18.2 / 15.6 MB |
| `assistant crashes 5` | 9.0 / 12.9 ms | 7.9 / 11.0 ms | — |
| `changelog --json` | 5.6 / 12.3 ms | 5.8 / 11.7 ms | 15.6 MB |
| `update status` | 141.2 / 109.4 ms | 167.1 / 117.9 ms | **60.9 / 61.0 MB** |
| `plasma status` | 11.5 / 16.0 ms | 17.5 / 22.6 ms | 15.6 MB |
| `doctor --json` | 570.4 / 600.4 ms | 528.4 / 579.0 ms | 101.8 / 102.6 MB |
| `preview <id> 480` | 37.5 / 36.2 ms | 14.2 / 12.7 ms | 25.3 / 14.9 MB |

System helpers used by idle timers: `powerprofilesctl get` **77.5 ms wall / 75.4 ms CPU**,
`upower -i BAT0` 4.0 / 3.1 ms, `qdbus6` KWin/tray queries 4.5–5.5 ms wall (~4–5 ms CPU),
`qdbus6 KWin.reconfigure` 5.6 / 4.1 ms, `fcitx5-remote -n` 1.9 ms, `busctl` Fcitx queries
3.7–5.0 ms, `qdbus6` Plasma panel script 5.6 / 4.7 ms.

---

## 4. Findings

### 4.1 [High] Idle helper-process storm (~179 spawns/min, ~3.9% core child CPU)

Astral forks roughly three processes per second while idle (table §3.2). Each spawn starts
a full Tokio multi-thread runtime with 24 worker threads unless Tokio scales it down,
loads the daemon, and (for most loops) spawns another helper (`pactl`, `qdbus6`, `busctl`,
`powerprofilesctl` Python). Measured impact is 3.9% of one core excluding fork/wait cost in
parents, and it is the main reason idle battery/CPU is high. The two biggest offenders are
`audio streams` every 2 s (1.10%) and `powerprofilesctl` + `qdbus6` workspace queries.

### 4.2 [High] Overview live-preview loop

See §3.6. Rotating 6 windows at 120 ms pacing executes ~6 `astral-plasma preview` children
per second, costing ~22% child CPU + 8% Quickshell CPU + 59–77 MB/s of reads and ~360
KWin ScreenShot2 captures/min. This is the most expensive interactive surface measured.

### 4.3 [High] Performance tab spawns `metrics` every second

See §3.7. One short-lived process per second at 0.10–0.14 CPU-seconds each means the
Performance tab alone consumes roughly a fifth to a quarter of a core while open.

### 4.4 [High] KWin window-rule reconciler is in a perpetual repair loop

- `DesktopReconciler` runs every 5 s (`desktop_reconciler.rs:18, 79–105`).
- `render_kwinrulesrc` adds `[General] count=…` and `rules=…`
  (`kwin_window_rules.rs:62–63`), and `frameless_rule_present` compares the existing file
  for exact equality with the rendered text (`kwin_window_rules.rs:98–105`).
- Observed live oscillation: at `09:31:52.670` `~/.config/kwinrulesrc` was 1427 bytes with
  `count`/`rules` lines; **222 ms later** it was 1365 bytes without them (KWin normalized
  the file), and the mtime/size changed again ~5 s later. `watch` logs `[reconciler]
  repaired [ApplyFramelessRule]` and runs `qdbus6 org.kde.KWin /KWin
  org.kde.KWin.reconfigure` every cycle; child scan caught it 2× in 12 s.
- Cost: a config write and compositor reconfigure every 5 s (≈12 reconfigures/min, 17,280/
  day), extra `qdbus6` (4.1 ms CPU each), KWin re-reading all rules, disk churn, plus one
  of the three qdbus6 calls per reconcile cycle.

### 4.5 [High] Memory footprint and retained lazy surfaces

See §3.1 and §3.5. Quickshell holds 687–708 MB PSS+Swap (661 MB anonymous), and total
fleet memory is ~731 MB PSS+Swap with 165 threads / 170 FDs. Opening settings, downloads,
assistant, etc. permanently adds ~157 MB anonymous memory, 17 threads (9 render threads
total), and 10 FDs even after closing them. The 58-thread, 9-render-thread scene graph is
consistent with multiple hidden QML windows/Canvas surfaces staying alive.

### 4.6 [Medium] Live deployment uses the 168 MB debug binary

`run.sh:60–71` picks whichever of `target/debug/astral-plasma` or
`target/release/astral-plasma` is newer and copies it to `bin/astral-plasma`. The debug
binary (built 2026-12-15) is newer than the release (2026-12-13), so the live shell has
been spawning the **168 MB unstripped debug build** 179 times/min. Measured release
speedups: `preview` 36.2 → 12.7 ms CPU (−65%), `apps` 51.8 → 25.4 ms (−51%),
`metrics` 115 → 91 ms (−21%), `workspaces query` 45.8 → 36.6 ms (−20%), `audio streams`
21.9 → 17.1 ms (−22%), `assistant crashes` 12.9 → 11.0 ms (−15%). The release profile
itself is configured correctly (`Cargo.toml:24–29`: LTO, single codegen unit, strip).

### 4.7 [Medium] Every short-lived CLI/daemon invocation runs a 24-worker Tokio runtime

`daemon/src/main.rs:3` uses bare `#[tokio::main]` (multi-thread runtime with one worker
per CPU = 24 workers here). The four long-lived auxiliary processes idle at 25–30 threads
each, and every 2 s/6 s/10 s helper executes the same startup path. This multiplies thread
creation/teardown, stack mappings, and scheduler work across ~258k spawns/day.

### 4.8 [Medium] MPRIS heartbeat and self-owned Wine player

- The watcher unconditionally claims `org.mpris.MediaPlayer2.cloudmusic` at startup and
  keeps it for the whole session (`watch_events.rs:909–940`, `wine_mpris.rs:416–445`),
  even with no Wine window/media, so the shell always sees at least one MPRIS player.
- `MprisMedia.qml:426–433` polls `updateActivePlayer()` every 1 s for as long as any
  player exists and spawns `qdbus6 UpdateWinePlaybackStatus` every 5 s when the active
  player is the Wine bridge (`MprisMedia.qml:603–608`), even when the state is unchanged.
- `AudioStreams` then polls `pactl`/daemon every 2 s indefinitely. During playback the
  250 ms position ticker also runs (`MprisMedia.qml:541–550`).
- When music was playing, the 5 s bridge sync showed up in child scans
  (`qdbus6 … UpdateWinePlaybackStatus true`) even though the daemon emits a change only
  when the value differs; the QML timer still spawns the process every 5 s.

### 4.9 [Low/Medium] Other timer-driven overhead

- `Updates` every 120 s spawns two processes and pays ~122 ms CPU + 61 MB RSS for
  `update status` and `changelog --json`, even if Settings is never opened.
- `AssistantService` scans crashes every 15 s regardless of whether Copilot is open.
- `PowerService` refreshes battery/profile every 10 s even though battery data can be
  pushed over UPower D-Bus and profile read without a Python interpreter.
- Watcher uses `qdbus6` subprocesses for signals D-Bus can already deliver: tray
  registrations every 3 s, full tray poll every 5 s, KWin script liveness every 5 s, and
  three calls per reconcile every 5 s.
- System-level KWin CPU was 4–9% in samples (external GPU/ComfyUI work confounds exact
  attribution), and GPU frequency rose to 1550 MHz during several shell surfaces,
  showing the compositor/blur cost is real but not isolated here.

### 4.10 Positive findings

- Shared `MotionClock` stops at zero consumers and caps decorative motion at
  `Theme.decorativeMaxFps`; AI activity uses inotify plus a slow fallback rather than a
  tight subprocess loop; auxiliary daemons are 0% CPU at rest.
- `SystemService` telemetry is correctly gated off when no dashboard/media/perf client is
  active; the main problem is only the subprocess-per-second implementation while active.
- Warm IPC latency is good (19–27 ms), all surfaces rendered cleanly, and config state was
  unchanged across the benchmark (no leaked settings changes).
- Release build profile (LTO, strip) is appropriate; `make test` passes cleanly.

---

## 5. Recommendations (prioritized)

1. **Ship/run the release binary; stop `run.sh` preferring debug builds.**
   - Change `run.sh` to always prefer `target/release/astral-plasma` in normal launches
     (require an explicit env/flag for debug), and rebuild/install release.
   - Expected impact: immediate **15–65% lower CPU per helper spawn**, including overview
     previews and the 1 s metrics loop; disk footprint drops 168 MB → 23 MB.
   - Verification: check `sha256sum bin/astral-plasma` against release; re-run helper
     microbenchmarks and idle CPU.

2. **Make the KWin frameless rule check semantic, not byte-equality, and stop the loop.**
   - Treat a target group with `Description`, `noborder=true`, `noborderrule=2`,
     `wmclass=org.quickshell`, `wmclassmatch=1` as present regardless of whether KWin
     keeps `[General] count/rules` or rewrites `Order`/extra keys. Only write/reconfigure
     when a required key actually changes.
   - Add a regression test using a KWin-normalized `kwinrulesrc` (no `count`/`rules`).
   - Expected impact: removes one config write + KWin reconfigure every 5 s (12/min,
     ~17k/day) and reduces KWin rule-reload/compositor work.

3. **Eliminate periodic subprocess polling in favor of event-driven sources.**
   - **AudioStreams:** subscribe to PipeWire/Pulse stream events (`pactl subscribe` or
     native PipeWire) or at minimum poll only while a player claims `Playing`; do not
     expose Astral's own Wine MPRIS name unless a Wine window/media exists.
   - **Workspaces:** push desktop changes from the existing KWin script (or listen to
     `org.kde.KWin.VirtualDesktopManager` signals via zbus) instead of spawning
     `workspaces query` every 6 s.
   - **Clipboard:** listen to Klipper/portal clipboard signals or use one persistent
     watcher instead of spawning `clipboard read` every 2 s.
   - **Power:** read PowerProfiles/UPower via zbus properties or sysfs in the daemon; no
     Python `powerprofilesctl` every 10 s.
   - **Watcher:** replace `qdbus6` tray/panel/KWin checks with in-process zbus calls or
     D-Bus signals; debounce reconciler to real drift events; keep a low-frequency safety
     net only where no signal exists.
   - **Updates / crashes:** refresh update state only when Settings/curtain opens or via
     watcher push; scan crashes only while the Assistant surface is open.
   - Expected impact: child-process CPU ~3.9% → well under 0.5% of one core, spawn rate
     ~179/min → single digits/min, and fewer wakeups on battery.

4. **Fix the overview preview cost.**
   - Raise `PreviewCycle.interval` from 120 ms to ≥1000 ms (or refresh only the focused/
     hovered window on demand), pause when no window content changed, and avoid rewriting/
     re-reading PNGs for static windows. Prefer a persistent preview service or reuse
     cached thumbnails instead of spawning `astral-plasma preview` per frame.
   - Expected impact: current ~22% child CPU + 8% QS CPU + 59–77 MB/s read collapses
     proportionally to the capture cadence (≥5–10× reduction at 1 s cadence, more if
     on-demand).

5. **Move Performance telemetry into a long-lived collector.**
   - Keep one 1 s sampler inside `astral-plasma watch`/a dedicated telemetry service and
     push compact deltas to QML; cache static CPU/GPU discovery and avoid per-sample
     `/proc` fdinfo walks or repeated `nvidia-smi` process launches where possible.
   - Expected impact: removes 11.5–14% of one core and one spawn/s while the tab is open;
     the UI can keep its 1 s graph from pushed data.

6. **Use lighter Tokio runtimes per command.**
   - Short CLI commands should run on `current_thread`; long-lived daemons (`watch`,
     `notifs`, `downloads watch`, `plasma watchdog`, `serve`) should use explicit small
     `worker_threads` (e.g. 2–4) and only spawn blocking work for genuinely blocking
     ports. This eliminates 24-worker runtime creation on ~258k helper invocations/day
     and cuts idle thread count from 165 to a fraction.

7. **Investigate and bound Quickshell memory / retained windows.**
   - Identify which lazily opened surfaces keep windows and render threads alive after
     close (settings, downloads, assistant, launcher, overview helpers) and unload/destroy
     hidden windows or `Loader`-held content; inspect QML image/JS caches and any large
     singleton models.
   - Add resource regression checks (PSS+Swap, thread count, FDs, helper spawn count per
     minute) alongside existing tests so new polling/proxy windows don't regress.
   - Target: bring idle quickshell down from ~0.7 GB toward a few hundred MB and remove
     the 41 → 58 thread growth after interacting with surfaces.

8. **Remove unnecessary MPRIS heartbeats and self-owned-player side effects.**
   - Rely on reactive MPRIS signals instead of the 1 s `playerWatcher`; only emit
     `UpdateWinePlaybackStatus` when state changes; gate the Wine bridge name on actual
     Wine activity/playback. This also stops `AudioStreams` from polling forever.

---

## 6. Reproduction & artifacts

- Scenario harness and raw data: `/tmp/opencode/scenario_results.json`,
  `/tmp/opencode/post_bench.json`, `/tmp/opencode/idle_sample.json`.
- Helper-process capture: `/tmp/opencode/childscan.c`, `/tmp/opencode/childscan_out.txt`
  (scans `/proc` for children of Quickshell/watcher); helper microbenchmarks were run with
  Python `os.wait4(..., WNOHANG)` for exact child CPU.
- Proof screenshots: `/tmp/opencode/proof_{idle_baseline,launcher,overview,
  dashboard_workspaces,dashboard_performance,settings,rightedge,downloads,assistant,
  recovery_idle}.png`, `overview_retest.png`, `current_state2.png`.
- Full test gate after the audit: `make test` → exit `0` (Rust tests `ok`; `ALL QML TESTS
  PASSED! No regressions detected.`; app boundaries clean).
- Key source locations: `modules/Astral/Kernel/services/AudioStreams.qml`,
  `ClipboardService.qml`, `KWinWorkspaces.qml`, `PowerService.qml`, `Updates.qml`,
  `AssistantService.qml`, `MprisMedia.qml`, `SystemService.qml`;
  `daemon/src/application/watch_events.rs`, `desktop_reconciler.rs`;
  `daemon/src/infrastructure/kwin_window_rules.rs`, `kwin_adapter.rs`, `tray_adapter.rs`,
  `preview_capture.rs`; `run.sh`; `daemon/src/main.rs`; `daemon/Cargo.toml`.

---

## 7. Remediation applied & verified (2026-12-18)

All changes were implemented test-first / with updated regression contracts, then
re-verified live on the running session. Raw verification data:
`/tmp/opencode/final_verify.json`; proof captures:
`/tmp/opencode/final_{overview,dashboard_performance,settings,downloads,assistant}.png`.

### 7.1 What changed

| Finding | Implementation |
| --- | --- |
| Idle helper-process storm | Replaced periodic helper forks with event-driven/long-lived work: `AudioStreams.qml` uses one `pactl subscribe` + debounced query; `ClipboardService.qml` uses `wl-paste --watch <daemon> clipboard read`; `KWinWorkspaces.qml` consumes new `astral-plasma workspaces watch` (zbus KWin VirtualDesktopManager signals); `PowerService.qml` consumes new `astral-plasma power watch` (system-bus PowerProfiles + UPower property signals, sysfs fallback); `Updates.qml` refreshes on startup/Settings open instead of every 2 min; `AssistantService.qml` refreshes crashes on assistant open instead of every 15 s; `MprisMedia.qml` drops the 1 s player heartbeat and 5 s Wine sync timer; `InputMethodService.qml` polls only `CurrentInputMethod` between 30 s full refreshes. |
| Watcher subprocess polls | `watch_events.rs`: tray updates come from `StatusNotifierWatcher` + Fcitx D-Bus signals instead of 3 s/5 s polls; KWin script watchdog uses zbus on the existing connection instead of two `qdbus6` calls every 5 s; Wine audio arbitration uses persistent `pactl subscribe` (with `PR_SET_PDEATHSIG` so it dies with watcher) instead of `pactl list sink-inputs` every 2 s; Wine MPRIS bridge attaches only when a matching Wine media window exists, using `window_is_wine_media` over the shared `WinePlayerRegistry` across all resolved identity fields (see §7.4); 250 ms retry handles the bus-name handover during a watcher reload; reconciler interval 5 s → 15 s. |
| KWin rule feedback loop | `kwin_window_rules.rs`: semantic `frameless_rule_present_in` accepts both legacy `noborder` and KWin-normalized `decorationpolicy=none/rules=2`, ignores `[General] count/rules`; `apply()` returns `Ok(false)` without rewriting/reconfiguring when the rule is semantically present. Regression tests cover KWin-normalized content. |
| Overview capture storm | `WindowService.qml` `PreviewCycle`: interval `120 → 1000 ms`, `firstPassInterval: 1000`. |
| Performance tab 1 s spawn | `SystemService.qml` now starts one `astral-plasma metrics watch --interval-ms 1000` stream via `SplitParser` while any monitoring client is active and stops it after the 400 ms grace window; `gpu_engine_probe.rs` filters `/proc/*/fd` symlinks to `/dev/dri/*` before reading fdinfo (~11,398 fdinfo reads avoided per tick). |
| 24-worker runtime per helper | `daemon/src/main.rs` uses `#[tokio::main(flavor = "current_thread")]` (blocking ports already use the blocking pool). |
| Memory retention | Settings, Downloads and Assistant toplevels are lazy `Loader`s bound to their visibility (destroyed on close; IPC calls guarded/queued with `Qt.callLater`; Assistant ports assigned in `onLoaded`, avoiding self-shadowed ids). `AppHost.release()` destroys activated tab app loaders and `DashboardApp` releases/unmounts mounted tab apps once the close animation hides the dashboard. |
| Release binary deployed | `run.sh` prefers `target/release/astral-plasma`; debug requires `ASTRAL_PLASMA_USE_DEBUG=1`; rebuilt and installed 23 MB stripped release (`c1685dce…`, matches `target/release`). |

New/updated regression suites: `tests/tst_idle_polling_contract.qml`,
`tests/tst_performance_monitoring_lifecycle.qml`, `tests/tst_app_host.qml`,
`tests/tst_active_apps_overview_wiring.qml`, `tests/tst_dock_tray_liveness.qml`,
`tests/tst_dock_power_profile_single_entry.qml`, plus Rust
`daemon/tests/test_event_watch.rs`, `test_kwin_window_rules.rs`,
`test_gpu_engine_usage.rs`, `test_shell_scripts.rs`.

### 7.2 Before / after measurements

Environment at re-verification: release binary (`bin/astral-plasma` ==
`target/release`), same host, with the user's Wine NetEase Cloud Music playing and
the audit's T3/OpenCode agent active (external FreeVideo/ComfyUI load still present);
this makes the quickshell CPU figure an upper bound, not a quiet-room baseline.

| Metric | Before | After |
| --- | ---: | ---: |
| Deployed daemon binary | 168 MB debug | **23 MB stripped release** |
| Idle helper subprocesses | ~179/min (~258k/day) | **~2 real spawns / 10 s** (9 persistent services counted once + 1 reconciler `qdbus6` + 1 audio event; ~12/min) |
| Idle watcher threads / auxiliary daemon threads | 30 / 25–26 each | **4 / 1–2 each** |
| Total Astral threads (snapshot) | 165 | **64** (quickshell 50 + daemons/helpers) |
| Quickshell idle memory | 687–708 MB PSS+Swap; 568–731 MB sessions | **428.5 MB idle; 449 MB after opening/closing every surface** |
| Whole-fleet memory (PSS+Swap) | ~731 MB | **~476 MB** |
| Quickshell FDs | 109 | 128 (snapshot after all surfaces; watcher 17, helpers 6–22) |
| Idle watcher CPU | 0.6–1.2% of one core | **0.4%** |
| Idle quickshell CPU | 3.6–7.2% | **6.27% avg / 19.15% max** (active music + AI-agent session; still the main residual) |
| `kwinrulesrc` over 16 s | mtime changed every ~5 s | **mtime/size unchanged** (`1365` bytes) |
| Overview (6 windows) | 30 previews/5 s, 59–77 MB/s reads, QS 8.0%, debug preview 36.2 ms CPU | **1 preview/s**, **10.56 MB/s** reads, QS **3.8%**, release preview **5.9 ms CPU / 11.1 ms wall** |
| Performance tab | `metrics` spawned 1/s (115–140 ms CPU each) + QS 9.5–11.5% | **one persistent `metrics watch`** (2.0% CPU) + QS 8.2%; stream stops on close (0 remaining) |
| Surface open/close memory | Settings 635 MB (+68 MB retained); Assistant 475 MB with swap; all closed still 731 MB / 58 threads | Settings 575.9 MB open → **445.5 MB closed**; Assistant 538 MB → **449.5 MB closed**; Downloads 450.8 → 441.8 MB; dashboard tabs return to ~436–440 MB / 50 threads |
| IPC latency (clean timing) | warm 19–27 ms; cold Assistant 1249 ms | Settings open **42.8 ms** / close 20.6 ms; Downloads **37.9** / 23.0 ms; Assistant **66.8** / 24.4 ms (lazy load tradeoff, still snappy) |
| Clipboard watcher | `clipboard read` spawned every 2 s | **`wl-paste --watch`; copy/clear test delivered both events** |

Residual items:
- Quickshell's own CPU with active music + AI agent remains the main hotspot
  (6.3% avg, spikes ~19%); it now has no idle helper storm or polling timers from
  this audit, so the next step is a QML/QSG profiler pass on active playback/AI
  animations and the 250 ms MPRIS position ticker.
- Watcher's 15 s reconciler still makes two `qdbus6` probes (~8/min) as a safety
  net; converting those two observations to zbus would remove the last idle forks.
- Full shell cold-start timing remains unmeasured (would require restarting the
  user's live session).

### 7.3 Media regression fixed after initial remediation verification

The first remediation build introduced a lazy Wine MPRIS bridge check that
tested only the resolved `Window` fields with `is_wine_class()` (which requires
a `.exe` suffix). KWin's raw class `cloudmusic.exe` is replaced in the resolved
window model by localized identity (`app_id` / `desktop_file` / `app_name` =
`网易云音乐`); only the Wine icon path retained `cloudmusic`. The bridge
therefore never attached after the change, so the shell lost the NetEase MPRIS
player entirely: the Media tab fell back to the Chromium/T3 player and showed
"No Media Playing" with no cover art and an idle visualizer.

Fix:
- `watch_events::window_is_wine_media()` now runs every resolved identity field
  (`app_id`, `desktop_file`, `icon_name`, `app_name`) through the shared
  `WinePlayerRegistry` (plus the legacy `.exe` marker), covered by the
  `localized_wine_media_window_is_detected_from_resolved_identity` regression
  test in `daemon/tests/test_event_watch.rs`.
- Bridge attach retries every 250 ms (up to 8 attempts) across a watcher reload
  bus-name handover instead of waiting another 5 s.
- The existing MPRIS state is reactive: no 1 s player heartbeat is required;
  `players` / playback-state / AudioStreams events update the active player.

Live verification on the release build:
- `org.mpris.MediaPlayer2.cloudmusic` appears **1.56 s** after a watcher restart
  (including watcher process startup), with `PlaybackStatus = Playing`,
  `xesam:title = Blue River`, `xesam:artist = JNR WILLIAMS`, and
  `mpris:artUrl = file:///tmp/astral_plasma_art_cache/netease_1350398166.jpg`.
- Media tab shows the track/artist, NetEase Cloud Music (Wine) selector, cover
  art inside the active radial visualizer, and running
  `astral-plasma visualizer` + `pw-record` capture processes
  (`/tmp/opencode/media_release_fix.png`).

### 7.4 Test gate

- `make test` after all code changes: **exit 0** — Rust unit/integration suites all
  `ok`, **ALL QML TESTS PASSED! No regressions detected**, app boundaries clean.
- Config hash unchanged across verification (`2d833060…`); all transient surfaces
  were closed after capture; no proof artifacts were committed to the repository.
