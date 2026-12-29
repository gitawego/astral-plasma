use crate::domain::app_identity::shared_index;
use crate::domain::branding;
use crate::domain::model::{Desktop, Window};
use crate::domain::ports::{
    CompositorEffectsPort, DesktopSessionPort, DynResult, FocusPort, WindowManagerPort,
    WorkspacePort,
};
use crate::domain::sys_parser::parse_kwin_desktops;
use regex::Regex;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::process::Command;
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// Window list most recently pushed by the resident KWin watcher script.
///
/// The watcher script calls `UpdateWindowList` on every window event (and on
/// load), so a query that follows such a push needs no KWin scripting at all.
/// Compiling a throwaway script on KWin's main thread per refresh is what
/// produced "The main thread was hanging temporarily!" in the compositor log,
/// and a stalled compositor main thread stops delivering global shortcuts
/// (Alt+Tab stops responding).
static PUSHED_WINDOW_LIST: Mutex<Option<(Instant, String)>> = Mutex::new(None);

/// How long a pushed window list may answer a query. Windows appear, close and
/// change maximized state quickly, so an old push is not ground truth.
const PUSH_MAX_AGE: Duration = Duration::from_millis(2000);

/// Caches the window list pushed by the resident watcher script.
pub fn store_pushed_window_list(json: &str) {
    if let Ok(mut slot) = PUSHED_WINDOW_LIST.lock() {
        *slot = Some((Instant::now(), json.to_string()));
    }
}

/// Age and payload of the most recently pushed window list, if any.
pub fn pushed_window_list() -> Option<(Duration, String)> {
    let slot = PUSHED_WINDOW_LIST.lock().ok()?;
    let (at, json) = slot.as_ref()?;
    Some((at.elapsed(), json.clone()))
}

/// Whether a push of this age is recent enough to answer a query.
pub fn push_is_fresh(age: Duration) -> bool {
    age <= PUSH_MAX_AGE
}

pub struct KWinAdapter;

/// Build the KWin script that activates a window.
///
/// KWin does not emit `windowActivated` for script-driven activation, so the
/// script reports the activation to the watcher itself. Without that report the
/// daemon's Xwayland focus guard would keep treating the previously active
/// native window as active and hand the keyboard focus straight back - "Bring
/// to Front" would raise the window but leave it unable to receive typing.
pub fn activate_script(target_uuid: &str) -> String {
    format!(
        r#"
var target = "{target_uuid}";
var wins = workspace.windowList();
for (var i = 0; i < wins.length; i++) {{
    var w = wins[i];
    var wid = ("" + w.internalId).replace("{{", "").replace("}}", "");
    if (wid === target) {{
        console.warn("ASTRAL_PLASMA ACTIVATING: " + w.caption);
        workspace.activeWindow = w;
        callDBus("{dbus_name}", "{dbus_path}", "{dbus_name}", "WindowActivated",
                 "" + (w.caption || ""),
                 "" + (w.resourceClass || ""),
                 "" + (w.desktopFileName || ""),
                 ("" + w.internalId).replace("{{","").replace("}}",""));
        break;
    }}
}}
"#,
        dbus_name = branding::DBUS_WATCHER_NAME,
        dbus_path = branding::DBUS_WATCHER_PATH,
    )
}

/// Build the KWin script that activates a window by caption.
///
/// The shell's own toplevels are deliberately absent from the watcher's window
/// list (they are `skipTaskbar` shell surfaces), so the download manager cannot
/// look up its own UUID there. KWin still has the window, so match its caption.
pub fn activate_title_script(title: &str) -> String {
    let target = serde_json::to_string(title).unwrap_or_else(|_| "\"\"".to_string());
    format!(
        r#"
var target = {target};
var wins = workspace.windowList();
for (var i = 0; i < wins.length; i++) {{
    var w = wins[i];
    if (("" + (w.caption || "")) === target) {{
        console.warn("ASTRAL_PLASMA ACTIVATING BY TITLE: " + w.caption);
        workspace.activeWindow = w;
        callDBus("{dbus_name}", "{dbus_path}", "{dbus_name}", "WindowActivated",
                 "" + (w.caption || ""),
                 "" + (w.resourceClass || ""),
                 "" + (w.desktopFileName || ""),
                 ("" + w.internalId).replace("{{","").replace("}}",""));
        break;
    }}
}}
"#,
        dbus_name = branding::DBUS_WATCHER_NAME,
        dbus_path = branding::DBUS_WATCHER_PATH,
    )
}

/// Runs a one-shot KWin script through the scripting DBus interface.
fn run_script(script: String) -> DynResult<()> {
    let script_file = branding::tmp_file("kwin_activate.js");
    fs::write(&script_file, script)?;

    let num_out = Command::new("qdbus6")
        .args([
            "org.kde.KWin",
            "/Scripting",
            "org.kde.kwin.Scripting.loadScript",
            &script_file.to_string_lossy(),
        ])
        .output()?;
    let num = String::from_utf8_lossy(&num_out.stdout).trim().to_string();

    let _ = Command::new("qdbus6")
        .args([
            "org.kde.KWin",
            &format!("/Scripting/Script{}", num),
            "org.kde.kwin.Script.run",
        ])
        .output();
    let _ = Command::new("qdbus6")
        .args([
            "org.kde.KWin",
            &format!("/Scripting/Script{}", num),
            "org.kde.kwin.Script.stop",
        ])
        .output();

    Ok(())
}

/// Activates a window by exact caption (used for the shell's own toplevels,
/// which the watcher filters out of its window list).
pub fn activate_window_by_title(title: &str) -> DynResult<()> {
    if title.trim().is_empty() {
        return Err("window title is required".into());
    }
    run_script(activate_title_script(title))
}

impl KWinAdapter {
    pub fn new() -> Self {
        Self
    }

    fn query_krunner_icons(&self) -> HashMap<String, String> {
        let mut icons = HashMap::new();
        if let Ok(out) = Command::new("qdbus6")
            .args([
                "--literal",
                "org.kde.KWin",
                "/WindowsRunner",
                "org.kde.krunner1.Match",
                "",
            ])
            .output()
        {
            let text = String::from_utf8_lossy(&out.stdout);
            let re = Regex::new(
                r#"\[Argument:\s*\(sssida\{sv\}\)\s*"([^"]+)",\s*"([^"]+)",\s*"([^"]*)""#,
            )
            .unwrap();
            for cap in re.captures_iter(&text) {
                let title = cap[2].to_string();
                let icon = cap[3].to_string();
                if !icon.is_empty() {
                    icons.insert(title, icon);
                }
            }
        }
        icons
    }
    /// Cold-start fallback: ask KWin to compile and run a one-shot query script
    /// and read its `console.warn` payload back from the user journal.
    ///
    /// Only used when no fresh push is available (the very first query of a
    /// daemon start, or a compositor without the resident watcher script).
    fn query_windows_via_script(&self) -> DynResult<Option<Value>> {
        let script = r#"
var cur = workspace.currentDesktop;
var activeId = workspace.activeWindow ? ('' + workspace.activeWindow.internalId).replace('{','').replace('}','') : '';
var wins = workspace.windowList();
var res = [];
for (var i = 0; i < wins.length; i++) {
    var w = wins[i];
    if (w.normalWindow && w.caption && w.resourceClass !== 'quickshell') {
        var onCurrent = w.desktops ? (w.desktops.indexOf(cur) !== -1 || w.onAllDesktops) : true;
        var dIds = [];
        if (w.desktops) {
            for (var j = 0; j < w.desktops.length; j++) {
                var d = w.desktops[j];
                dIds.push(d ? (d.id || ('' + d)) : '');
            }
        }
        res.push({
            id: ('' + w.internalId).replace('{','').replace('}',''),
            title: w.caption,
            cls: '' + w.resourceClass,
            app: '' + w.desktopFileName,
            pid: w.pid || 0,
            active: ('' + w.internalId).replace('{','').replace('}','') === activeId,
            maximized: (w.maximizeMode === 3) && !w.minimized && onCurrent,
            fullScreen: Boolean(w.fullScreen) && !w.minimized && onCurrent,
            desktopIds: dIds,
            onAllDesktops: Boolean(w.onAllDesktops)
        });
    }
}
console.warn('ASTRAL_PLASMA_WINS:' + JSON.stringify(res));
"#;
        let script_file = branding::tmp_file("kwin_query.js");
        fs::write(&script_file, script)?;

        let num_out = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/Scripting",
                "org.kde.kwin.Scripting.loadScript",
                &script_file.to_string_lossy(),
            ])
            .output()?;
        let num = String::from_utf8_lossy(&num_out.stdout).trim().to_string();

        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.run",
            ])
            .output();
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.stop",
            ])
            .output();

        let j_out = Command::new("journalctl")
            .args(["--user", "-b", "-n", "10", "-o", "cat"])
            .output()?;
        let j_text = String::from_utf8_lossy(&j_out.stdout);

        let mut raw_wins_opt: Option<Value> = None;
        for line in j_text.lines().rev() {
            if let Some(idx) = line.find("ASTRAL_PLASMA_WINS:") {
                let json_str = &line[idx + "ASTRAL_PLASMA_WINS:".len()..];
                if let Ok(v) = serde_json::from_str::<Value>(json_str) {
                    raw_wins_opt = Some(v);
                    break;
                }
            }
        }

        Ok(raw_wins_opt)
    }
}

impl Default for KWinAdapter {
    fn default() -> Self {
        Self::new()
    }
}

impl WindowManagerPort for KWinAdapter {
    fn query_windows(&self) -> DynResult<(Vec<Window>, Option<Window>)> {
        // Fast path: the resident watcher script already pushed the window list
        // (see `store_pushed_window_list`). Only a cold or stale cache falls
        // back to scripting KWin.
        let raw_wins_opt = match pushed_window_list() {
            Some((age, json)) if push_is_fresh(age) => serde_json::from_str::<Value>(&json).ok(),
            _ => self.query_windows_via_script()?,
        };

        let krunner_icons = self.query_krunner_icons();
        let index = shared_index();
        let mut windows = Vec::new();
        let mut active_win = None;
        let mut seen_ids = HashSet::new();

        if let Some(Value::Array(items)) = raw_wins_opt {
            for item in items {
                let wid = item["id"].as_str().unwrap_or_default().to_string();
                if wid.is_empty() || seen_ids.contains(&wid) {
                    continue;
                }
                seen_ids.insert(wid.clone());

                let title = item["title"].as_str().unwrap_or_default();
                let cls = item["cls"].as_str().unwrap_or_default();
                let app = item["app"].as_str().unwrap_or_default();
                let is_active = item["active"].as_bool().unwrap_or(false);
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

                let k_icon = krunner_icons.get(title).map(|s| s.as_str()).unwrap_or("");
                let pid = item["pid"].as_u64().map(|p| p as u32);
                let meta = crate::application::window_identity::resolve_window_identity_for_pid(
                    Some(&index),
                    title,
                    cls,
                    app,
                    k_icon,
                    pid,
                );

                let win_obj = Window {
                    id: wid,
                    title: title.to_string(),
                    app_name: meta.app_name,
                    icon_name: meta.icon_name,
                    material_icon: meta.material_icon,
                    app_id: meta.app_id,
                    desktop_file: meta.desktop_file,
                    is_active,
                    is_maximized,
                    is_fullscreen,
                    desktop_ids,
                    on_all_desktops,
                };

                if is_active {
                    active_win = Some(win_obj.clone());
                }
                windows.push(win_obj);
            }
        }

        Ok((windows, active_win))
    }

    fn activate_window(&self, window_id: &str) -> DynResult<()> {
        let target_uuid = window_id
            .replace("0_", "")
            .replace('{', "")
            .replace('}', "")
            .trim()
            .to_string();

        run_script(activate_script(&target_uuid))
    }

    fn close_window(&self, window_id: &str) -> DynResult<()> {
        let target_uuid = window_id
            .replace("0_", "")
            .replace('{', "")
            .replace('}', "")
            .trim()
            .to_string();

        let script = format!(
            r#"
var target = "{target_uuid}";
var wins = workspace.windowList();
for (var i = 0; i < wins.length; i++) {{
    var w = wins[i];
    var wid = ("" + w.internalId).replace("{{", "").replace("}}", "");
    if (wid === target) {{
        w.closeWindow();
        break;
    }}
}}
"#
        );

        let script_file = branding::tmp_file("kwin_close.js");
        fs::write(&script_file, script)?;

        let num_out = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/Scripting",
                "org.kde.kwin.Scripting.loadScript",
                &script_file.to_string_lossy(),
            ])
            .output()?;
        let num = String::from_utf8_lossy(&num_out.stdout).trim().to_string();

        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.run",
            ])
            .output();
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.stop",
            ])
            .output();

        Ok(())
    }
}

impl WorkspacePort for KWinAdapter {
    fn query_desktops(&self) -> DynResult<(String, u32, Vec<Desktop>)> {
        let out = match Command::new("qdbus6")
            .args([
                "--literal",
                "org.kde.KWin",
                "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager.desktops",
            ])
            .output()
        {
            Ok(o) if o.status.success() => o,
            _ => return Ok((String::new(), 0, Vec::new())),
        };
        let curr_out = match Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager.current",
            ])
            .output()
        {
            Ok(o) if o.status.success() => o,
            _ => return Ok((String::new(), 0, Vec::new())),
        };

        let out_str = String::from_utf8_lossy(&out.stdout);
        let curr = String::from_utf8_lossy(&curr_out.stdout).trim().to_string();

        let desktops = parse_kwin_desktops(&out_str, &curr);
        let count = desktops.len() as u32;

        Ok((curr, count, desktops))
    }

    fn switch_to(&self, id: &str) -> DynResult<()> {
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager.current",
                id,
            ])
            .output()?;
        Ok(())
    }

    fn create_and_switch(&self, target_index: u32) -> DynResult<()> {
        let (_, _, current_desktops) = self.query_desktops()?;
        let current_len = current_desktops.len() as u32;

        for i in current_len..=target_index {
            let name = format!("Desktop {}", i + 1);
            let _ = Command::new("qdbus6")
                .args([
                    "org.kde.KWin",
                    "/VirtualDesktopManager",
                    "org.kde.KWin.VirtualDesktopManager.createDesktop",
                    &i.to_string(),
                    &name,
                ])
                .output();
        }

        let (_, _, updated) = self.query_desktops()?;
        if let Some(target) = updated.get(target_index as usize) {
            self.switch_to(&target.id)?;
        }

        Ok(())
    }

    fn move_window(&self, window_id: &str, desktop_id: &str) -> DynResult<()> {
        let target_uuid = window_id
            .replace("0_", "")
            .replace('{', "")
            .replace('}', "")
            .trim()
            .to_string();
        let target_did = desktop_id.trim().to_string();

        let script = format!(
            r#"
var targetWid = "{target_uuid}";
var targetDid = "{target_did}";
var wins = workspace.windowList();
var des = workspace.desktops;
var targetD = null;
for (var i = 0; i < des.length; i++) {{
    if (des[i].id === targetDid) {{
        targetD = des[i];
        break;
    }}
}}
if (targetD) {{
    for (var j = 0; j < wins.length; j++) {{
        var w = wins[j];
        var wid = ("" + w.internalId).replace("{{", "").replace("}}", "");
        if (wid === targetWid) {{
            w.desktops = [targetD];
            break;
        }}
    }}
}}
"#
        );
        let script_file = branding::tmp_file("kwin_move_window.js");
        fs::write(&script_file, script)?;

        let num_out = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/Scripting",
                "org.kde.kwin.Scripting.loadScript",
                &script_file.to_string_lossy(),
            ])
            .output()?;
        let num = String::from_utf8_lossy(&num_out.stdout).trim().to_string();

        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.run",
            ])
            .output();
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.stop",
            ])
            .output();

        Ok(())
    }

    fn create_desktop(&self, name: Option<&str>) -> DynResult<()> {
        let (_, count, _) = self.query_desktops()?;
        let dname = name
            .map(|s| s.to_string())
            .unwrap_or_else(|| format!("Desktop {}", count + 1));
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager.createDesktop",
                &count.to_string(),
                &dname,
            ])
            .output()?;
        Ok(())
    }

    fn remove_desktop(&self, id: &str) -> DynResult<()> {
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager.removeDesktop",
                id,
            ])
            .output()?;
        Ok(())
    }

    fn set_desktop_name(&self, id: &str, name: &str) -> DynResult<()> {
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/VirtualDesktopManager",
                "org.kde.KWin.VirtualDesktopManager.setDesktopName",
                id,
                name,
            ])
            .output()?;
        Ok(())
    }

    fn toggle_overview(&self) -> DynResult<()> {
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.kglobalaccel",
                "/component/kwin",
                "org.kde.kglobalaccel.Component.invokeShortcut",
                "Overview",
            ])
            .output()?;
        Ok(())
    }

    fn toggle_grid(&self) -> DynResult<()> {
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.kglobalaccel",
                "/component/kwin",
                "org.kde.kglobalaccel.Component.invokeShortcut",
                "Grid View",
            ])
            .output()?;
        Ok(())
    }
}

impl FocusPort for KWinAdapter {
    fn restore_focus(&self) -> DynResult<()> {
        let script = r#"
var wins = workspace.windowList();
for (var i = 0; i < wins.length; i++) {
    var w = wins[i];
    if (w.normalWindow && w.caption && w.resourceClass !== 'quickshell') {
        workspace.activeWindow = w;
        break;
    }
}
"#;
        let script_file = branding::tmp_file("kwin_focus_restore.js");
        fs::write(&script_file, script)?;
        let num_out = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                "/Scripting",
                "org.kde.kwin.Scripting.loadScript",
                &script_file.to_string_lossy(),
            ])
            .output()?;
        let num = String::from_utf8_lossy(&num_out.stdout).trim().to_string();
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.run",
            ])
            .output();
        let _ = Command::new("qdbus6")
            .args([
                "org.kde.KWin",
                &format!("/Scripting/Script{}", num),
                "org.kde.kwin.Script.stop",
            ])
            .output();
        Ok(())
    }

    fn can_restore_focus(&self) -> bool {
        true
    }
}

impl CompositorEffectsPort for KWinAdapter {
    fn is_blur_supported(&self) -> bool {
        true
    }

    fn blur_mode(&self) -> String {
        "kwin_blurRegion".to_string()
    }
}

impl DesktopSessionPort for KWinAdapter {
    fn get_snapshot(&self) -> DynResult<crate::domain::model::DesktopSessionSnapshot> {
        let (windows, _) = self.query_windows()?;
        let (_, _, desktops) = self
            .query_desktops()
            .unwrap_or_else(|_| (String::new(), 0, Vec::new()));
        let workspaces = desktops
            .into_iter()
            .map(|d| crate::domain::model::Workspace {
                id: d.id,
                name: d.name,
                index: d.index,
                output_id: None,
                active: d.active,
            })
            .collect();

        let mut capabilities = HashMap::new();
        capabilities.insert(
            "workspaceSwitch".to_string(),
            crate::domain::model::Capability {
                available: true,
                mode: Some("virtual_desktops".to_string()),
                reason: None,
                owner: Some("kwin".to_string()),
            },
        );
        capabilities.insert(
            "backgroundBlur".to_string(),
            crate::domain::model::Capability {
                available: true,
                mode: Some("kwin_blurRegion".to_string()),
                reason: None,
                owner: Some("kwin".to_string()),
            },
        );
        capabilities.insert(
            "focusRestore".to_string(),
            crate::domain::model::Capability {
                available: true,
                mode: Some("kwin_scripting".to_string()),
                reason: None,
                owner: Some("kwin".to_string()),
            },
        );
        capabilities.insert(
            "windowPreview".to_string(),
            crate::domain::model::Capability {
                available: true,
                mode: Some("ScreenShot2".to_string()),
                reason: None,
                owner: Some("kwin".to_string()),
            },
        );

        Ok(crate::domain::model::DesktopSessionSnapshot {
            schema_version: 1,
            session_id: "kde-kwin".to_string(),
            revision: 1,
            connection: crate::domain::model::SessionConnectionState::Connected,
            profile: "kde".to_string(),
            focused_output_id: None,
            outputs: vec![],
            workspaces,
            windows,
            capabilities,
            last_updated: std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_millis() as u64)
                .unwrap_or(0),
        })
    }

    fn get_capabilities(&self) -> DynResult<HashMap<String, crate::domain::model::Capability>> {
        let snap = self.get_snapshot()?;
        Ok(snap.capabilities)
    }

    fn execute_intent(
        &self,
        intent: crate::domain::model::UserIntent,
    ) -> DynResult<crate::domain::model::ActionResult> {
        match intent.kind.as_str() {
            "activate-window" => {
                if let Some(id) = intent.target.get("windowId").and_then(|v| v.as_str()) {
                    self.activate_window(id)?;
                    Ok(crate::domain::model::ActionResult {
                        request_id: intent.request_id,
                        status: crate::domain::model::ActionStatus::Applied,
                        message_key: "window-activated".to_string(),
                        details: serde_json::json!({ "windowId": id }),
                        revision: 1,
                    })
                } else {
                    Ok(crate::domain::model::ActionResult {
                        request_id: intent.request_id,
                        status: crate::domain::model::ActionStatus::Invalid,
                        message_key: "missing-window-id".to_string(),
                        details: serde_json::json!({}),
                        revision: 1,
                    })
                }
            }
            "close-window" => {
                if let Some(id) = intent.target.get("windowId").and_then(|v| v.as_str()) {
                    self.close_window(id)?;
                    Ok(crate::domain::model::ActionResult {
                        request_id: intent.request_id,
                        status: crate::domain::model::ActionStatus::Applied,
                        message_key: "window-closed".to_string(),
                        details: serde_json::json!({ "windowId": id }),
                        revision: 1,
                    })
                } else {
                    Ok(crate::domain::model::ActionResult {
                        request_id: intent.request_id,
                        status: crate::domain::model::ActionStatus::Invalid,
                        message_key: "missing-window-id".to_string(),
                        details: serde_json::json!({}),
                        revision: 1,
                    })
                }
            }
            "switch-workspace" => {
                if let Some(id) = intent.target.get("workspaceId").and_then(|v| v.as_str()) {
                    self.switch_to(id)?;
                    Ok(crate::domain::model::ActionResult {
                        request_id: intent.request_id,
                        status: crate::domain::model::ActionStatus::Applied,
                        message_key: "workspace-switched".to_string(),
                        details: serde_json::json!({ "workspaceId": id }),
                        revision: 1,
                    })
                } else {
                    Ok(crate::domain::model::ActionResult {
                        request_id: intent.request_id,
                        status: crate::domain::model::ActionStatus::Invalid,
                        message_key: "missing-workspace-id".to_string(),
                        details: serde_json::json!({}),
                        revision: 1,
                    })
                }
            }
            "restore-focus" => {
                self.restore_focus()?;
                Ok(crate::domain::model::ActionResult {
                    request_id: intent.request_id,
                    status: crate::domain::model::ActionStatus::Applied,
                    message_key: "focus-restored".to_string(),
                    details: serde_json::json!({}),
                    revision: 1,
                })
            }
            _ => Ok(crate::domain::model::ActionResult {
                request_id: intent.request_id,
                status: crate::domain::model::ActionStatus::Unsupported,
                message_key: "unsupported-intent".to_string(),
                details: serde_json::json!({ "kind": intent.kind }),
                revision: 1,
            }),
        }
    }
}
