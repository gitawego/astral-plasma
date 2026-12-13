//! Download manager domain: pure models, aria2 payload parsing, and total-progress math.
//!
//! Everything here is side-effect free and fully unit-tested. aria2 speaks
//! JSON-RPC with all byte counts as *strings*; [`parse_task`] normalises one
//! raw task object into a [`DownloadTask`]. [`aggregate_total`] folds the
//! counted tasks (active + waiting + paused) into a single [`DownloadsTotal`]
//! that drives the top-right border HUD: fill fraction = progress, packet
//! motion = speed.

use serde::{Deserialize, Serialize};

/// Default per-file split connections (`-s` / `--split`).
pub const DEFAULT_SPLIT: u32 = 4;
/// Hard clamp for user-supplied split values (aria2 supports 1..*).
pub const MAX_SPLIT: u32 = 16;
/// aria2 default RPC port.
pub const ARIA2_RPC_PORT: u16 = 6800;

/// Message for a download request made on a machine without the engine.
///
/// aria2c is an optional dependency, so its absence is never an error state -
/// but starting a download cannot work either. Reporting the raw RPC failure
/// (`Connection refused` on port 6800) tells the user nothing they can act on;
/// naming the missing binary and the command that installs it does.
pub fn engine_missing_message(install_command: Option<&str>) -> String {
    match install_command.map(str::trim).filter(|cmd| !cmd.is_empty()) {
        Some(command) => format!(
            "aria2c is not installed, so downloads cannot start. Install it first: {command}"
        ),
        None => "aria2c is not installed, so downloads cannot start. Install aria2 from \
                 https://aria2.github.io/ and try again."
            .to_string(),
    }
}

/// Lifecycle of one download, mapped from aria2 `status` strings.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DownloadStatus {
    Active,
    Waiting,
    Paused,
    Complete,
    Error,
    Removed,
    Unknown,
}

impl DownloadStatus {
    /// Maps an aria2 status string; unknown strings degrade to [`DownloadStatus::Unknown`].
    pub fn from_aria2(s: &str) -> Self {
        match s {
            "active" => Self::Active,
            "waiting" => Self::Waiting,
            "paused" => Self::Paused,
            "complete" => Self::Complete,
            "error" => Self::Error,
            "removed" => Self::Removed,
            _ => Self::Unknown,
        }
    }

    /// Whether this task counts toward the aggregate total bar.
    ///
    /// Active + waiting + paused contribute bytes (paused/waiting add 0
    /// speed, so the bar freezes honestly). Complete/error/removed are
    /// excluded: a finished file must not pin the bar at 100%.
    pub fn counts_in_total(&self) -> bool {
        matches!(self, Self::Active | Self::Waiting | Self::Paused)
    }

    /// Terminal states that can leave the aggregate.
    pub fn is_terminal(&self) -> bool {
        matches!(self, Self::Complete | Self::Error | Self::Removed)
    }
}

/// One download row, in shell-native numeric types.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DownloadTask {
    pub gid: String,
    pub name: String,
    pub status: DownloadStatus,
    pub total_length: u64,
    pub completed_length: u64,
    pub download_speed: u64,
    /// Connections aria2 is configured to open for this file (`split`). Read
    /// from `getOption`; `None` when the engine did not answer, so the UI can
    /// fall back to the configured default instead of inventing a number.
    #[serde(default)]
    pub split: Option<u32>,
    #[serde(default)]
    pub dir: String,
    #[serde(default)]
    pub error_code: Option<String>,
    #[serde(default)]
    pub completed_at: Option<u64>,
}

impl DownloadTask {
    /// 0.0..=1.0 fraction; indeterminate (unknown total) reports 0.0.
    pub fn progress(&self) -> f64 {
        if self.total_length == 0 {
            0.0
        } else {
            (self.completed_length.min(self.total_length) as f64) / (self.total_length as f64)
        }
    }

    /// Remaining bytes, saturating.
    pub fn remaining(&self) -> u64 {
        self.total_length.saturating_sub(self.completed_length)
    }
}

/// Aggregate folded over every counted task; the single source of truth for
/// the top-right border HUD (`totalProgress = Σ completed / Σ total`).
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct DownloadsTotal {
    pub completed_length: u64,
    pub total_length: u64,
    pub download_speed: u64,
    /// Σ completed / Σ total over counted tasks with known length.
    pub progress: f64,
    /// Counted tasks (active + waiting + paused).
    pub active_count: usize,
    /// True when at least one counted task has unknown length: the HUD must
    /// loop (AI-style) instead of filling.
    pub indeterminate: bool,
}

/// ETA in whole seconds; `None` when nothing is moving.
pub fn eta_seconds(remaining: u64, speed: u64) -> Option<u64> {
    if speed == 0 || remaining == 0 {
        None
    } else {
        Some(remaining / speed)
    }
}

/// Folds counted tasks into [`DownloadsTotal`].
pub fn aggregate_total(tasks: &[DownloadTask]) -> DownloadsTotal {
    let mut total = DownloadsTotal::default();
    let mut known_bytes = false;
    for t in tasks.iter().filter(|t| t.status.counts_in_total()) {
        total.active_count += 1;
        total.download_speed = total.download_speed.saturating_add(t.download_speed);
        if t.total_length > 0 {
            known_bytes = true;
            total.completed_length = total
                .completed_length
                .saturating_add(t.completed_length.min(t.total_length));
            total.total_length = total.total_length.saturating_add(t.total_length);
        }
    }
    total.indeterminate = total.active_count > 0 && !known_bytes;
    total.progress = if total.total_length > 0 {
        (total.completed_length as f64) / (total.total_length as f64)
    } else {
        0.0
    };
    total
}

/// Parses one multi-line URL input into tasks (one per line), mirroring
/// AriaNg's `parseUrlsFromOriginInput`: trim, drop empties.
pub fn parse_urls(input: &str) -> Vec<String> {
    input
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .map(ToString::to_string)
        .collect()
}

/// Clamps a user-supplied split value into 1..=[`MAX_SPLIT`].
pub fn clamp_split(n: i64) -> u32 {
    (n.max(1).min(MAX_SPLIT as i64)) as u32
}

/// Derives a display filename from an aria2 file path or URI: basename,
/// query string stripped, percent-decoded.
pub fn derive_filename(path_or_uri: &str) -> String {
    let no_query = path_or_uri.split(['?', '#']).next().unwrap_or("");
    let base = no_query.rsplit('/').next().unwrap_or(no_query);
    let decoded = percent_decode(base);
    if decoded.is_empty() {
        no_query.to_string()
    } else {
        decoded
    }
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(h), Some(l)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                out.push(h * 16 + l);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8(out).unwrap_or_else(|_| s.to_string())
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

/// Reads a u64 that aria2 encodes as either a JSON string or number.
fn num_from_value(v: &serde_json::Value) -> u64 {
    match v {
        serde_json::Value::String(s) => s.parse::<u64>().unwrap_or(0),
        serde_json::Value::Number(n) => n.as_u64().unwrap_or(0),
        _ => 0,
    }
}

/// Normalises one raw aria2 `tell*` task object. Returns `None` when the
/// object carries no usable `gid`.
pub fn parse_task(v: &serde_json::Value) -> Option<DownloadTask> {
    let gid = v.get("gid")?.as_str()?.to_string();
    if gid.is_empty() {
        return None;
    }
    let status = DownloadStatus::from_aria2(v.get("status").and_then(|s| s.as_str()).unwrap_or(""));
    let total_length = v.get("totalLength").map(num_from_value).unwrap_or(0);
    let completed_length = v.get("completedLength").map(num_from_value).unwrap_or(0);
    let download_speed = v.get("downloadSpeed").map(num_from_value).unwrap_or(0);
    let split = v
        .get("split")
        .and_then(|s| {
            s.as_str()
                .map(str::to_string)
                .or_else(|| s.as_u64().map(|n| n.to_string()))
        })
        .and_then(|s| s.trim().parse::<u32>().ok())
        .filter(|n| *n > 0);
    let dir = v
        .get("dir")
        .and_then(|s| s.as_str())
        .unwrap_or_default()
        .to_string();
    let error_code = v
        .get("errorCode")
        .and_then(|s| s.as_str())
        .filter(|s| !s.is_empty() && *s != "0")
        .map(ToString::to_string);

    // Name: first file path wins, else first URI, else the gid.
    let mut name = String::new();
    if let Some(files) = v.get("files").and_then(|f| f.as_array()) {
        if let Some(path) = files
            .first()
            .and_then(|f| f.get("path"))
            .and_then(|p| p.as_str())
        {
            if !path.is_empty() {
                name = derive_filename(path);
            }
        }
        if name.is_empty() {
            if let Some(uri) = files
                .first()
                .and_then(|f| f.get("uris"))
                .and_then(|u| u.as_array())
                .and_then(|a| a.first())
                .and_then(|e| e.get("uri"))
                .and_then(|u| u.as_str())
            {
                name = derive_filename(uri);
            }
        }
    }
    if name.is_empty() {
        name = gid.clone();
    }

    Some(DownloadTask {
        gid,
        name,
        status,
        total_length,
        completed_length,
        download_speed,
        split,
        dir,
        error_code,
        completed_at: None,
    })
}

/// Per-add options; serialises to the aria2 `addUri` options map.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct NewDownloadOptions {
    pub dir: Option<String>,
    pub out: Option<String>,
    pub split: Option<u32>,
    pub max_connection_per_server: Option<u32>,
    pub pause_on_added: bool,
}

impl NewDownloadOptions {
    /// Builds the aria2 options object. `split` also sets the per-server
    /// cap so connections are not throttled below the requested parts.
    pub fn to_rpc_map(&self) -> serde_json::Map<String, serde_json::Value> {
        let mut m = serde_json::Map::new();
        if let Some(d) = &self.dir {
            if !d.trim().is_empty() {
                m.insert("dir".into(), serde_json::Value::String(d.clone()));
            }
        }
        if let Some(o) = &self.out {
            if !o.trim().is_empty() {
                m.insert("out".into(), serde_json::Value::String(o.clone()));
            }
        }
        if let Some(s) = self.split {
            let s = clamp_split(s as i64).to_string();
            m.insert("split".into(), serde_json::Value::String(s.clone()));
            m.insert(
                "max-connection-per-server".into(),
                serde_json::Value::String(s),
            );
        }
        if let Some(c) = self.max_connection_per_server {
            m.insert(
                "max-connection-per-server".into(),
                serde_json::Value::String(clamp_split(c as i64).to_string()),
            );
        }
        if self.pause_on_added {
            m.insert("pause".into(), serde_json::Value::String("true".into()));
        }
        // Resume partial files by default so a reboot continues cleanly.
        m.insert("continue".into(), serde_json::Value::String("true".into()));
        m
    }
}

/// Persistent download history: retains completed/stopped tasks across restarts
/// and tracks user-dismissed files so removed history is not re-imported.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct DownloadHistory {
    #[serde(default)]
    pub items: Vec<DownloadTask>,
    #[serde(default)]
    pub dismissed: Vec<String>,
}

impl DownloadHistory {
    /// Inserts or updates a task. Dismissed items are ignored unless explicitly un-dismissed.
    pub fn add_or_update(&mut self, task: DownloadTask) {
        if self
            .dismissed
            .iter()
            .any(|d| d == &task.gid || (!task.name.is_empty() && d == &task.name))
        {
            return;
        }
        if let Some(existing) = self.items.iter_mut().find(|t| {
            t.gid == task.gid || (!task.name.is_empty() && t.name == task.name && t.dir == task.dir)
        }) {
            existing.status = task.status;
            existing.total_length = task.total_length;
            existing.completed_length = task.completed_length;
            if task.completed_at.is_some() {
                existing.completed_at = task.completed_at;
            }
            if task.error_code.is_some() {
                existing.error_code = task.error_code;
            }
        } else {
            self.items.push(task);
        }
    }

    /// Dismisses a task by gid or name, removing it from active history and preventing re-import.
    pub fn dismiss(&mut self, gid_or_name: &str) {
        if let Some(pos) = self
            .items
            .iter()
            .position(|t| t.gid == gid_or_name || t.name == gid_or_name)
        {
            let item = self.items.remove(pos);
            if !self.dismissed.contains(&item.gid) {
                self.dismissed.push(item.gid);
            }
            if !item.name.is_empty() && !self.dismissed.contains(&item.name) {
                self.dismissed.push(item.name);
            }
        } else if !self.dismissed.iter().any(|d| d == gid_or_name) {
            self.dismissed.push(gid_or_name.to_string());
        }
    }

    /// Clears all items from history and marks them as dismissed.
    pub fn clear(&mut self) {
        for item in &self.items {
            if !self.dismissed.contains(&item.gid) {
                self.dismissed.push(item.gid.clone());
            }
            if !item.name.is_empty() && !self.dismissed.contains(&item.name) {
                self.dismissed.push(item.name.clone());
            }
        }
        self.items.clear();
    }
}

// ---------------------------------------------------------------------------
// Engine settings
// ---------------------------------------------------------------------------
// Everything the user can tune about the download engine is expressed once
// here: the argv it is spawned with, the payload a *running* engine is
// reconfigured with, and the clamps that keep a hand-edited settings file from
// handing aria2 a nonsensical value.

/// aria2's own floor/ceiling for parallel downloads (`--max-concurrent-downloads`).
pub const MIN_CONCURRENT_DOWNLOADS: u32 = 1;
pub const MAX_CONCURRENT_DOWNLOADS: u32 = 16;
/// Shipped default: five files at a time, the value the engine ran with before
/// this was configurable.
pub const DEFAULT_CONCURRENT_DOWNLOADS: u32 = 5;
/// Upper bound for the global speed limit, in KiB/s (10 GiB/s). A larger value
/// is a typo, not a preference.
pub const MAX_SPEED_LIMIT_KBPS: u64 = 10_000_000;

/// Engine-wide settings, as the shell presents them.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EngineSettings {
    /// Files downloaded in parallel.
    pub max_concurrent_downloads: u32,
    /// Global download cap in KiB/s; `0` means unlimited (aria2's convention).
    pub speed_limit_kbps: u64,
    /// Default destination for new downloads; empty uses aria2's own default.
    pub dir: String,
}

impl Default for EngineSettings {
    fn default() -> Self {
        Self {
            max_concurrent_downloads: DEFAULT_CONCURRENT_DOWNLOADS,
            speed_limit_kbps: 0,
            dir: String::new(),
        }
    }
}

impl EngineSettings {
    /// Clamp user input into what aria2 accepts, so the engine never sees a
    /// value the UI could not have offered.
    pub fn clamped(max_concurrent_downloads: u32, speed_limit_kbps: u64, dir: &str) -> Self {
        Self {
            max_concurrent_downloads: max_concurrent_downloads
                .clamp(MIN_CONCURRENT_DOWNLOADS, MAX_CONCURRENT_DOWNLOADS),
            speed_limit_kbps: speed_limit_kbps.min(MAX_SPEED_LIMIT_KBPS),
            dir: dir.trim().to_string(),
        }
    }

    /// The limit as aria2 spells it: `<n>K` (or nothing at all when unlimited).
    fn limit_arg(&self) -> Option<String> {
        (self.speed_limit_kbps > 0)
            .then(|| format!("--max-overall-download-limit={}K", self.speed_limit_kbps))
    }

    /// argv fragments for a freshly spawned engine.
    pub fn spawn_args(&self) -> Vec<String> {
        let mut args = vec![format!(
            "--max-concurrent-downloads={}",
            self.max_concurrent_downloads
        )];
        if let Some(limit) = self.limit_arg() {
            args.push(limit);
        }
        if !self.dir.is_empty() {
            args.push(format!("--dir={}", self.dir));
        }
        args
    }

    /// Payload for `aria2.changeGlobalOption` on a running engine.
    ///
    /// Every field is sent, including "unlimited"/empty ones: clearing a limit
    /// or a destination has to reach the engine too, or the old value keeps
    /// applying until the next restart.
    pub fn to_rpc_map(&self) -> serde_json::Map<String, serde_json::Value> {
        let mut m = serde_json::Map::new();
        m.insert(
            "max-concurrent-downloads".into(),
            serde_json::Value::String(self.max_concurrent_downloads.to_string()),
        );
        m.insert(
            "max-overall-download-limit".into(),
            serde_json::Value::String(if self.speed_limit_kbps > 0 {
                format!("{}K", self.speed_limit_kbps)
            } else {
                "0".to_string()
            }),
        );
        if !self.dir.is_empty() {
            m.insert("dir".into(), serde_json::Value::String(self.dir.clone()));
        }
        m
    }
}

/// Version string from `aria2c --version` (`aria2 version 1.37.0`).
pub fn parse_aria2_version(version_output: &str) -> Option<String> {
    let first = version_output.lines().next()?.trim();
    let rest = first.strip_prefix("aria2 version")?.trim();
    let version: String = rest
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '.' || *c == '-' || c.is_ascii_alphabetic())
        .collect();
    (!version.is_empty()).then_some(version)
}

/// What the native install flow did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InstallOutcome {
    Installed,
    /// The user dismissed the authentication dialog (polkit exit 126).
    AuthenticationDismissed,
    /// No polkit agent answered (exit 127): the prompt could not even be shown.
    NoAuthenticationAgent,
    /// The distribution has no package we can name, so there is nothing to run.
    NoKnownPackage,
    Failed(i32),
}

impl InstallOutcome {
    pub fn succeeded(self) -> bool {
        matches!(self, InstallOutcome::Installed)
    }

    /// Stable machine name for the JSON report. The QML side branches on this,
    /// so the wording of `message` stays free to change.
    pub fn code(self) -> &'static str {
        match self {
            InstallOutcome::Installed => "installed",
            InstallOutcome::AuthenticationDismissed => "dismissed",
            InstallOutcome::NoAuthenticationAgent => "no_agent",
            InstallOutcome::NoKnownPackage => "no_package",
            InstallOutcome::Failed(_) => "failed",
        }
    }

    /// Message for the user. Every failure hands over the command they can run
    /// themselves, so a dismissed prompt never becomes a dead end.
    pub fn message(self, install_command: &str) -> String {
        match self {
            InstallOutcome::Installed => "aria2 installed.".to_string(),
            InstallOutcome::AuthenticationDismissed => format!(
                "Installation cancelled. You can install it yourself with: {install_command}"
            ),
            InstallOutcome::NoAuthenticationAgent => format!(
                "No authentication dialog is available here. Run this in a terminal: {install_command}"
            ),
            InstallOutcome::NoKnownPackage => format!(
                "This distribution has no known aria2 package. Get it from {install_command} and try again."
            ),
            InstallOutcome::Failed(code) => format!(
                "Installing aria2 failed (exit {code}). Run this in a terminal to see why: {install_command}"
            ),
        }
    }
}

/// Map a privilege-helper exit code onto an outcome.
///
/// `pkexec` reports 126 when the authentication dialog was dismissed and 127
/// when it could not find an agent (or the command), which need different
/// messages: one is a choice, the other is a missing feature.
pub fn install_outcome(exit_code: i32) -> InstallOutcome {
    match exit_code {
        0 => InstallOutcome::Installed,
        126 => InstallOutcome::AuthenticationDismissed,
        127 => InstallOutcome::NoAuthenticationAgent,
        other => InstallOutcome::Failed(other),
    }
}

/// The package managers the shell can name an aria2 install command for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PackageManager {
    Pacman,
    Apt,
    Dnf,
    Zypper,
    Nix,
    Unknown,
}

/// Which package manager a distribution uses, from the text of `/etc/os-release`.
///
/// Both `ID` and `ID_LIKE` are read, because derivatives inherit their family
/// rather than restating it (`ID=cachyos`, `ID_LIKE=arch`). `ID_LIKE` may list
/// several families; the first match in the table wins.
pub fn package_manager_for_os_release(os_release: &str) -> PackageManager {
    let mut families: Vec<String> = Vec::new();
    for line in os_release.lines() {
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        if key != "ID" && key != "ID_LIKE" {
            continue;
        }
        let value = value.trim().trim_matches('"').to_ascii_lowercase();
        families.extend(value.split_whitespace().map(str::to_string));
    }

    let has = |ids: &[&str]| families.iter().any(|family| ids.contains(&family.as_str()));

    if has(&["arch", "cachyos", "manjaro", "endeavouros", "garuda", "artix", "arcolinux"]) {
        PackageManager::Pacman
    } else if has(&["debian", "ubuntu", "pop", "linuxmint", "raspbian", "elementary", "zorin", "kali"]) {
        PackageManager::Apt
    } else if has(&["fedora", "rhel", "centos", "rocky", "almalinux", "ol", "amzn"]) {
        PackageManager::Dnf
    } else if has(&["opensuse", "opensuse-leap", "opensuse-tumbleweed", "sles", "suse", "sled"]) {
        PackageManager::Zypper
    } else if has(&["nixos"]) {
        PackageManager::Nix
    } else {
        PackageManager::Unknown
    }
}

/// argv that installs aria2 through the distribution's package manager.
///
/// This is the *unprivileged* half: the caller prefixes it with the desktop's
/// privilege helper (`pkexec`), which is what shows the native password dialog.
/// `None` for a distribution we cannot name a package for, so the caller points
/// at the upstream build instead of inventing a command.
pub fn aria2_install_argv(
    package_manager: PackageManager,
) -> Option<Vec<String>> {
    let argv: Vec<&str> = match package_manager {
        PackageManager::Pacman => vec!["pacman", "-S", "--noconfirm", "aria2"],
        PackageManager::Apt => vec!["apt-get", "install", "-y", "aria2"],
        PackageManager::Dnf => vec!["dnf", "install", "-y", "aria2"],
        PackageManager::Zypper => vec!["zypper", "--non-interactive", "install", "aria2"],
        PackageManager::Nix => vec!["nix-env", "-iA", "nixpkgs.aria2"],
        PackageManager::Unknown => return None,
    };
    Some(argv.into_iter().map(str::to_string).collect())
}

/// The same install step, as the one-liner the user is shown.
pub fn aria2_install_command(
    package_manager: PackageManager,
) -> Option<&'static str> {
    match package_manager {
        PackageManager::Pacman => Some("sudo pacman -S aria2"),
        PackageManager::Apt => Some("sudo apt install aria2"),
        PackageManager::Dnf => Some("sudo dnf install aria2"),
        PackageManager::Zypper => Some("sudo zypper install aria2"),
        PackageManager::Nix => Some("nix-env -iA nixpkgs.aria2"),
        PackageManager::Unknown => None,
    }
}
