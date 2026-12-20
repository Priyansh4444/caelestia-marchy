# caelestia-marchy

A performance-focused fork of [caelestia-shell](https://github.com/caelestia-dots/shell) (2.6.0) tuned for **Omarchy + Hyprland** — keeping Caelestia's visual design intact while slashing IPC latency, startup subprocesses, thread count, offscreen FBO allocations, runtime warnings, and memory footprint.

## Measured Results

Tested on Linux (Hyprland, Arrow Lake-P Intel Arc iGPU + RTX 5070 hybrid laptop, `eDP-1` `1920x1200 @ 165 Hz`, Quickshell 0.3.2):

| Metric | Stock Caelestia | **caelestia-marchy** | Change |
| --- | ---: | ---: | ---: |
| **Hyprland keybind trigger** | `92.7 ms` (`caelestia`) / `21.3 ms` (`qs`) | **`hl.dsp.global()` (zero-fork)** | **No process spawn** |
| **CLI IPC (`qs-fast-ipc`)** | `21.27 ms` (`qs ipc call`) | **`1.16 ms` median** (`0.76 ms` min) | **18.3x faster** (`80x` vs Python CLI) |
| **Fresh RSS** | `381 MiB` | **`203.6 MiB`** | **-47% (`-177 MiB`)** |
| **Fresh PSS** | `260 MiB` | **`168.5 MiB`** | **-35% (`-92 MiB`)** |
| **Fresh Anon** | `171 MiB` | **`85.6 MiB`** | **-50% (`-85 MiB`)** |
| **Fresh Threads / fds** | `52` (`7` `QSGRenderThread`) / `90+` | **`23`** (`2` `QSGRenderThread`) / **`64`** | **-56% threads** |
| **Startup CPU** | `1,240–2,159 ms` | **`860 ms`** | **-31% to -60%** |
| **QtMultimedia / FFmpeg / Aubio / Cava / FFTW / Qalculate / NVIDIA** | All loaded | **`0` mapped** | **100% eliminated** |
| **Network watcher** | `nmcli monitor` (`3.75 MiB` PSS / `4` thr) | **`qs-net-watch`** (`0.13 MiB` PSS / `1` thr) | **~28x smaller PSS** |
| **Launcher first-open spawns** | `caelestia scheme list` + `get -nfv` | **0** (`FileView` + lazy load) | **~200 ms saved** |
| **Startup brightness probes** | `asdbctl` + `ddcutil` + `brightnessctl` | **0** (direct sysfs `FileView`) | **3 fewer forks** |
| **NVIDIA EGL libs mapped in `qs`** | `37.3 MiB` RSS (`9.5 MiB` PSS) | **`0`** | **100% eliminated** |
| **Runtime warnings / binding loops** | 104+/hr `TypeError` + Dashboard binding loop | **`0` / `0`** | **Clean logs** |

### Drawer rendering on a borderless desktop

With zero border thickness and rounding, Caelestia confines the shadow texture to the open panel's part of the screen. It keeps the full window for mixed edges, the dashboard, session controls and popouts. Closed panels leave the blob group. The initial brightness and audio readings no longer open the volume overlay.

These medians compare the previous fork (`3d132ad`) with the changes above. Each version ran three times per surface on the Intel GPU at 1920 × 1200, 165 Hz and 4/3 scale. The isolated drawer window used synthetic agent records and an empty notification history. Each run started after a 1.8-second warmup and included four opens and three closes at 485 ms intervals.

| Surface | GPU render time across seven transitions | Resident graphics memory after the last open |
| --- | ---: | ---: |
| Bar | 262 → 114 ms | 167 → 91 MiB |
| Utilities | 454 → 194 ms | 124 → 101 MiB |
| Sidebar | 483 → 278 ms | 163 → 144 MiB |
| Launcher | 389 → 243 ms | 122 → 105 MiB |

The i915 render-engine counter measures cumulative GPU work. Input latency was outside this test. The resident memory counter includes shared and reclaimable buffers and can overlap with process memory.

## What's Inside

### Native C Helpers (`native/`)
- **`qs-fast-ipc`** (22 KB, `-O3 -march=native -flto`, zero dependencies, zero heap allocs on common <=4 KiB messages): speaks Quickshell 0.3.2's `QDataStream` wire protocol directly over `$XDG_RUNTIME_DIR/quickshell/by-shell/*/ipc.sock` with auto-discovery and automatic fallback to `qs -c <config> ipc call ...`. Includes AVX2 UTF-8↔UTF-16BE fast paths (`vpermq` + `vpunpck*bw` at **85.9 GiB/s**, **3.4x** vs checked scalar; `vpor` + `vptest` + `vpsrlw` + `vpackuswb` + `vpermq` at **136.2 GiB/s**, **16.6x** vs checked scalar) with portable scalar fallback (`make ARCH_FLAGS=` for generic builds). End-to-end CLI IPC: **`~0.93 ms` median (`0.51 ms` min)** — dominated by OS `fork+exec` + socket round-trip; Hyprland's `hl.dsp.global()` bypasses even that.
- **`qs-net-watch`** (17 KB, `-O3 -march=native -flto`, zero heap allocations): Linux `AF_NETLINK` (`NETLINK_ROUTE`) watcher subscribed to link/addr/route changes with 250 ms burst coalescing. Replaces permanent `nmcli monitor` (with automatic fallback in `Nmcli.qml` if unavailable).

### QML & Shell Optimizations (`quickshell/caelestia/`)
- **Lazy `PanelWindow`s**: `Exclusions.qml` only creates `ExclusionZone` windows when `exclusiveZone > 0` or `border.thickness > 0`; `IdleInhibit.qml` only creates its hidden `PanelWindow` while idle inhibit is active. Drops `QSGRenderThread` count from **7 → 2** on single-display configs with `bar.persistent: false` and `border.thickness: 0`.
- **On-demand fullscreen FBOs**: gates `layer.enabled` in `Visualiser.qml` (`root.opacity > 0`), `ContentWindow.qml` (`hasVisibleBlob`), and `WallpaperImpl.qml` (`root.transitioning`), and sets `surfaceFormat.opaque: true` in `Background.qml` when `wallpaperEnabled` is `true`.
- **Lazy `Caelestia.Multimedia` loading**: adds `SmartVisual.qml` + dynamically loaded `VideoVisual.qml` across `WallpaperImpl`, `LockSurface`, `ProfilePic`, `User`, `WallpaperItem`, `WallItem`, and `FolderContents`, avoiding `libQt6MultimediaQuick`, `libcaelestia-multimedia`, and QML plugin loads for static images while preserving video/GIF support.
- **Zero-spawn `Schemes.qml`**: reads current scheme directly from `~/.local/state/caelestia/scheme.json` via `FileView` and defers `caelestia scheme list` until scheme search is actually used.
- **Zero-spawn `Brightness.qml`**: reads `/sys/class/backlight/intel_backlight/` via `FileView` (with `brightnessctl` fallback) and skips `asdbctl` / `ddcutil` unless a Studio Display or external monitor is connected.
- **Zero-spawn `Nmcli` sysfs reads + real delayed retries**: replaced `sh -c cat /sys/class/net/...` in `getEthernetSpeed` / `getEthernetDataUsage` with direct `FileView`s (`speedFile`, `rxBytesFile`, `txBytesFile`), and fixed **11** upstream `Qt.callLater(fn, delayMs)` calls (which ignored the delay and fired at 0 ms) using a self-destroying `callAfter()` timer helper (plus fixed `bar/popouts/Content.qml:71`).
- **On-demand notification image cache loader**: moved `dummyImageLoader`'s `LazyLoader { PanelWindow }` out of per-notification instantiation in `NotifData.qml` into a factory helper in `Notifs.qml`, so persisted notifications no longer allocate dozens of idle `LazyLoader`/`PanelWindow` wrappers.
- **Notification timer cleanup**: `NotifData.qml` + `ShellState.qml` only run expiry timers on live popups and only run age-string timers while a popup, sidebar, or lock screen is open (eliminating 94 idle timers for 47 persisted notifications).
- **Leak & warning fixes**:
  - `TrayMenu.qml`: parent dynamically created submenus to `root` instead of `null` so nested submenus are destroyed on close.
  - `Nmcli.qml`: `runningChanged` cleanup guard for `activeProcesses`.
  - `dashboard/Content.qml`: fixed self-referential `Loader.active` binding loop.
  - `Notification.qml`: null-safe chaining (`modelData?.`) across dismissal bindings.
  - `shell.qml` & `Weather.qml`: lazy `VPN`, weather timer gated on `dashboard.showWeather`, removed unused `AreaPicker` and duplicate `GoogleSansFlex` `FontLoader`.
- **Custom zero-subprocess widgets**:
  - `GpuStatus.qml` bar indicator + `SystemStats.qml` popout reading `/sys` and `/proc` directly (dGPU `D3cold`/active state, RAM, loadavg, Tailscale carrier). Defaults to PCI device `0000:01:00.0` — edit the path if your dGPU differs.
  - Open **Utilities** with **Super + I** to compare **Agent limits**. **Left** shows how much of each five-hour and weekly allowance remains. Choose **Used** to reverse the display. Each segment represents 10 percentage points. A dash means the provider did not report that window. Click a row with a chevron for reset times and additional quotas. **Cached** marks stale data.
  - The card hides monthly limits and skips OpenCode, Devin and GitHub Copilot on both display and manual refresh. The filter in `modules/utilities/cards/AgentUsage.js` leaves accounts and system collectors intact. The Recordings list only occupies space when a recording exists.
  - The card discovers providers in `$XDG_STATE_HOME/omarchy/agents/usage/*.json` (default `~/.local/state/omarchy/agents/usage/`). It watches files while Utilities is loaded, uses the shell clock, and only calls the Omarchy usage updater when you click refresh. Run `node --test tests/agent-usage.test.mjs` to check the parser against synthetic records.
  - For a narrower drawer, set `sizes.utilities.width` to `408` in `~/.config/caelestia/shell-tokens.json`. The installer leaves your width preference alone.
- **Zero-fork shortcut**: `daemons/Shortcuts.qml` exposes `caelestia:launcherToggle` for instant `onPressed` toggling via Hyprland's `hl.dsp.global()`.

### Native Arrow Lake C++ Plugins (`patches/` + `build-native-plugins.sh`)
Rebuilds `caelestia-shell` 2.6.0's C++ QML plugins locally with `-O3 -march=native -mtune=native -fno-semantic-interposition`, `IPO/LTO`, and `-Wl,-O1,--as-needed,-z,now` into `~/.local/opt/caelestia-arrowlake/qml` (loaded cleanly via `QML_IMPORT_PATH` + `$ORIGIN:$ORIGIN/../lib` RUNPATHs — no `sudo`, no `LD_LIBRARY_PATH`, `/usr/lib` untouched). Patch contents (`patches/caelestia-shell-2.6.0-perf.patch`):
- **QtMultimedia-free `libcaelestia-models.so`**: replaces `QMediaFormat::supportedFileFormats()` with cached `QMimeDatabase().allMimeTypes()` + cached `QImageReader::supportedImageFormats()`. Eliminates `libQt6Multimedia.so`, `libffmpegmediaplugin.so`, and `libswscale.so` from startup (`Caelestia.Multimedia` stays available for lazy video wallpapers).
- **`dlopen`-split `aubio`, `cava`, and `libqalculate`**: moves them into tiny sibling shims (`libcaelestia-aubio.so` 16 KB, `libcaelestia-cava.so` 15 KB, `libcaelestia-qalc.so` 22 KB) loaded lazily via `dladdr` + `dlopen` only on first use. Drops `libaubio`, `libcava`, `libfftw3`, `libfftw3f`, `libqalculate`, `libavcodec`, `libavformat`, `libavutil`, `libswresample`, `libx265`, `librav1e`, `libdav1d`, `libsrt`, `libdvdnav`, `libdvdread`, `libSDL3`, `libsndfile`, and `libsamplerate` completely from startup and idle memory.
- **Lazy DSP threads & allocations**: `AudioProvider` defers starting its dedicated `QThread` until first `Service::ref()` (with leak-safe destructor); `BeatProcessor` and `CavaProcessor` defer `aubio_tempo` / `cava_init` allocations until processing starts.
- **PipeWire paused-stream 100 Hz bug fix**: `PipeWireWorker::handleTimeout` replaces the broken `expirations < 10` check with a real `m_pausedTicks` counter so paused streams actually enter idle mode.
- **Deferred `HyprExtras::refreshOptions()`**: skips fetching/parsing 410 Hyprland option descriptions (~90 KB) on startup.
- **`ImageAnalyser` grab leak fix**: connects `QQuickItemGrabResult::ready` with `Qt::SingleShotConnection`.

On Intel Core Ultra 7 255H (`-march=arrowlake`), AVX2 (`ymm`) counts increased across the rebuilt plugins (`shaders`: `263 → 521`, `blobs`: `154 → 236`, `services`: `1237 → 1585`, `config`: `2841 → 2895`).

### Systemd Drop-ins (`systemd/caelestia-shell.service.d/`)
- `30-intel-media.conf`: routes Qt FFmpeg HW decode/encode through Intel VAAPI.
- `40-intel-egl.conf`: pins `__EGL_VENDOR_LIBRARY_FILENAMES` to `50_mesa.json` so `qs` never loads NVIDIA EGL/shader-compiler libraries or probes a sleeping dGPU.
- `50-no-a11y.conf`: sets `QT_ACCESSIBILITY=0` and `QT_LINUX_ACCESSIBILITY_ALWAYS_ON=0` for the shell service only (benchmark: config load `490 ms → 399–423 ms`, startup CPU `2.16 s → 1.14 s`; remove if you use a screen reader such as Orca).
- `60-arrowlake-models.conf`: sets `QML_IMPORT_PATH=%h/.local/opt/caelestia-arrowlake/qml` to load the native LTO plugin tree.
- `70-jemalloc.conf` limits jemalloc to two arenas on builds that use it. Shell helpers inherit this setting. The application launcher clears it for scoped apps.

### Memory accounting and app lifetime

The systemd service total includes child processes, graphics buffers and filesystem cache. Check `inactive_file` in the service's `memory.stat` alongside `Pss`, `Anonymous` and `SwapPss` in the shell process's `smaps_rollup`. Graphics counts overlap with other memory measurements.

When the shell runs under systemd, the launcher starts desktop commands in separate user scopes under `app-graphical.slice`. This keeps applications running across shell restarts and accounts for their work separately. Creating a scope adds a short process launch delay. Run `tests/launcher-scope.sh` in an Omarchy session to check both regular and terminal entries with temporary fixtures.

The first wallpaper loads directly. Subsequent changes still use the configured transition. In six isolated starts per build against `d9b6cef`, the startup changes reduced median anonymous memory from 71.4 to 64.8 MiB and i915 render time from 30.1 to 6.5 ms. Tests used a static wallpaper, a noninteractive drawer window and 20 synthetic notifications. Samples were taken 1.25 seconds after the wallpaper settled.

### Additional QML Wins (v2)
- `Colours.qml`: gates `ImageAnalyser` on `root.transparency.enabled` (avoids duplicate 1920×1080 PNG decode / ~7.9 MiB transient CPU alloc).
- `SmartVisual.qml`: defaults `mipmap: false` (~2.6 MiB GPU texture saved on desktop wallpaper) and accepts `sourceSize` — thumbnails in `WallpaperItem`, `WallItem`, and `FolderContents` now decode at display size (~10.5 MiB → ~0.3 MiB each).
- `WallpaperImpl.qml`: releases `capture1`/`capture2` `sourceItem` references after transition completion.
- `dashboard/dash/Media.qml` & `dashboard/media/CoverVisualiser.qml`: gate `ServiceRef.service` on `Players.active?.isPlaying`.

## Install

```bash
git clone https://github.com/Priyansh4444/caelestia-marchy.git
cd caelestia-marchy
./install.sh
systemctl --user restart caelestia-shell.service
```

`install.sh` backs up any existing `~/.config/quickshell/caelestia` under `~/.local/state/caelestia-marchy/backups/`, compiles and installs `qs-fast-ipc` and `qs-net-watch` to `~/.local/bin/`, copies the fork, and installs the systemd drop-ins.

For zero-fork Hyprland keybindings, see [hypr/bindings.example.lua](hypr/bindings.example.lua).

## Further Speed Ideas
- Strip `libQt6Multimedia` link from upstream `caelestia-shell`'s `libcaelestia-models.so` C++ library (the last reason `libQt6Multimedia.so` + `libffmpegmediaplugin.so` still map on startup).
- Replace `caelestia scheme set` / `wallpaper` Python CLI invocations with a tiny native helper or direct IPC if you switch themes/wallpapers frequently.
- Optional: set `QT_ACCESSIBILITY=0` / `QT_LINUX_ACCESSIBILITY_ALWAYS_ON=0` in a service drop-in if you do not use AT-SPI screen readers.
- Optional: cap `QThreadPool::globalInstance()->setMaxThreadCount()` in Quickshell/Caelestia if rapid drawer bursts spike pooled threads.
- Keep `appearance.transparency.enabled: false`, `border.thickness: 0`, and `bar.persistent: false` in `~/.config/caelestia/shell.json` for minimum FBO and render-thread overhead.

## License

GPL-3.0 — same as upstream [caelestia-shell](https://github.com/caelestia-dots/shell). See [LICENSE](LICENSE).
