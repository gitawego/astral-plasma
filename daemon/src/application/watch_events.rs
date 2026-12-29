use crate::application::wine_mpris::{
    parse_wine_media, WineMprisService, WineMprisSlot, WINE_MPRIS_BUS_NAME,
};
use crate::domain::app_identity::{
    is_shell_owned_surface, shared_index, shell_classes_js, should_skip_taskbar,
};
use crate::domain::branding;
use crate::domain::model::{
    ActiveWindowPayload, FullStatePayload, TrayItem, TrayPayload, Window, WindowMeta,
    WindowsListPayload,
};
use crate::domain::ports::{DynResult, TrayPort, WindowManagerPort};
use crate::infrastructure::media::WinePlayerRegistry;
use futures_util::StreamExt;
use serde_json::Value;
use std::collections::HashSet;
use std::fs;
use std::io::Write;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::Arc;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncReadExt, BufReader};
use tokio::sync::Mutex;
use zbus::connection::Builder;

pub fn emit_stdout_line(line: &str) {
    println!("{}", line);
    let _ = std::io::stdout().flush();
}

const KWIN_SCRIPT_NAME: &str = branding::KWIN_SCRIPT_WATCHER;

/// Does this resolved window belong to a Wine media player?
///
/// KWin's pushed list carries raw `resourceClass` (`cloudmusic.exe`), but the
/// `Window` model stores the *resolved* identity: for the live NetEase window
/// that is `app_id/desktop_file/app_name = "网易云音乐"`, with the Wine icon
/// path in `icon_name`. Checking only `.exe` on the resolved fields missed it
/// and the lazily-attached MPRIS bridge never appeared. Match the shared
/// player registry against every identity field (plus the `.exe` marker) so
/// detection does not depend on one locale's display name.
pub fn window_is_wine_media(window: &Window) -> bool {
    let registry = WinePlayerRegistry::new();
    let fields = [
        &window.app_id,
        &window.desktop_file,
        &window.icon_name,
        &window.app_name,
    ];
    fields.iter().any(|field| {
        crate::infrastructure::x11_input::is_wine_class(field)
            || registry.is_wine_media_window(field, "")
    })
}

/// Identifier tokens inside the KWin JavaScript. Rust values cannot be
/// interpolated into a raw JS literal without escaping every brace, so the
/// scripts carry explicit tokens and [`render_kwin_script`] substitutes them.
const TOKEN_DBUS_NAME: &str = "@DBUS_WATCHER_NAME@";
const TOKEN_SHELL_CLASSES: &str = "@SHELL_WINDOW_CLASSES@";

/// Substitute branding identifiers into a KWin JavaScript template.
fn render_kwin_script(template: &str) -> String {
    template
        .replace(TOKEN_DBUS_NAME, branding::DBUS_WATCHER_NAME)
        .replace(TOKEN_SHELL_CLASSES, &shell_classes_js())
}

pub struct DaemonState {
    pub cached_windows: Vec<Window>,
    pub cached_tray: Vec<TrayItem>,
    /// Registration identity of [`DaemonState::cached_tray`]: what the watcher's
    /// list looked like when the tray was last pushed. The live list is compared
    /// against it to decide whether a re-query is worth its cost.
    pub tray_registered_keys: Vec<String>,
    pub active_title: String,
    pub active_material_icon: String,
    pub active_icon_name: String,
    pub active_app_id: String,
    pub active_id: String,
    /// Raw window class of the active window, used by the Xwayland focus guard.
    pub active_cls: String,
}

impl Default for DaemonState {
    fn default() -> Self {
        Self {
            cached_windows: Vec::new(),
            cached_tray: Vec::new(),
            tray_registered_keys: Vec::new(),
            active_title: "Desktop".to_string(),
            active_material_icon: "desktop_windows".to_string(),
            active_icon_name: String::new(),
            active_app_id: String::new(),
            active_id: String::new(),
            active_cls: String::new(),
        }
    }
}

/// Whitelisted shell IPC actions the desktop may trigger through the daemon.
///
/// A KWin script cannot launch processes, and kglobalaccel's `invokeShortcut` on
/// a `.desktop` service only emits a signal - nobody launches the entry (Plasma's
/// own panel does that for the shortcuts it registers). So the shortcut forwards
/// here and the daemon runs the shell's IPC command. The names are a whitelist:
/// a D-Bus method that executes arbitrary commands would be a privilege hole.
pub fn shell_ipc_arguments(action: &str) -> Option<Vec<&'static str>> {
    match action {
        "launcher.toggle" => Some(vec!["call", "launcher", "toggle"]),
        "launcher.wallpaper" => Some(vec!["call", "launcher", "open", "wallpaper"]),
        "dashboard.toggle" => Some(vec!["call", "dashboard", "toggle"]),
        "settings.toggle" => Some(vec!["call", "settings", "toggle"]),
        "overview.toggle" => Some(vec!["call", "overview", "toggle"]),
        "assistant.toggle" => Some(vec!["call", "assistant", "toggle"]),
        _ => None,
    }
}

/// How long a shortcut's shell IPC call may take before it is abandoned.
///
/// A shell that is reloading can leave `quickshell ipc` waiting; the daemon
/// must not wait with it (see [`run_shell_ipc_command`]).
pub const SHELL_IPC_TIMEOUT: Duration = Duration::from_secs(5);

/// Runs one whitelisted shell IPC action with a hard deadline.
///
/// This used to be a blocking `std::process::Command::status()` with no
/// timeout inside the async `ShellIpc` handler. When the shell was slow to
/// answer (a reload, a busy IPC thread), the handler blocked and the whole
/// `WindowWatcher` interface queued behind it - every subsequent shortcut call
/// silently did nothing until it recovered. An async child keeps the interface
/// free, and the deadline bounds the wait.
/// Runs a blocking port call without parking a tokio worker.
///
/// The desktop ports shell out (`qdbus6`, `busctl`, `bash`, KWin scripting) and
/// several of them take seconds to return. Calling them inline parks a runtime
/// worker thread, and a worker parked in a syscall stops polling the tokio I/O
/// and timer drivers: every D-Bus reply, `sleep`, `interval` and shortcut in the
/// process then freezes while the process stays alive. That is the failure this
/// helper exists to prevent, so every blocking port call made from an async
/// context goes through it.
pub async fn blocking<T, F>(work: F) -> T
where
    F: FnOnce() -> T + Send + 'static,
    T: Send + 'static,
{
    match tokio::task::spawn_blocking(work).await {
        Ok(value) => value,
        Err(error) => std::panic::resume_unwind(error.into_panic()),
    }
}

pub async fn run_shell_ipc_command(
    binary: &str,
    directory: &Path,
    arguments: &[&str],
    timeout: Duration,
) -> bool {
    let mut command = tokio::process::Command::new(binary);
    command.arg("ipc").arg("-p").arg(directory).args(arguments);
    match tokio::time::timeout(timeout, command.status()).await {
        Ok(Ok(status)) => status.success(),
        Ok(Err(error)) => {
            eprintln!("[shell-ipc] cannot run {binary}: {error}");
            false
        }
        Err(_) => {
            eprintln!(
                "[shell-ipc] {binary} did not answer within {:?}; abandoning the call",
                timeout
            );
            false
        }
    }
}

/// Serves the window/tray event interface. Cheap to clone: every field is a
/// shared handle, so a connection attempt can be retried without rebuilding
/// state.
#[derive(Clone)]
pub struct WatcherService {
    state: Arc<Mutex<DaemonState>>,
    /// Filled asynchronously: the bridge may first have to wait for a previous
    /// shell instance to release its singleton bus name.
    wine_mpris: WineMprisSlot,
    tray: Arc<dyn TrayPort>,
}

impl WatcherService {
    /// The Wine MPRIS bridge, re-created by the supervisor whenever it loses the
    /// bus name. Shared with the bridge task, which owns it for the session.
    fn bridge(&self) -> Option<Arc<WineMprisService>> {
        self.wine_mpris.read().ok().and_then(|guard| guard.clone())
    }
}

#[zbus::interface(name = "org.astralplasma.WindowWatcher")]
impl WatcherService {
    /// Run a whitelisted shell IPC action (the KWin shortcut script's target).
    #[zbus(name = "ShellIpc")]
    async fn shell_ipc(&self, action: &str) -> bool {
        let Some(arguments) = shell_ipc_arguments(action) else {
            eprintln!("[shell-ipc] refused unknown action {action:?}");
            return false;
        };

        // The shell was started from the checkout (development) or from the
        // extracted package (installed); both are addressed the same way.
        let directory = crate::application::shell_lifecycle::shell_config_dir();

        let ok =
            run_shell_ipc_command("quickshell", &directory, &arguments, SHELL_IPC_TIMEOUT).await;
        if !ok {
            eprintln!(
                "[shell-ipc] {action} failed (no running shell at {})",
                directory.display()
            );
        }
        ok
    }

    // zbus dispatches method calls one at a time, and the desktop state machine
    // depends on that: an activation must be applied before the window list that
    // follows it, or a list captured before the activation re-marks the previous
    // window as active and the indicator sticks. Handlers therefore stay inline
    // and keep their order - the work that used to park a runtime worker (X11
    // focus calls, icon/desktop-entry lookups, tray queries) is moved to the
    // blocking pool instead, so the dispatch never blocks without going
    // concurrent.
    #[zbus(name = "WindowActivated")]
    async fn window_activated(&self, title: &str, cls: &str, app: &str, wid: &str) {
        // Wine windows are X11 clients: activating one leaves Xwayland's
        // keyboard focus on it, and KWin keeps forwarding keys there once a
        // native window becomes active - so typing in a Wayland app would also
        // drive the Wine app (Enter in a chat box would press its play button).
        // Hand the X11 focus back as soon as the Wine window is no longer
        // active; the periodic guard below keeps enforcing it, because Wine
        // re-asserts its focus right after it is cleared.
        {
            let mut st = self.state.lock().await;
            st.active_cls = cls.to_string();
        }
        crate::infrastructure::x11_input::release_stale_wine_focus(cls);

        if let Some(mpris) = self.bridge() {
            if let Some(media) = parse_wine_media(title, cls) {
                let _ = mpris.update_media(&media).await;
            }
        }

        // Defence in depth: the KWin script already suppresses shell surfaces, but
        // this interface is independently addressable on the bus, so re-check here.
        // A shell surface must never overwrite the genuine active application.
        if is_shell_owned_surface(cls, app, title) {
            return;
        }

        let meta = crate::application::window_identity::resolve_window_identity(
            Some(&shared_index()),
            title,
            cls,
            app,
            "",
        );
        let mut st = self.state.lock().await;

        let clean_wid = wid.trim_matches(|c| c == '{' || c == '}');

        st.active_title = meta.app_name.clone();
        st.active_material_icon = meta.material_icon.clone();
        st.active_icon_name = meta.icon_name.clone();
        st.active_app_id = meta.app_id.clone();
        st.active_id = clean_wid.to_string();

        let mut found = false;
        for w in &mut st.cached_windows {
            let w_clean_id = w.id.trim_matches(|c| c == '{' || c == '}');
            if !clean_wid.is_empty() && w_clean_id == clean_wid {
                w.is_active = true;
                w.title = title.to_string();
                found = true;
            } else {
                w.is_active = false;
            }
        }

        if !found && !clean_wid.is_empty() {
            st.cached_windows.push(Window {
                id: clean_wid.to_string(),
                title: title.to_string(),
                app_name: meta.app_name.clone(),
                icon_name: meta.icon_name.clone(),
                material_icon: meta.material_icon.clone(),
                app_id: meta.app_id.clone(),
                desktop_file: meta.desktop_file.clone(),
                is_active: true,
                is_maximized: false,
                is_fullscreen: false,
                desktop_ids: Vec::new(),
                on_all_desktops: false,
            });
        }

        let has_max = st
            .cached_windows
            .iter()
            .any(|w| w.is_maximized || w.is_fullscreen);
        let payload = ActiveWindowPayload {
            msg_type: "active".to_string(),
            active_title: meta.app_name,
            active_material_icon: meta.material_icon,
            active_icon_name: meta.icon_name,
            active_app_id: meta.app_id,
            active_id: clean_wid.to_string(),
            windows: st.cached_windows.clone(),
            has_maximized_window: has_max,
        };

        if let Ok(serialized) = serde_json::to_string(&payload) {
            emit_stdout_line(&serialized);
        }
    }

    #[zbus(name = "UpdateWinePlaybackStatus")]
    async fn update_wine_playback_status(&self, is_playing: bool) {
        if let Some(mpris) = self.bridge() {
            let _ = mpris.update_playback_status(is_playing).await;
        }
    }

    #[zbus(name = "UpdateWindowList")]
    async fn update_window_list(&self, json_str: &str) {
        // Cache the raw push: `query_windows()` consumes it instead of asking
        // KWin to compile and run a throwaway script per query, which is what
        // stalls the compositor's main thread (and its global shortcuts).
        crate::infrastructure::kwin_adapter::store_pushed_window_list(json_str);

        let Ok(raw) = serde_json::from_str::<Value>(json_str) else {
            return;
        };
        let Some(items) = raw.as_array() else {
            return;
        };

        let index = shared_index();
        let mut enriched = Vec::new();
        let mut st = self.state.lock().await;
        let mut seen_ids = HashSet::new();
        let mut kwin_active_window_meta: Option<(String, WindowMeta)> = None;

        for item in items {
            let raw_wid = item["id"].as_str().unwrap_or_default();
            let wid = raw_wid.trim_matches(|c| c == '{' || c == '}').to_string();
            if wid.is_empty() || seen_ids.contains(&wid) {
                continue;
            }
            seen_ids.insert(wid.clone());

            let t = item["title"].as_str().unwrap_or_default();
            let c = item["cls"].as_str().unwrap_or_default();
            let a = item["app"].as_str().unwrap_or_default();
            let pid = item["pid"].as_u64().map(|p| p as u32);

            if should_skip_taskbar(item["skipTaskbar"].as_bool().unwrap_or(false), c, a, t) {
                continue;
            }

            let meta = crate::application::window_identity::resolve_window_identity_for_pid(
                Some(&index),
                t,
                c,
                a,
                "",
                pid,
            );

            let is_kwin_active = item["active"].as_bool().unwrap_or(false);
            if is_kwin_active {
                kwin_active_window_meta = Some((wid.clone(), meta.clone()));
            }

            let is_maximized = item["maximized"].as_bool().unwrap_or(false);
            let is_fullscreen = item["fullScreen"].as_bool().unwrap_or(false);
            let desktop_ids: Vec<String> = item["desktopIds"]
                .as_array()
                .map(|arr| {
                    arr.iter()
                        .filter_map(|v| v.as_str().map(|s| s.to_string()))
                        .collect()
                })
                .unwrap_or_default();
            let on_all_desktops = item["onAllDesktops"].as_bool().unwrap_or(false);

            enriched.push(Window {
                id: wid,
                title: t.to_string(),
                app_name: meta.app_name,
                icon_name: meta.icon_name,
                material_icon: meta.material_icon,
                app_id: meta.app_id,
                desktop_file: meta.desktop_file,
                is_active: is_kwin_active,
                is_maximized,
                is_fullscreen,
                desktop_ids,
                on_all_desktops,
            });
        }

        // If KWin reported an active window, update the daemon's active state from it.
        // If KWin reported NO active window (e.g. desktop clicked or active window closed),
        // check whether the previous st.active_id still exists among windows.
        if let Some((active_wid, meta)) = kwin_active_window_meta {
            st.active_id = active_wid;
            st.active_title = meta.app_name;
            st.active_material_icon = meta.material_icon;
            st.active_icon_name = meta.icon_name;
            st.active_app_id = meta.app_id;
        } else {
            let active_wid = st.active_id.trim_matches(|c| c == '{' || c == '}');
            let still_exists =
                !active_wid.is_empty() && enriched.iter().any(|w| w.id == active_wid);
            if still_exists {
                for w in &mut enriched {
                    if w.id == active_wid {
                        w.is_active = true;
                    }
                }
            } else if enriched.is_empty() {
                st.active_id.clear();
                st.active_title = "Desktop".to_string();
                st.active_material_icon = "desktop_windows".to_string();
                st.active_icon_name.clear();
                st.active_app_id.clear();
            }
        }

        st.cached_windows = enriched.clone();

        let has_max = enriched.iter().any(|w| w.is_maximized || w.is_fullscreen);
        let payload = WindowsListPayload {
            msg_type: "windows".to_string(),
            windows: enriched,
            active_title: st.active_title.clone(),
            active_material_icon: st.active_material_icon.clone(),
            active_icon_name: st.active_icon_name.clone(),
            active_app_id: st.active_app_id.clone(),
            active_id: st.active_id.clone(),
            has_maximized_window: has_max,
        };

        if let Ok(serialized) = serde_json::to_string(&payload) {
            emit_stdout_line(&serialized);
        }

        if let Some(mpris) = self.bridge() {
            for item in items {
                let t = item["title"].as_str().unwrap_or_default();
                let c = item["cls"].as_str().unwrap_or_default();
                if let Some(media) = parse_wine_media(t, c) {
                    let _ = mpris.update_media(&media).await;
                    break;
                }
            }
        }
    }

    #[zbus(name = "MediaWindowChanged")]
    async fn media_window_changed(&self, caption: &str, cls: &str) {
        if let Some(mpris) = self.bridge() {
            if let Some(media) = parse_wine_media(caption, cls) {
                let _ = mpris.update_media(&media).await;
            }
        }
    }

    async fn window_list_changed(&self) {
        let wm = crate::infrastructure::desktop_factory::create_window_manager_port();
        let query_res = blocking(move || wm.query_windows()).await;
        if let Ok((windows, active_opt)) = query_res {
            let mut st = self.state.lock().await;
            st.cached_windows = windows.clone();
            if let Some(act) = active_opt {
                st.active_title = act.app_name;
                st.active_material_icon = act.material_icon;
                st.active_icon_name = act.icon_name;
                st.active_app_id = act.app_id;
                st.active_id = act.id;
            }
            let has_max = windows
                .iter()
                .any(|w| w.is_active && (w.is_maximized || w.is_fullscreen));
            let payload = WindowsListPayload {
                msg_type: "windows".to_string(),
                windows,
                active_title: st.active_title.clone(),
                active_material_icon: st.active_material_icon.clone(),
                active_icon_name: st.active_icon_name.clone(),
                active_app_id: st.active_app_id.clone(),
                active_id: st.active_id.clone(),
                has_maximized_window: has_max,
            };
            if let Ok(serialized) = serde_json::to_string(&payload) {
                emit_stdout_line(&serialized);
            }
        }
    }

    #[zbus(name = "RefreshTray")]
    async fn refresh_tray(&self) {
        let tray_port = Arc::clone(&self.tray);
        if let Ok(new_tray) = blocking(move || tray_port.query_tray()).await {
            let mut st = self.state.lock().await;
            // Re-baseline the registrations this push reflects, so the periodic
            // check compares against what the shell actually has.
            st.tray_registered_keys = tray_item_keys(&new_tray);
            st.cached_tray = new_tray.clone();
            let payload = TrayPayload {
                msg_type: "tray".to_string(),
                tray: new_tray,
            };
            if let Ok(serialized) = serde_json::to_string(&payload) {
                emit_stdout_line(&serialized);
            }
        }
    }
}

/// How often the KWin watcher script is checked in-process (zbus method call,
/// no subprocess) as a safety net for a compositor restart. Registration and
/// tray changes are event-driven through D-Bus signals instead of polls.

/// Sorted, de-duplicated identity of a set of tray registrations.
///
/// Order and duplicates are not identity: the watcher can report the same
/// registration twice and in any order, and treating that as a change would
/// re-query every item on every tick forever.
pub fn tray_registration_keys(raw: &[String]) -> Vec<String> {
    let mut keys: Vec<String> = raw
        .iter()
        .map(|key| key.trim().to_string())
        .filter(|key| !key.is_empty())
        .collect();
    keys.sort();
    keys.dedup();
    keys
}

/// Registration identity of the tray items the daemon last pushed.
pub fn tray_item_keys(items: &[TrayItem]) -> Vec<String> {
    let raw: Vec<String> = items
        .iter()
        .map(|item| format!("{}{}", item.service, item.path))
        .collect();
    tray_registration_keys(&raw)
}

/// Did the live registrations change since the tray was last pushed?
pub fn tray_registrations_changed(pushed: &[String], live: &[String]) -> bool {
    tray_registration_keys(live) != tray_registration_keys(pushed)
}

pub fn get_kwin_watcher_script() -> String {
    render_kwin_script(
        r#"
// A window that asked not to appear in a taskbar (EWMH skipTaskbar), or one of
// the shell's own layer surfaces, must never be reported as the active window.
// Hovering a drawer or opening a popout can make such a surface KWin's "active
// window"; without this filter the dock's active-app pill shows a bogus
// "Quickshell" entry instead of the program the user is actually working in.
function isShellSurface(c) {
    if (!c) return true;
    try {
        if (c.skipTaskbar) return true;
    } catch(e) {}
    var cls = ("" + (c.resourceClass || "")).toLowerCase();
    var app = ("" + (c.desktopFileName || "")).toLowerCase();
    var known = @SHELL_WINDOW_CLASSES@;
    for (var pass = 0; pass < 2; pass++) {
        var v = pass === 0 ? cls : app;
        if (!v) continue;
        for (var i = 0; i < known.length; i++) {
            if (v === known[i] || v.indexOf(known[i] + ".") === 0 || v.indexOf(known[i] + "-") === 0) {
                return true;
            }
        }
    }
    return false;
}

// KWin does NOT hand activation back when a layer surface stops grabbing it:
// after a drawer closes, `workspace.activeWindow` stays on the (now invisible)
// shell surface indefinitely. That starves the whole watcher - no further
// windowActivated events ever fire - so the dock would sit frozen on whatever app
// happened to be active before the interaction.
//
// The shell must therefore release activation explicitly. Restoring the last real
// window we saw returns focus where the user expects it, and re-arms the watcher.
var lastRealWindow = null;

function restoreActivationAfterShellSurface() {
    try {
        var cur = workspace.activeWindow;
        if (cur && !isShellSurface(cur)) return;   // nothing to do
        if (lastRealWindow && lastRealWindow.normalWindow && lastRealWindow.caption) {
            workspace.activeWindow = lastRealWindow;
        } else {
            // Fall back to the topmost real window on the current desktop.
            var wins = workspace.stackingOrder || [];
            for (var i = wins.length - 1; i >= 0; i--) {
                var w = wins[i];
                if (w.normalWindow && w.caption && !isShellSurface(w)) {
                    workspace.activeWindow = w;
                    break;
                }
            }
        }
    } catch(e) {}
}

function notifyActive(c) {
    try {
        if (c && isShellSurface(c)) {
            // A shell surface took activation. Do NOT report it as the active
            // application. We do not restore activation here either: the only
            // surface that legitimately requests keyboard focus is the power
            // confirmation modal, and yanking activation away from it would break
            // its Enter/Escape handling. Restoration is an explicit, timed action
            // (see the `focus restore` CLI), invoked when the modal closes.
            return;
        }
        if (c) {
            lastRealWindow = c;
            callDBus("@DBUS_WATCHER_NAME@", "/Watcher", "@DBUS_WATCHER_NAME@", "WindowActivated",
                     "" + (c.caption || ""),
                     "" + (c.resourceClass || ""),
                     "" + (c.desktopFileName || ""),
                     ("" + c.internalId).replace("{","").replace("}",""));
        } else {
            callDBus("@DBUS_WATCHER_NAME@", "/Watcher", "@DBUS_WATCHER_NAME@", "WindowActivated",
                     "Desktop", "", "", "");
        }
    } catch(e) {}
}

function getWindowList() {
    var cur = workspace.currentDesktop;
    var wins = workspace.windowList();
    var res = [];
    var activeId = workspace.activeWindow ? ("" + workspace.activeWindow.internalId).replace("{","").replace("}","") : "";
    for (var i = 0; i < wins.length; i++) {
        var w = wins[i];
        var isShell = false;
        try { isShell = !!w.skipTaskbar; } catch(e) {}
        if (!isShell) {
            var wcls = ("" + (w.resourceClass || "")).toLowerCase();
            if (wcls === "quickshell" || wcls === "org.quickshell") isShell = true;
        }
        if (!isShell && w.normalWindow && w.caption) {
            var onCurrent = w.desktops ? (w.desktops.indexOf(cur) !== -1 || w.onAllDesktops) : true;
            var dIds = [];
            if (w.desktops) {
                for (var j = 0; j < w.desktops.length; j++) {
                    var d = w.desktops[j];
                    dIds.push(d ? (d.id || ("" + d)) : "");
                }
            }
            res.push({
                id: ("" + w.internalId).replace("{","").replace("}",""),
                title: "" + (w.caption || ""),
                cls: "" + (w.resourceClass || ""),
                app: "" + (w.desktopFileName || ""),
                pid: w.pid || 0,
                active: ("" + w.internalId).replace("{","").replace("}","") === activeId,
                maximized: (w.maximizeMode === 3) && !w.minimized && onCurrent,
                fullScreen: Boolean(w.fullScreen) && !w.minimized && onCurrent,
                skipTaskbar: isShell,
                desktopIds: dIds,
                onAllDesktops: Boolean(w.onAllDesktops)
            });
        }
    }
    return res;
}

function notifyList() {
    try {
        var list = getWindowList();
        callDBus("@DBUS_WATCHER_NAME@", "/Watcher", "@DBUS_WATCHER_NAME@", "UpdateWindowList", JSON.stringify(list));
    } catch(e) {}
}

function notifyMedia(c) {
    try {
        if (c) {
            callDBus("@DBUS_WATCHER_NAME@", "/Watcher", "@DBUS_WATCHER_NAME@", "MediaWindowChanged",
                     "" + (c.caption || ""),
                     "" + (c.resourceClass || ""));
        }
    } catch(e) {}
}

function isWineMediaWindow(c) {
    if (!c) return false;
    var cls = ("" + (c.resourceClass || "")).toLowerCase();
    var app = ("" + (c.desktopFileName || "")).toLowerCase();
    var known = [
        "cloudmusic", "netease", "qqmusic", "tencent", "spotify",
        "kugou", "kuwo", "kwmusic", "foobar2000", "aimp", "musicbee",
        "yesplaymusic"
    ];
    for (var i = 0; i < known.length; i++) {
        if (cls.indexOf(known[i]) !== -1 || app.indexOf(known[i]) !== -1) {
            return true;
        }
    }
    return false;
}

function connectWindow(c) {
    if (!c || c._astralPlasmaHooked) return;
    c._astralPlasmaHooked = true;
    try {
        c.captionChanged.connect(function() {
            if (workspace.activeWindow === c) {
                notifyActive(c);
            }
            if (isWineMediaWindow(c)) {
                notifyMedia(c);
            }
        });
        c.maximizedChanged.connect(function() { notifyList(); });
        c.fullScreenChanged.connect(function() { notifyList(); });
        c.minimizedChanged.connect(function() { notifyList(); });
        c.desktopsChanged.connect(function() { notifyList(); });
        if (isWineMediaWindow(c)) {
            notifyMedia(c);
        }
    } catch(e) {}
}

function onActiveChanged(c) {
    connectWindow(c);
    notifyActive(c);
}

workspace.windowActivated.connect(onActiveChanged);
workspace.windowAdded.connect(function(c) {
    connectWindow(c);
    notifyList();
});
workspace.windowRemoved.connect(notifyList);
try {
    workspace.currentDesktopChanged.connect(function() { notifyList(); });
} catch(e) {}

try {
    var wins = workspace.stackingOrder;
    for (var i = 0; i < wins.length; i++) {
        connectWindow(wins[i]);
    }
} catch(e) {}

notifyActive(workspace.activeWindow);
notifyList();
"#,
    )
}

/// One-shot KWin script that hands activation back to the user's real window.
///
/// Used by `astral-plasma focus restore`. KWin does not reassign activation when
/// a layer surface stops requesting keyboard focus, so after the power modal
/// closes the compositor would otherwise leave its invisible full-screen surface
/// as the active window - freezing the dock's active-app display and starving the
/// watcher of `windowActivated` events.
pub fn get_focus_restore_script() -> String {
    render_kwin_script(
        r#"
var wins = workspace.stackingOrder || workspace.windowList();
var target = null;
var known = @SHELL_WINDOW_CLASSES@;
function isShell(c) {
    if (!c) return true;
    try { if (c.skipTaskbar) return true; } catch(e) {}
    var v = ("" + (c.resourceClass || "")).toLowerCase();
    var a = ("" + (c.desktopFileName || "")).toLowerCase();
    for (var i = 0; i < known.length; i++) {
        for (var j = 0; j < 2; j++) {
            var s = j === 0 ? v : a;
            if (!s) continue;
            if (s === known[i] || s.indexOf(known[i] + ".") === 0 || s.indexOf(known[i] + "-") === 0) {
                return true;
            }
        }
    }
    return false;
}
// Prefer the most recently used real window, which is what the user expects.
for (var i = wins.length - 1; i >= 0; i--) {
    var w = wins[i];
    if (w.normalWindow && w.caption && !isShell(w)) { target = w; break; }
}
if (target) {
    workspace.activeWindow = target;
    console.warn("ASTRAL_PLASMA_FOCUS_RESTORED:" + target.resourceClass);
} else {
    console.warn("ASTRAL_PLASMA_FOCUS_RESTORED:none");
}
"#,
    )
}

pub fn cleanup_kwin_script() {
    let _ = Command::new("qdbus6")
        .args([
            "org.kde.KWin",
            "/Scripting",
            "org.kde.kwin.Scripting.unloadScript",
            KWIN_SCRIPT_NAME,
        ])
        .output();
}

pub async fn run_event_daemon() -> DynResult<()> {
    // A test session has no compositor, no session bus and no desktop to
    // integrate with. The lifecycle tests spawn this command to observe what a
    // start and a signal do to the *configuration*, so keep that path real and
    // skip everything that would need a live session.
    if branding::test_mode() {
        return run_test_session().await;
    }

    #[cfg(target_os = "linux")]
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }
    if crate::infrastructure::desktop_factory::detect_compositor()
        == crate::infrastructure::desktop_factory::CompositorKind::KWin
    {
        blocking(cleanup_kwin_script).await;
    }

    let state = Arc::new(Mutex::new(DaemonState::default()));
    let wm = crate::infrastructure::desktop_factory::create_window_manager_port();
    let tray_port = crate::infrastructure::desktop_factory::create_tray_port();

    // Query initial state. Both ports run KWin scripting / `busctl`, so they
    // belong on the blocking pool (see `blocking`).
    let initial_wm = Arc::clone(&wm);
    let (initial_wins, initial_active) = blocking(move || initial_wm.query_windows())
        .await
        .unwrap_or_default();
    let initial_tray_port = Arc::clone(&tray_port);
    let initial_tray = blocking(move || initial_tray_port.query_tray())
        .await
        .unwrap_or_default();

    {
        let mut st = state.lock().await;
        st.cached_windows = initial_wins.clone();
        st.cached_tray = initial_tray.clone();
        st.tray_registered_keys = tray_item_keys(&initial_tray);

        if let Some(act) = &initial_active {
            st.active_title = act.app_name.clone();
            st.active_material_icon = act.material_icon.clone();
            st.active_icon_name = act.icon_name.clone();
            st.active_app_id = act.app_id.clone();
            st.active_id = act.id.clone();
        } else if let Some(first) = initial_wins.first() {
            st.active_title = first.app_name.clone();
            st.active_material_icon = first.material_icon.clone();
            st.active_icon_name = first.icon_name.clone();
            st.active_app_id = first.app_id.clone();
            st.active_id = first.id.clone();
        }

        let has_max = st
            .cached_windows
            .iter()
            .any(|w| w.is_maximized || w.is_fullscreen);
        let full_payload = FullStatePayload {
            windows: st.cached_windows.clone(),
            tray: st.cached_tray.clone(),
            active_title: st.active_title.clone(),
            active_material_icon: st.active_material_icon.clone(),
            active_icon_name: st.active_icon_name.clone(),
            active_app_id: st.active_app_id.clone(),
            active_id: st.active_id.clone(),
            has_maximized_window: has_max,
        };

        if let Ok(serialized) = serde_json::to_string(&full_payload) {
            emit_stdout_line(&serialized);
        }
    }

    // The bridge is a session singleton. A shell reload starts this daemon
    // before the outgoing one has necessarily released the bus name, and a
    // lost race must not cost the session its Wine player: retry in the
    // background while the rest of the daemon starts serving.
    let wine_mpris: WineMprisSlot = Arc::new(std::sync::RwLock::new(None));
    {
        let slot = Arc::clone(&wine_mpris);
        let wine_state = Arc::clone(&state);
        tokio::spawn(async move {
            // Attach only when a Wine window actually exists. Previously the
            // bridge always owned `org.mpris.MediaPlayer2.cloudmusic`, so every
            // MPRIS client (and the shell's own player arbitration) saw a
            // phantom stopped/playing NetEase player all session long. Once
            // attached it stays alive for the session so background Wine
            // playback is not lost when its window closes.
            let mut wait = Duration::ZERO;
            let mut attach_failures = 0u32;
            loop {
                if !wait.is_zero() {
                    tokio::time::sleep(wait).await;
                }
                wait = Duration::from_secs(5);

                let healthy = match slot.read().ok().and_then(|guard| guard.clone()) {
                    Some(service) => service.is_name_owner().await,
                    None => false,
                };
                if healthy {
                    continue;
                }

                let current_windows = {
                    let st = wine_state.lock().await;
                    if st.cached_windows.iter().any(window_is_wine_media) {
                        st.cached_windows.clone()
                    } else {
                        Vec::new()
                    }
                };
                if current_windows.is_empty() {
                    continue;
                }

                match WineMprisService::new().await {
                    Ok(service) => {
                        attach_failures = 0;
                        let service = Arc::new(service);
                        for w in &current_windows {
                            if let Some(media) = parse_wine_media(&w.title, &w.app_id)
                                .or_else(|| parse_wine_media(&w.title, &w.icon_name))
                                .or_else(|| parse_wine_media(&w.title, &w.app_name))
                            {
                                let _ = service.update_media(&media).await;
                                break;
                            }
                        }
                        eprintln!(
                            "[{}] Wine MPRIS bridge attached as {}",
                            branding::APP_NAME,
                            WINE_MPRIS_BUS_NAME
                        );
                        if let Ok(mut guard) = slot.write() {
                            *guard = Some(service);
                        }
                    }
                    Err(error) => {
                        eprintln!(
                            "[{}] Wine MPRIS bridge reconnecting: {}",
                            branding::APP_NAME,
                            error
                        );
                        // A shell reload races the outgoing watcher for the bus
                        // name; retry quickly instead of leaving the music
                        // player missing for another 5 seconds.
                        attach_failures += 1;
                        wait = if attach_failures <= 8 {
                            Duration::from_millis(250)
                        } else {
                            attach_failures = 0;
                            Duration::from_secs(5)
                        };
                    }
                }
            }
        });
    }

    // Register DBus server
    let watcher_service = WatcherService {
        state: Arc::clone(&state),
        wine_mpris: Arc::clone(&wine_mpris),
        tray: Arc::clone(&tray_port),
    };

    // The watcher name is a singleton too: during a reload the outgoing daemon
    // may still hold it for a moment, and losing it would leave the taskbar
    // frozen for the rest of the session.
    let _conn: zbus::Connection =
        crate::application::retry::retry_async(120, Duration::from_millis(250), || {
            let service = watcher_service.clone();
            async move {
                let conn: zbus::Connection = Builder::session()?
                    .name(branding::DBUS_WATCHER_NAME)?
                    .serve_at(branding::DBUS_WATCHER_PATH, service)?
                    .build()
                    .await?;
                Ok::<zbus::Connection, crate::domain::ports::DynError>(conn)
            }
        })
        .await?;

    // The tray is a live list. StatusNotifierWatcher emits Registered/Unregistered
    // signals; subscribe to them instead of polling registrations every 3s and
    // re-querying every item every 5s. The shell's explicit `RefreshTray` IPC and
    // Fcitx group changes still trigger a full refresh on demand.
    {
        let service = watcher_service.clone();
        let conn = _conn.clone();
        tokio::spawn(async move {
            let Ok(mut signals) = zbus::MessageStream::for_match_rule(
                "type='signal',interface='org.kde.StatusNotifierWatcher'",
                &conn,
                Some(64),
            )
            .await
            else {
                return;
            };
            while signals.next().await.is_some() {
                service.refresh_tray().await;
            }
        });
    }
    {
        let service = watcher_service.clone();
        let conn = _conn.clone();
        tokio::spawn(async move {
            let Ok(mut signals) = zbus::MessageStream::for_match_rule(
                "type='signal',interface='org.fcitx.Fcitx.Controller1'",
                &conn,
                Some(16),
            )
            .await
            else {
                return;
            };
            while signals.next().await.is_some() {
                service.refresh_tray().await;
            }
        });
    }

    // D-Bus name health monitor: if this daemon process ever loses ownership of
    // the WindowWatcher bus name (e.g. during a session reset or restart race),
    // exit cleanly so the parent supervisor (Quickshell Process) can restart a fresh daemon.
    {
        let conn = _conn.clone();
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_secs(3));
            loop {
                interval.tick().await;
                let Ok(proxy) = zbus::fdo::DBusProxy::new(&conn).await else {
                    continue;
                };
                let Ok(name) = zbus::names::BusName::try_from(branding::DBUS_WATCHER_NAME) else {
                    continue;
                };
                let is_owner = match proxy.get_name_owner(name).await {
                    Ok(owner) => conn
                        .unique_name()
                        .map(|unique| owner.as_str() == unique.as_str())
                        .unwrap_or(false),
                    Err(_) => false,
                };
                if !is_owner {
                    eprintln!(
                        "[{}] Lost D-Bus name {}, terminating to allow supervisor restart",
                        branding::APP_NAME,
                        branding::DBUS_WATCHER_NAME
                    );
                    std::process::exit(0);
                }
            }
        });
    }

    {
        let slot = Arc::clone(&wine_mpris);
        tokio::spawn(async move {
            use crate::application::audio_streams::{another_app_owns_audio, audible_streams};
            use crate::application::wine_mpris::WINE_MPRIS_BUS_NAME;

            // Event-driven sound-server arbitration: one persistent
            // `pactl subscribe`; only a sink-input change triggers a query.
            // The old 2s timer forked `pactl list sink-inputs` forever while
            // music was playing, even when nothing else owned the sound.
            let mut cmd = tokio::process::Command::new("pactl");
            cmd.arg("subscribe")
                .stdout(Stdio::piped())
                .stderr(Stdio::null());
            // Do not leave an orphaned `pactl subscribe` behind if the watcher
            // is terminated during a shell reload/restart.
            unsafe {
                cmd.pre_exec(|| {
                    libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
                    Ok(())
                });
            }
            let mut child = match cmd.spawn() {
                Ok(child) => child,
                Err(_) => return,
            };
            let Some(stdout) = child.stdout.take() else {
                let _ = child.kill().await;
                return;
            };
            let mut lines = BufReader::new(stdout).lines();
            while let Ok(Some(line)) = lines.next_line().await {
                if !(line.contains("on sink-input")
                    || line.contains("on server")
                    || line.contains("on sink "))
                {
                    continue;
                }
                let Some(mpris_audio) = slot.read().ok().and_then(|guard| guard.clone()) else {
                    continue;
                };
                if !mpris_audio.is_playing().await {
                    continue;
                }
                let identity = mpris_audio.identity().await;
                let streams = blocking(audible_streams).await;
                if let Ok(streams) = streams {
                    if another_app_owns_audio(&streams, &identity, WINE_MPRIS_BUS_NAME) {
                        let _ = mpris_audio.update_playback_status(false).await;
                    }
                }
            }
            let _ = child.kill().await;
        });
    }

    // Compositor-specific window event watcher
    if crate::infrastructure::desktop_factory::detect_compositor()
        == crate::infrastructure::desktop_factory::CompositorKind::KWin
    {
        // Claim the desktop. The mode comes from the session journal, so a
        // restart resumes what the user chose instead of resetting the default.
        let shortcuts = crate::infrastructure::kwin_shortcuts::KWinShortcutsAdapter::new();
        // Reading the session journal shells out to `kwin_shortcuts`/`bash`.
        let mode = blocking(move || {
            crate::domain::desktop_integration::resume_mode(shortcuts.journal_mode().as_deref())
                .to_string()
        })
        .await;
        // Claim through the use case, never the adapter directly: the session
        // journal has to be written *before* the keys are taken, or a later
        // release would have nothing to give back.
        let claim = crate::application::shortcut_service::ShortcutControlUseCase::new(
            crate::infrastructure::kwin_shortcuts::KWinShortcutsAdapter::new(),
        );
        // A restart can overlap the outgoing watchdog's hand-back. Wait for it
        // to finish before claiming: otherwise the outgoing restore reverts the
        // keys *after* this session bound them (leaving them dead) and the
        // incoming bind is skipped because the journal still looks current.
        crate::application::plasma_service::wait_for_restore_to_finish_async(
            &crate::infrastructure::plasma_adapter::PlasmaAdapter::new().resolve_backup_dir(),
            crate::application::plasma_service::RESTORE_HANDOVER_TIMEOUT,
        )
        .await;
        // A claim the machine left behind when it was switched off belongs to
        // nobody. Hand it back before this session takes the desktop: otherwise
        // the keys stay displaced for a shell that is not running, and the user's
        // own Meta actions stay dead. Idempotent, and a no-op when the claim on
        // disk is this boot's.
        let released = blocking(|| {
            crate::application::stale_claim::StaleClaimRelease::for_desktop().release_if_stale()
        })
        .await;
        if !released.is_empty() {
            eprintln!(
                "[astral-plasma] released a desktop claim from a previous boot: {released:?}"
            );
        }
        let claim_mode = mode.clone();
        let _ = blocking(move || claim.backup_and_bind(&claim_mode)).await;

        // Everything below drives a live compositor and desktop. A test session
        // has neither, and must not restart plasmashell or load KWin scripts.
        if !crate::domain::branding::test_mode() {
            // The watchdog supervises the *shell*, not this process: a daemon
            // restart (shell reload, crash recovery) must not hand the desktop
            // back. Only the shell going away does.
            let plasma = crate::application::plasma_service::PlasmaControlUseCase::new(
                crate::infrastructure::plasma_adapter::PlasmaAdapter::new(),
            );
            let shell_pid = unsafe { libc::getppid() } as u32;
            let _ = blocking(move || plasma.backup_and_disable("all", Some(shell_pid))).await;

            // One loop owns every desktop-integration resource: panels respawn,
            // a KWin restart drops the shortcut script, Plasma can overwrite the
            // keys, the window rule can be deleted. Drift is repaired, not
            // remembered.
            tokio::spawn(
                crate::application::desktop_reconciler::run_desktop_reconcile_loop(
                    crate::domain::desktop_integration::DesiredState {
                        mode: mode.clone(),
                        panels_disabled: true,
                        frameless_rule: true,
                    },
                    crate::application::desktop_reconciler::RECONCILE_INTERVAL,
                ),
            );

            blocking(|| {
                cleanup_kwin_script();
                let script_file = branding::tmp_file("kwin_watcher.js");
                if fs::write(&script_file, get_kwin_watcher_script()).is_err() {
                    return;
                }

                let _ = Command::new("qdbus6")
                    .args([
                        "org.kde.KWin",
                        "/Scripting",
                        "org.kde.kwin.Scripting.loadScript",
                        &script_file.to_string_lossy(),
                        KWIN_SCRIPT_NAME,
                    ])
                    .output();
                let _ = Command::new("qdbus6")
                    .args(["org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.start"])
                    .output();
            })
            .await;

            // KWin Script Watchdog: zbus method calls on the existing session
            // connection; the old implementation forked two qdbus6 processes
            // every 5 seconds even when the script was loaded.
            let watchdog_conn = _conn.clone();
            tokio::spawn(async move {
                let mut interval = tokio::time::interval(Duration::from_secs(15));
                interval.tick().await; // startup already loaded the script
                loop {
                    interval.tick().await;
                    let loaded = watchdog_conn
                        .call_method(
                            Some("org.kde.KWin"),
                            "/Scripting",
                            Some("org.kde.kwin.Scripting"),
                            "isScriptLoaded",
                            &(KWIN_SCRIPT_NAME,),
                        )
                        .await
                        .ok()
                        .and_then(|reply| reply.body().deserialize::<bool>().ok())
                        .unwrap_or(false);
                    if loaded {
                        continue;
                    }
                    let script_file = branding::tmp_file("kwin_watcher.js");
                    if fs::write(&script_file, get_kwin_watcher_script()).is_err() {
                        continue;
                    }
                    let path = script_file.to_string_lossy().to_string();
                    let _ = watchdog_conn
                        .call_method(
                            Some("org.kde.KWin"),
                            "/Scripting",
                            Some("org.kde.kwin.Scripting"),
                            "loadScript",
                            &(path.as_str(), KWIN_SCRIPT_NAME),
                        )
                        .await;
                    let _ = watchdog_conn
                        .call_method(
                            Some("org.kde.KWin"),
                            "/Scripting",
                            Some("org.kde.kwin.Scripting"),
                            "start",
                            &(),
                        )
                        .await;
                }
            });
        }
    } else {
        let h_state = Arc::clone(&state);
        let h_wm = Arc::clone(&wm);
        std::thread::spawn(move || {
            run_hyprland_socket_watcher_sync(h_state, h_wm);
        });
    }

    // Xwayland focus guard.
    //
    // While the active window is a native application, no Wine window may hold
    // Xwayland's keyboard focus: KWin forwards keystrokes there regardless, so
    // typing in a native app would silently drive the Wine app as well. The
    // activation handler clears it once, but Wine re-asserts its focus right
    // after, so the invariant is re-enforced until it sticks.
    {
        let guard_state = Arc::clone(&state);
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(500));
            loop {
                interval.tick().await;
                let (active_cls, has_wine) = {
                    let st = guard_state.lock().await;
                    let has_wine = st.cached_windows.iter().any(|w| {
                        crate::infrastructure::x11_input::is_wine_class(&w.app_id)
                            || crate::infrastructure::x11_input::is_wine_class(&w.icon_name)
                    });
                    (st.active_cls.clone(), has_wine)
                };
                if !has_wine || active_cls.is_empty() {
                    continue;
                }
                // A Wine window is active: it may keep the X11 focus.
                if crate::infrastructure::x11_input::is_wine_class(&active_cls) {
                    continue;
                }
                blocking(move || {
                    crate::infrastructure::x11_input::release_stale_wine_focus(&active_cls)
                })
                .await;
            }
        });
    }

    // Spawn real-time AI Agent Model Activity Monitor
    let ai_activity_port = crate::infrastructure::desktop_factory::create_ai_activity_port();
    ai_activity_port.start_background_watcher();

    // Tray updates arrive from the StatusNotifierWatcher / Fcitx D-Bus signal
    // subscriptions above; no 5s poller is needed.

    // Watch stdin for EOF
    tokio::spawn(async {
        let mut stdin = tokio::io::stdin();
        let mut buf = [0u8; 1024];
        loop {
            match stdin.read(&mut buf).await {
                Ok(0) | Err(_) => {
                    // stdin closing means the supervisor is gone. Exit without
                    // touching the desktop: releasing it belongs to the watchdog
                    // (which supervises the shell) or to an explicit request.
                    if crate::infrastructure::desktop_factory::detect_compositor()
                        == crate::infrastructure::desktop_factory::CompositorKind::KWin
                    {
                        blocking(cleanup_kwin_script).await;
                    }
                    std::process::exit(0);
                }
                _ => {}
            }
        }
    });

    wait_for_termination().await;

    // A termination signal ends *this process*; it is not user intent. Handing
    // the desktop back is the watchdog's job (the shell disappeared) or an
    // explicit `plasma restore`. Restoring here is what made every shell restart
    // unbind the user's shortcut keys.
    if crate::infrastructure::desktop_factory::detect_compositor()
        == crate::infrastructure::desktop_factory::CompositorKind::KWin
    {
        cleanup_kwin_script();
    }

    // Exit explicitly rather than returning: dropping the runtime waits for
    // in-flight blocking work (zbus, spawned children), and a supervisor
    // restarting the daemon must not hang on that - a daemon that ignores
    // SIGTERM while holding the watcher bus name is exactly the state that left
    // the dock frozen and the shortcuts dead.
    std::process::exit(0);
}

/// True when a Hyprland socket2 line reports the focused window changing.
///
/// The watcher re-queries compositor state on many event kinds, but only a
/// genuine `activewindow` change is an activation: that label drives
/// `WindowService.externalWindowActivated`, which consumers use to tell a real
/// focus change from a background refresh. Title and layout refreshes of the
/// already-focused window must stay plain window-list payloads.
pub fn hyprland_event_is_activation(line: &str) -> bool {
    line.starts_with("activewindow>>") || line.starts_with("activewindowv2>>")
}

fn run_hyprland_socket_watcher_sync(
    state: Arc<Mutex<DaemonState>>,
    wm: Arc<dyn WindowManagerPort>,
) {
    let adapter = crate::infrastructure::hyprland_adapter::HyprlandAdapter::new();
    let Some(socket_dir) = adapter.resolve_socket_dir() else {
        eprintln!("[hyprland-watcher] could not resolve Hyprland socket directory");
        return;
    };
    let socket_path = socket_dir.join(".socket2.sock");

    loop {
        match std::os::unix::net::UnixStream::connect(&socket_path) {
            Ok(stream) => {
                let mut reader = std::io::BufReader::new(stream);
                let mut line = String::new();
                use std::io::BufRead;
                while let Ok(n) = reader.read_line(&mut line) {
                    if n == 0 {
                        break; // EOF, socket closed
                    }
                    let trimmed = line.trim();
                    let should_refresh = trimmed.starts_with("activewindow>>")
                        || trimmed.starts_with("activewindowv2>>")
                        || trimmed.starts_with("openwindow>>")
                        || trimmed.starts_with("closewindow>>")
                        || trimmed.starts_with("movewindow>>")
                        || trimmed.starts_with("windowtitle>>")
                        || trimmed.starts_with("windowtitlev2>>")
                        || trimmed.starts_with("fullscreen>>")
                        || trimmed.starts_with("changefloatingmode>>")
                        || trimmed.starts_with("workspace>>")
                        || trimmed.starts_with("focusedmon>>");

                    if should_refresh {
                        if let Ok((windows, active)) = wm.query_windows() {
                            let mut st = state.blocking_lock();
                            st.cached_windows = windows.clone();
                            if let Some(act) = &active {
                                st.active_title = act.app_name.clone();
                                st.active_material_icon = act.material_icon.clone();
                                st.active_icon_name = act.icon_name.clone();
                                st.active_app_id = act.app_id.clone();
                                st.active_id = act.id.clone();
                            } else {
                                st.active_title = "Desktop".to_string();
                                st.active_material_icon = "desktop_windows".to_string();
                                st.active_icon_name = String::new();
                                st.active_app_id = String::new();
                                st.active_id = String::new();
                            }
                            let has_max = st
                                .cached_windows
                                .iter()
                                .any(|w| w.is_maximized || w.is_fullscreen);
                            let payload = ActiveWindowPayload {
                                // Only a genuine focus change may claim to be
                                // an activation; both payload structs serialise
                                // identical keys, so this label is the whole
                                // difference between "someone switched" and
                                // "the focused window redrew".
                                msg_type: if hyprland_event_is_activation(trimmed) {
                                    "active".to_string()
                                } else {
                                    "windows".to_string()
                                },
                                active_title: st.active_title.clone(),
                                active_material_icon: st.active_material_icon.clone(),
                                active_icon_name: st.active_icon_name.clone(),
                                active_app_id: st.active_app_id.clone(),
                                active_id: st.active_id.clone(),
                                windows: st.cached_windows.clone(),
                                has_maximized_window: has_max,
                            };
                            if let Ok(serialized) = serde_json::to_string(&payload) {
                                emit_stdout_line(&serialized);
                            }
                        }
                    }
                    line.clear();
                }
            }
            Err(e) => {
                eprintln!(
                    "[hyprland-watcher] failed to connect to .socket2.sock: {e}, retrying..."
                );
            }
        }
        std::thread::sleep(Duration::from_millis(1000));
    }
}

/// Wait until the process is asked to terminate.
async fn wait_for_termination() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{signal, SignalKind};
        let mut sigterm = signal(SignalKind::terminate()).ok();
        tokio::select! {
            _ = tokio::signal::ctrl_c() => {},
            _ = async {
                if let Some(ref mut st) = sigterm {
                    st.recv().await;
                } else {
                    std::future::pending::<()>().await;
                }
            } => {},
        }
    }
    #[cfg(not(unix))]
    {
        let _ = tokio::signal::ctrl_c().await;
    }
}

/// The test-mode shape of the daemon: claim the session, then wait for a signal.
///
/// Lifecycle tests assert what a start and a signal do to the configuration, so
/// this keeps the claim real (the mock KDE configs) and leaves out the session
/// bus, the compositor and the desktop integration.
async fn run_test_session() -> DynResult<()> {
    let shortcuts = crate::infrastructure::kwin_shortcuts::KWinShortcutsAdapter::new();
    let mode = crate::domain::desktop_integration::resume_mode(shortcuts.journal_mode().as_deref())
        .to_string();
    let claim = crate::application::shortcut_service::ShortcutControlUseCase::new(
        crate::infrastructure::kwin_shortcuts::KWinShortcutsAdapter::new(),
    );
    let _ = claim.backup_and_bind(&mode);
    wait_for_termination().await;
    Ok(())
}
