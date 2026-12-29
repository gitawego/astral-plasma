use serde::{Deserialize, Serialize};

/// Represents a single key-value entry in a KDE config file that was modified.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct GranularShortcutSnapshot {
    pub group: String,
    pub key: String,
    /// None if the key was previously absent/unset in the configuration
    pub previous_value: Option<String>,
    /// The key codes KGlobalAccel was holding before the session touched the
    /// action. A config rewrite does not move the live registration, so the
    /// restore replays these (absent in journals written before they were
    /// captured).
    #[serde(default)]
    pub keys: Vec<i32>,
}

/// Represents an external shortcut that originally claimed the key combination (e.g. Meta+Space)
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct DisplacedShortcut {
    pub group: String,
    pub key: String,
    pub full_value: String,
    /// Pre-session key codes of the displaced action, replayed on release.
    #[serde(default)]
    pub keys: Vec<i32>,
}

/// An atomic session backup tracking ONLY keys modified by this shell
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct AstralShortcutSessionBackup {
    pub timestamp: u64,
    pub affected_entries: Vec<GranularShortcutSnapshot>,
    pub previous_kwin_plugin_enabled: bool,
    pub displaced_action: Option<DisplacedShortcut>,
    #[serde(default)]
    pub displaced_actions: Vec<DisplacedShortcut>,
    /// Shortcut mode this session was claimed in (`meta-space`, `meta`,
    /// `alt-space`). Absent in journals written before the field existed, which
    /// reads as "claimed, mode unknown".
    #[serde(default)]
    pub mode: Option<String>,
    /// Boot the claim was made in.
    ///
    /// The journal outlives the process: after a reboot nothing ran the
    /// hand-back, and the recorded values are the only thing that can give the
    /// keys back. Stamping the boot is what lets the next session tell
    /// "my claim" from "a claim a previous boot left behind" and release the
    /// latter (`desktop_integration::claim_is_stale`). Absent in journals written
    /// before stamping existed, which reads as stale.
    #[serde(default)]
    pub boot_id: Option<String>,
}

/// Display label the KDE shortcuts editor shows for the launcher action.
///
/// This string is part of the *value* `scripts/bind_shortcuts.sh` writes, so it
/// has to match that script byte for byte - otherwise the claim check never
/// recognises its own work and every tick would re-bind. `test_shell_scripts`
/// pins the two sides together.
pub const LAUNCHER_BINDING_LABEL: &str = "Astral Plasma: Toggle Launcher";
/// Display label for the overview action, same contract as the launcher's.
pub const OVERVIEW_BINDING_LABEL: &str = "Astral Plasma: Active Apps Overview";
/// `Qt::Key_Meta` (bare Win/Super key) as stored by KGlobalAccel.
pub const QT_KEY_META: i32 = 16777250;
/// `Qt::AltModifier | Qt::Key_F1` as stored by KGlobalAccel.
pub const QT_KEY_ALT_F1: i32 = 150994992;

fn is_plasma_launcher(group: &str, key: &str) -> bool {
    group == "plasmashell" && key == "activate application launcher"
}

fn binding_has_meta(binding: &str) -> bool {
    binding
        .replace("\\t", "\t")
        .split('\t')
        .any(|part| part.trim().eq_ignore_ascii_case("Meta"))
}

/// The `kglobalshortcutsrc` value to write when releasing a snapshotted entry.
///
/// In KDE Plasma 6.1+, `[ModifierOnlyShortcuts]` is gone and the bare Win/Meta
/// key belongs solely to `plasmashell/activate application launcher` (whose
/// default is `Meta\tAlt+F1`). Earlier Astral sessions ran
/// `setForeignShortcut(..., [Alt+F1])`, which stripped `Meta` from the active
/// field and left `Alt+F1,Meta\tAlt+F1,Activate Application Launcher` on disk;
/// later snapshots faithfully recorded that poisoned value and left the Win
/// key dead after exit. When restoring that exact poisoned shape (active is
/// `Alt+F1` only while default includes `Meta`), reinstate the default active
/// binding. Explicit `none` disables and custom bindings are left untouched.
pub fn restored_entry_value(group: &str, key: &str, previous_value: &str) -> String {
    if !is_plasma_launcher(group, key) {
        return previous_value.to_string();
    }
    let normalized = previous_value.replace("\\t", "\t");
    let mut parts = normalized.splitn(3, ',');
    let active = parts.next().unwrap_or("").trim();
    let default = parts.next().unwrap_or("").trim();
    let label = parts.next();
    if active.eq_ignore_ascii_case("Alt+F1") && binding_has_meta(default) {
        let escaped_default = default.replace('\t', "\\t");
        match label {
            Some(l) => format!("{escaped_default},{escaped_default},{l}"),
            None => format!("{escaped_default},{escaped_default}"),
        }
    } else {
        previous_value.to_string()
    }
}

/// Live KGlobalAccel key codes to re-arm when releasing a snapshotted entry.
///
/// Mirrors [`restored_entry_value`]: when handing back a Plasma launcher entry
/// whose restored active field includes `Meta`, ensure `QT_KEY_META` is in the
/// replayed key list so the Win key works immediately without a re-login.
pub fn restored_entry_keys(
    group: &str,
    key: &str,
    previous_value: Option<&str>,
    recorded_keys: &[i32],
) -> Vec<i32> {
    let mut keys = recorded_keys.to_vec();
    if !is_plasma_launcher(group, key) {
        return keys;
    }
    if let Some(prev) = previous_value {
        let healed = restored_entry_value(group, key, prev);
        let active = healed.split(',').next().unwrap_or("");
        if binding_has_meta(active) && !keys.contains(&QT_KEY_META) {
            if !keys.contains(&QT_KEY_ALT_F1) && active.to_ascii_lowercase().contains("alt+f1") {
                keys.push(QT_KEY_ALT_F1);
            }
            keys.push(QT_KEY_META);
        }
    }
    keys
}

/// The `kglobalshortcutsrc` value the launcher action takes in a given mode.
///
/// Lives in the domain so the bind path, the reconciler and the tests all agree
/// on what "already claimed in this mode" means.
pub fn launcher_binding(mode: &str) -> String {
    let key = match mode {
        "meta" | "super" => "Meta",
        "alt-space" => "Alt+Space",
        _ => "Meta+Space",
    };
    format!("{key},none,{LAUNCHER_BINDING_LABEL}")
}

/// The overview action: bare Meta is the primary binding, except in `meta` mode
/// where the launcher owns Meta and the overview keeps Meta+W only.
pub fn overview_binding(mode: &str) -> String {
    let key = if matches!(mode, "meta" | "super") {
        "Meta+W"
    } else {
        "Meta\tMeta+W"
    };
    format!("{key},none,{OVERVIEW_BINDING_LABEL}")
}

/// Is the desktop already claimed in exactly the requested mode?
///
/// The journal records the claim and the live configuration proves it; both must
/// agree. A claim that is only half-present (journal there, keys overwritten by
/// Plasma) must be re-applied, and a claim for a *different* mode must be
/// re-applied rather than silently kept.
pub fn claim_is_current(
    journal_mode: Option<&str>,
    requested_mode: &str,
    launcher_value: Option<&str>,
    plugin_enabled: bool,
) -> bool {
    let expected = launcher_binding(requested_mode);
    journal_mode == Some(requested_mode)
        && plugin_enabled
        && launcher_value == Some(expected.as_str())
}

/// Merge freshly-read current entries into an EXISTING session backup.
///
/// The backup records pre-session state, and `snapshot` runs on every bind:
/// an already-recorded key must keep its ORIGINAL previous value even though
/// its current value has since been modified by an earlier bind. Only keys
/// the backup does not know yet - added to the monitored set after the
/// session started, e.g. the bare-Meta overview - are appended with their
/// pristine current value, so `restore` still reverts everything the project
/// manages. The first recorded displaced action wins; it fills in only when
/// absent. Returns the merged backup and whether anything changed.
pub fn merge_missing_entries(
    mut existing: AstralShortcutSessionBackup,
    fresh: Vec<GranularShortcutSnapshot>,
    fresh_displaced: Option<DisplacedShortcut>,
) -> (AstralShortcutSessionBackup, bool) {
    let mut changed = false;
    for entry in fresh {
        let known = existing
            .affected_entries
            .iter()
            .any(|e| e.group == entry.group && e.key == entry.key);
        if !known {
            existing.affected_entries.push(entry);
            changed = true;
        }
    }
    if existing.displaced_action.is_none() && fresh_displaced.is_some() {
        existing.displaced_action = fresh_displaced;
        changed = true;
    }
    (existing, changed)
}

/// Merge with multiple displaced actions support.
pub fn merge_missing_entries_multi(
    mut existing: AstralShortcutSessionBackup,
    fresh: Vec<GranularShortcutSnapshot>,
    fresh_displaced: Vec<DisplacedShortcut>,
) -> (AstralShortcutSessionBackup, bool) {
    let mut changed = false;
    for entry in fresh {
        let known = existing
            .affected_entries
            .iter()
            .any(|e| e.group == entry.group && e.key == entry.key);
        if !known {
            existing.affected_entries.push(entry);
            changed = true;
        }
    }
    for disp in fresh_displaced {
        let known = existing
            .displaced_actions
            .iter()
            .any(|d| d.group == disp.group && d.key == disp.key);
        if !known {
            if existing.displaced_action.is_none() {
                existing.displaced_action = Some(disp.clone());
            }
            existing.displaced_actions.push(disp);
            changed = true;
        }
    }
    (existing, changed)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn journal(boot_id: Option<&str>) -> AstralShortcutSessionBackup {
        AstralShortcutSessionBackup {
            timestamp: 0,
            affected_entries: Vec::new(),
            previous_kwin_plugin_enabled: false,
            displaced_action: None,
            displaced_actions: Vec::new(),
            mode: Some("meta-space".to_string()),
            boot_id: boot_id.map(str::to_string),
        }
    }

    #[test]
    fn a_merge_never_restamps_the_claim_with_this_boot() {
        // The journal records where the claim *came from*; a later bind in a
        // newer boot must not rewrite its origin, or the claim would look like
        // this boot's and never be handed back.
        let (merged, _) = merge_missing_entries_multi(
            journal(Some("boot-a")),
            vec![GranularShortcutSnapshot {
                group: "kwin".to_string(),
                key: "AstralLauncher".to_string(),
                previous_value: Some("none,none".to_string()),
                keys: Vec::new(),
            }],
            Vec::new(),
        );
        assert_eq!(merged.boot_id.as_deref(), Some("boot-a"));
    }

    #[test]
    fn an_unstamped_journal_stays_unstamped_through_a_merge() {
        let (merged, _) = merge_missing_entries(journal(None), Vec::new(), None);
        assert_eq!(merged.boot_id, None);
    }

    #[test]
    fn bindings_follow_the_mode() {
        assert!(launcher_binding("meta-space").starts_with("Meta+Space,none,"));
        assert!(launcher_binding("meta").starts_with("Meta,none,"));
        assert!(launcher_binding("super").starts_with("Meta,none,"));
        assert!(launcher_binding("alt-space").starts_with("Alt+Space,none,"));
        assert!(overview_binding("meta-space").starts_with("Meta\tMeta+W,none,"));
        assert!(overview_binding("meta").starts_with("Meta+W,none,"));
    }

    #[test]
    fn a_claim_is_only_current_when_journal_and_config_agree() {
        let launcher = launcher_binding("meta-space");
        assert!(claim_is_current(
            Some("meta-space"),
            "meta-space",
            Some(launcher.as_str()),
            true
        ));
        // A different mode, a half-restored configuration, a disabled plugin or
        // a legacy journal without a mode all mean the bind has to run again.
        assert!(!claim_is_current(
            Some("meta"),
            "meta-space",
            Some(launcher.as_str()),
            true
        ));
        assert!(!claim_is_current(
            Some("meta-space"),
            "meta-space",
            None,
            true
        ));
        assert!(!claim_is_current(
            Some("meta-space"),
            "meta-space",
            Some("Alt+F1,none,Activate Application Launcher"),
            true
        ));
        assert!(!claim_is_current(
            Some("meta-space"),
            "meta-space",
            Some(launcher.as_str()),
            false
        ));
        assert!(!claim_is_current(
            None,
            "meta-space",
            Some(launcher.as_str()),
            true
        ));
    }

    #[test]
    fn poisoned_plasma_launcher_reclaims_bare_meta() {
        let poisoned = "Alt+F1,Meta\\tAlt+F1,Activate Application Launcher";
        assert_eq!(
            restored_entry_value("plasmashell", "activate application launcher", poisoned),
            "Meta\\tAlt+F1,Meta\\tAlt+F1,Activate Application Launcher"
        );
        assert_eq!(
            restored_entry_keys(
                "plasmashell",
                "activate application launcher",
                Some(poisoned),
                &[QT_KEY_ALT_F1]
            ),
            vec![QT_KEY_ALT_F1, QT_KEY_META]
        );
    }

    #[test]
    fn healthy_custom_or_disabled_bindings_are_preserved() {
        let healthy = "Meta\\tAlt+F1,Meta\\tAlt+F1,Activate Application Launcher";
        assert_eq!(
            restored_entry_value("plasmashell", "activate application launcher", healthy),
            healthy
        );
        assert_eq!(
            restored_entry_keys(
                "plasmashell",
                "activate application launcher",
                Some(healthy),
                &[QT_KEY_META, QT_KEY_ALT_F1]
            ),
            vec![QT_KEY_META, QT_KEY_ALT_F1]
        );
        // Legacy journal without captured codes still restores Meta + Alt+F1 when active contains Meta.
        assert_eq!(
            restored_entry_keys(
                "plasmashell",
                "activate application launcher",
                Some(healthy),
                &[]
            ),
            vec![QT_KEY_ALT_F1, QT_KEY_META]
        );
        // Explicit user disable or custom binding stays untouched.
        let disabled = "none,Meta\\tAlt+F1,Activate Application Launcher";
        assert_eq!(
            restored_entry_value("plasmashell", "activate application launcher", disabled),
            disabled
        );
        assert!(restored_entry_keys(
            "plasmashell",
            "activate application launcher",
            Some(disabled),
            &[]
        )
        .is_empty());

        let custom = "Ctrl+Esc,Meta\\tAlt+F1,Activate Application Launcher";
        assert_eq!(
            restored_entry_value("plasmashell", "activate application launcher", custom),
            custom
        );
        assert_eq!(
            restored_entry_keys(
                "plasmashell",
                "activate application launcher",
                Some(custom),
                &[12345]
            ),
            vec![12345]
        );
        // Non-launcher actions stay untouched.
        let other = "Alt+F1,Meta\\tAlt+F1,Something Else";
        assert_eq!(restored_entry_value("kwin", "Overview", other), other);
        assert_eq!(
            restored_entry_keys("kwin", "Overview", Some(other), &[QT_KEY_ALT_F1]),
            vec![QT_KEY_ALT_F1]
        );
    }
}
