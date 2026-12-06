use crate::domain::ai_quota::{
    agy_credential_can_probe_value, epoch_millis_to_rfc3339, parse_agy_quota, parse_minimax_usage,
    parse_opencode_usage, parse_xiaomi_usage, provider_display_name, provider_failure_message,
    provider_icon, AiProviderQuota, AiQuotaSnapshot, ProviderAccount, QuotaWindow,
    AGY_PROBE_TIMEOUT_SECS,
};
use crate::infrastructure::scanners::ToolConfigAggregator;
use crate::infrastructure::token_cache_analytics::TokenCacheAnalytics;
use std::fs;
use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, SystemTime};

pub struct AiQuotaAdapter {
    custom_cache_dir: Option<PathBuf>,
    custom_config_dir: Option<PathBuf>,
    custom_legacy_config_dir: Option<PathBuf>,
}

/// Already-loaded sources used to resolve the active Gemini identity.
///
/// Live credential stores (`keyring_payload` and the `agy` token files) are the only
/// credential sources; see [`AiQuotaAdapter::get_active_gemini_email`].
#[derive(Default)]
pub struct GeminiIdentitySources<'a> {
    pub keyring_payload: Option<&'a serde_json::Value>,
    pub cli_token_payload: Option<&'a serde_json::Value>,
    pub jetski_token_payload: Option<&'a serde_json::Value>,
    pub marker: Option<&'a str>,
    pub account_records: &'a [serde_json::Value],
}

impl Default for AiQuotaAdapter {
    fn default() -> Self {
        Self {
            custom_cache_dir: None,
            custom_config_dir: None,
            custom_legacy_config_dir: None,
        }
    }
}

/// Create an owner-only directory (0700) for credential material.
fn ensure_private_dir(path: &Path) {
    let _ = fs::create_dir_all(path);
    let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o700));
}

/// Write a credential file atomically with 0600 permissions. The temp file is created with
/// `create_new` and the final rename keeps a reader from seeing a half-written JSON document.
fn write_private(path: &Path, contents: &str) -> std::io::Result<()> {
    if let Some(parent) = path.parent() {
        ensure_private_dir(parent);
    }
    let nonce = SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or(0);
    let temporary = path.with_extension(format!("tmp-{}-{nonce}", std::process::id()));
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&temporary)?;
    if let Err(error) = file
        .write_all(contents.as_bytes())
        .and_then(|_| file.flush())
    {
        let _ = fs::remove_file(&temporary);
        return Err(error);
    }
    drop(file);
    if let Err(error) = fs::rename(&temporary, path) {
        let _ = fs::remove_file(&temporary);
        return Err(error);
    }
    let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o600));
    Ok(())
}

/// Repair permissions on an existing account tree (older releases wrote 0644 files).
fn secure_private_tree(root: &Path) {
    let Ok(metadata) = fs::symlink_metadata(root) else {
        return;
    };
    if metadata.file_type().is_symlink() {
        return;
    }
    let _ = fs::set_permissions(root, fs::Permissions::from_mode(0o700));
    if let Ok(entries) = fs::read_dir(root) {
        for entry in entries.flatten() {
            let path = entry.path();
            let Ok(metadata) = fs::symlink_metadata(&path) else {
                continue;
            };
            if metadata.file_type().is_symlink() {
                continue;
            }
            if metadata.is_dir() {
                secure_private_tree(&path);
            } else if path.extension().and_then(|extension| extension.to_str()) == Some("json") {
                let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
            }
        }
    }
}

impl AiQuotaAdapter {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn with_cache_dir(dir: PathBuf) -> Self {
        Self {
            custom_cache_dir: Some(dir),
            custom_config_dir: None,
            custom_legacy_config_dir: None,
        }
    }

    pub fn with_dirs(
        cache_dir: PathBuf,
        config_dir: PathBuf,
        legacy_config_dir: Option<PathBuf>,
    ) -> Self {
        Self {
            custom_cache_dir: Some(cache_dir),
            custom_config_dir: Some(config_dir),
            custom_legacy_config_dir: legacy_config_dir,
        }
    }

    fn get_home() -> Option<PathBuf> {
        std::env::var("HOME").ok().map(PathBuf::from)
    }

    pub fn get_config_dir(&self) -> Option<PathBuf> {
        if let Some(ref d) = self.custom_config_dir {
            return Some(d.clone());
        }
        let home = Self::get_home()?;
        Some(home.join(".config/astral-plasma"))
    }

    pub fn get_legacy_config_dir(&self) -> Option<PathBuf> {
        if let Some(ref d) = self.custom_legacy_config_dir {
            return Some(d.clone());
        }
        let home = Self::get_home()?;
        Some(home.join(".config/token-tracker"))
    }

    pub fn get_cache_file(&self) -> Option<PathBuf> {
        if let Some(ref d) = self.custom_cache_dir {
            return Some(d.join("ai_quotas.json"));
        }
        let home = Self::get_home()?;
        Some(home.join(".cache/astral-plasma/ai_quotas.json"))
    }

    pub fn get_gemini_cli_token_file() -> Option<PathBuf> {
        let home = Self::get_home()?;
        Some(home.join(".gemini/antigravity-cli/antigravity-oauth-token"))
    }

    pub fn get_gemini_jetski_token_file() -> Option<PathBuf> {
        let home = Self::get_home()?;
        Some(home.join(".gemini/jetski-standalone-oauth-token"))
    }

    pub fn get_gemini_accounts_dir(&self) -> Option<PathBuf> {
        let cfg = self.get_config_dir()?;
        Some(cfg.join("accounts/gemini"))
    }

    pub fn get_accounts_dir_for(&self, provider_id: &str) -> Option<PathBuf> {
        let cfg = self.get_config_dir()?;
        Some(cfg.join(format!("accounts/{}", provider_id)))
    }

    pub fn get_credentials_file(&self) -> Option<PathBuf> {
        let cfg = self.get_config_dir()?;
        Some(cfg.join("credentials.json"))
    }

    /// Ensures self-contained storage under ~/.config/astral-plasma/accounts/.
    /// If no accounts exist in Astral Plasma:
    /// 1. Migrates existing accounts and credentials from ~/.config/token-tracker (one-time).
    /// 2. If token-tracker doesn't exist either, auto-bootstraps from Desktop Keyring
    ///    or ~/.gemini/antigravity-cli/antigravity-oauth-token.
    /// Repair permissions on Astral-owned credential storage. Older releases wrote 0644 files.
    fn secure_storage(&self) {
        if let Some(config_dir) = self.get_config_dir() {
            secure_private_tree(&config_dir.join("accounts"));
            if let Some(credentials) = self.get_credentials_file() {
                let _ = fs::set_permissions(&credentials, fs::Permissions::from_mode(0o600));
            }
        }
    }

    pub fn ensure_storage_migrated(&self) {
        self.secure_storage();
        let gemini_dir = match self.get_gemini_accounts_dir() {
            Some(d) => d,
            None => return,
        };

        let mut has_accounts = false;
        if gemini_dir.exists() {
            if let Ok(entries) = fs::read_dir(&gemini_dir) {
                for e in entries.flatten() {
                    if e.path().extension().and_then(|s| s.to_str()) == Some("json") {
                        has_accounts = true;
                        break;
                    }
                }
            }
        }

        if has_accounts {
            return;
        }

        // 1. One-time migration from legacy token-tracker if present
        if let Some(legacy_dir) = self.get_legacy_config_dir() {
            let legacy_accounts = legacy_dir.join("accounts");
            if legacy_accounts.exists() {
                let _ = fs::create_dir_all(&gemini_dir);
                if let Ok(entries) = fs::read_dir(&legacy_accounts) {
                    for prov_entry in entries.flatten() {
                        let prov_path = prov_entry.path();
                        if prov_path.is_dir() {
                            let prov_name = prov_path.file_name().unwrap_or_default();
                            if let Some(dest_prov_dir) =
                                self.get_accounts_dir_for(&prov_name.to_string_lossy())
                            {
                                let _ = fs::create_dir_all(&dest_prov_dir);
                                if let Ok(acc_files) = fs::read_dir(&prov_path) {
                                    for af in acc_files.flatten() {
                                        let p = af.path();
                                        if let Some(fname) = p.file_name() {
                                            let _ = fs::copy(&p, dest_prov_dir.join(fname));
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Copy credentials.json
                let legacy_creds = legacy_dir.join("credentials.json");
                if legacy_creds.exists() {
                    if let Some(dest_creds) = self.get_credentials_file() {
                        if !dest_creds.exists() {
                            if let Some(parent) = dest_creds.parent() {
                                let _ = fs::create_dir_all(parent);
                            }
                            let _ = fs::copy(&legacy_creds, &dest_creds);
                        }
                    }
                }

                // Copy .antigravity_last_active
                let legacy_active = legacy_accounts.join("gemini/.antigravity_last_active");
                if legacy_active.exists() {
                    let _ = fs::copy(&legacy_active, gemini_dir.join(".antigravity_last_active"));
                }

                // Re-check
                if let Ok(entries) = fs::read_dir(&gemini_dir) {
                    for e in entries.flatten() {
                        if e.path().extension().and_then(|s| s.to_str()) == Some("json") {
                            has_accounts = true;
                            break;
                        }
                    }
                }
            }
        }

        if has_accounts {
            self.secure_storage();
            return;
        }

        // 2. Fresh user auto-bootstrap from Desktop Keyring or Antigravity CLI token
        let _ = fs::create_dir_all(&gemini_dir);
        let mut credential_payload: Option<String> = None;
        let mut active_email: Option<String> = None;

        if let Ok(output) = Command::new("secret-tool")
            .args(["lookup", "service", "gemini", "username", "antigravity"])
            .output()
        {
            if output.status.success() && !output.stdout.is_empty() {
                let raw = String::from_utf8_lossy(&output.stdout).trim().to_string();
                if !raw.is_empty() {
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                        if let Some(id_token) = v.get("id_token").and_then(|t| t.as_str()) {
                            active_email = Self::decode_email_from_jwt(id_token);
                        }
                        credential_payload = Some(raw);
                    }
                }
            }
        }

        if credential_payload.is_none() {
            if let Some(token_path) = Self::get_gemini_cli_token_file() {
                if let Ok(content) = fs::read_to_string(token_path) {
                    if let Ok(v) = serde_json::from_str::<serde_json::Value>(&content) {
                        let access_token = v
                            .pointer("/token/access_token")
                            .and_then(|t| t.as_str())
                            .unwrap_or("");
                        let refresh_token = v
                            .pointer("/token/refresh_token")
                            .and_then(|t| t.as_str())
                            .unwrap_or("");
                        if !access_token.is_empty() || !refresh_token.is_empty() {
                            let cred = serde_json::json!({
                                "access_token": access_token,
                                "refresh_token": refresh_token,
                                "token_type": "Bearer"
                            });
                            credential_payload = Some(cred.to_string());
                        }
                    }
                }
            }
        }

        if let Some(cred_str) = credential_payload {
            let email_str = active_email.unwrap_or_else(|| "antigravity@gemini".to_string());
            let default_account = serde_json::json!({
                "id": "antigravity_primary",
                "provider_id": "gemini",
                "label": "Antigravity Primary",
                "identity": email_str,
                "auth_type": "oauth2",
                "credential": cred_str,
                "is_active": true
            });

            let target_path = gemini_dir.join("antigravity_primary.json");
            if let Ok(content) = serde_json::to_string_pretty(&default_account) {
                let _ = write_private(&target_path, &content);
                let _ = fs::write(gemini_dir.join(".antigravity_last_active"), &email_str);
            }
        }

        self.secure_storage();
    }

    fn read_json_file(path: &Path) -> Option<serde_json::Value> {
        fs::read_to_string(path)
            .ok()
            .and_then(|content| serde_json::from_str(&content).ok())
    }

    fn load_gemini_account_records(&self) -> Vec<serde_json::Value> {
        let Some(dir) = self.get_gemini_accounts_dir() else {
            return Vec::new();
        };
        let Ok(entries) = fs::read_dir(dir) else {
            return Vec::new();
        };
        entries
            .flatten()
            .filter(|entry| entry.path().extension().and_then(|s| s.to_str()) == Some("json"))
            .filter_map(|entry| Self::read_json_file(&entry.path()))
            .collect()
    }

    /// Single Source of Truth (SSOT): Resolves the currently active Gemini account identity.
    ///
    /// The desktop keyring (service: gemini, username: antigravity) is what `agy`
    /// authenticates against, so it is the authoritative live source. The `agy` token
    /// files follow. Stored account records and the last-active marker are fallbacks.
    pub fn get_active_gemini_email(&self) -> Option<String> {
        let mut keyring_payload = None;
        let mut cli_token_payload = None;
        let mut jetski_token_payload = None;

        // If not in isolated test directory, query the live keyring and agy token files.
        if self.custom_config_dir.is_none() {
            if let Ok(output) = Command::new("secret-tool")
                .args(["lookup", "service", "gemini", "username", "antigravity"])
                .output()
            {
                if output.status.success() && !output.stdout.is_empty() {
                    keyring_payload = serde_json::from_slice(&output.stdout).ok();
                }
            }

            if let Some(token_path) = Self::get_gemini_cli_token_file() {
                cli_token_payload = Self::read_json_file(&token_path);
            }

            if let Some(token_path) = Self::get_gemini_jetski_token_file() {
                jetski_token_payload = Self::read_json_file(&token_path);
            }
        }

        let marker = self
            .get_gemini_accounts_dir()
            .and_then(|dir| fs::read_to_string(dir.join(".antigravity_last_active")).ok());
        let account_records = self.load_gemini_account_records();

        Self::resolve_active_gemini_email(GeminiIdentitySources {
            keyring_payload: keyring_payload.as_ref(),
            cli_token_payload: cli_token_payload.as_ref(),
            jetski_token_payload: jetski_token_payload.as_ref(),
            marker: marker.as_deref(),
            account_records: &account_records,
        })
    }

    /// Resolves the active Gemini email from already-loaded credential sources.
    pub fn resolve_active_gemini_email(sources: GeminiIdentitySources<'_>) -> Option<String> {
        // Live credential stores first: this is the account `agy` is actually using.
        for payload in [
            sources.keyring_payload,
            sources.cli_token_payload,
            sources.jetski_token_payload,
        ]
        .into_iter()
        .flatten()
        {
            if let Some(email) = Self::gemini_email_from_credential(payload) {
                return Some(email);
            }
            if let Some(token) = Self::gemini_token_from_credential(payload) {
                if let Some(email) =
                    Self::gemini_account_email_by_token(sources.account_records, token)
                {
                    return Some(email);
                }
            }
        }

        if let Some(marker) = sources.marker.map(str::trim).filter(|m| !m.is_empty()) {
            return Some(marker.to_string());
        }

        sources
            .account_records
            .iter()
            .find(|record| {
                record.get("is_active").and_then(|active| active.as_bool()) == Some(true)
            })
            .and_then(|record| {
                record
                    .get("identity")
                    .and_then(|identity| identity.as_str())
            })
            .map(str::trim)
            .filter(|identity| !identity.is_empty())
            .map(str::to_string)
    }

    fn gemini_email_from_credential(payload: &serde_json::Value) -> Option<String> {
        for email in [
            payload.get("id_token_email").and_then(|e| e.as_str()),
            payload.get("email").and_then(|e| e.as_str()),
            payload.pointer("/token/email").and_then(|e| e.as_str()),
        ]
        .into_iter()
        .flatten()
        {
            let email = email.trim();
            if !email.is_empty() {
                return Some(email.to_string());
            }
        }

        for id_token in [
            payload.get("id_token").and_then(|t| t.as_str()),
            payload.pointer("/token/id_token").and_then(|t| t.as_str()),
        ]
        .into_iter()
        .flatten()
        {
            if let Some(email) = Self::decode_email_from_jwt(id_token) {
                let email = email.trim();
                if !email.is_empty() {
                    return Some(email.to_string());
                }
            }
        }

        None
    }

    fn gemini_token_from_credential(payload: &serde_json::Value) -> Option<&str> {
        [
            payload.pointer("/token/refresh_token"),
            payload.pointer("/refresh_token"),
            payload.pointer("/token/access_token"),
            payload.pointer("/access_token"),
        ]
        .into_iter()
        .flatten()
        .filter_map(|token| token.as_str())
        .map(str::trim)
        .find(|token| !token.is_empty())
    }

    fn gemini_account_email_by_token(records: &[serde_json::Value], token: &str) -> Option<String> {
        records.iter().find_map(|record| {
            let contains_token = record
                .get("credential")
                .and_then(|credential| credential.as_str())
                .map(|credential| credential.contains(token))
                .unwrap_or(false);
            if !contains_token {
                return None;
            }
            record
                .get("identity")
                .and_then(|identity| identity.as_str())
                .map(str::trim)
                .filter(|identity| !identity.is_empty())
                .map(str::to_string)
        })
    }

    /// Decodes the email claim from an unencrypted JWT id_token without external dependencies.
    fn decode_email_from_jwt(jwt: &str) -> Option<String> {
        let parts: Vec<&str> = jwt.split('.').collect();
        if parts.len() < 2 {
            return None;
        }

        let payload_b64 = parts[1];
        let mut padded = payload_b64.replace('-', "+").replace('_', "/");
        while padded.len() % 4 != 0 {
            padded.push('=');
        }

        let decoded_bytes = Self::base64_decode(&padded)?;
        let json_str = String::from_utf8(decoded_bytes).ok()?;
        let v: serde_json::Value = serde_json::from_str(&json_str).ok()?;
        v.get("email")
            .and_then(|e| e.as_str())
            .map(|s| s.to_string())
    }

    fn base64_decode(input: &str) -> Option<Vec<u8>> {
        const B64_CHARS: &[u8; 64] =
            b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        let mut result = Vec::new();
        let mut buf = 0u32;
        let mut bits = 0;

        for &byte in input.as_bytes() {
            if byte == b'=' {
                break;
            }
            let val = match B64_CHARS.iter().position(|&c| c == byte) {
                Some(idx) => idx as u32,
                None => continue,
            };
            buf = (buf << 6) | val;
            bits += 6;
            if bits >= 8 {
                bits -= 8;
                result.push((buf >> bits) as u8);
                buf &= (1 << bits) - 1;
            }
        }

        if result.is_empty() {
            None
        } else {
            Some(result)
        }
    }

    /// Matches a refresh_token or access_token against accounts in Astral Plasma accounts directory.
    pub fn find_account_email_by_token(&self, token_str: &str) -> Option<String> {
        Self::gemini_account_email_by_token(&self.load_gemini_account_records(), token_str)
    }

    /// Loads all configured Gemini accounts from ~/.config/astral-plasma/accounts/gemini/*.json
    pub fn load_configured_gemini_accounts(
        &self,
        active_email: Option<&str>,
    ) -> Vec<ProviderAccount> {
        self.ensure_storage_migrated();

        let mut accounts = Vec::new();
        let dir = match self.get_gemini_accounts_dir() {
            Some(d) => d,
            None => return accounts,
        };

        if !dir.exists() {
            return accounts;
        }

        if let Ok(entries) = fs::read_dir(dir) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(content) = fs::read_to_string(&path) {
                        if let Ok(v) = serde_json::from_str::<serde_json::Value>(&content) {
                            let id = v
                                .get("id")
                                .and_then(|i| i.as_str())
                                .unwrap_or("")
                                .to_string();
                            let label = v
                                .get("label")
                                .and_then(|l| l.as_str())
                                .unwrap_or("")
                                .to_string();
                            let identity = v
                                .get("identity")
                                .and_then(|id| id.as_str())
                                .unwrap_or("")
                                .to_string();
                            let is_act = match active_email {
                                Some(ae) => identity.eq_ignore_ascii_case(ae),
                                None => v
                                    .get("is_active")
                                    .and_then(|a| a.as_bool())
                                    .unwrap_or(false),
                            };

                            accounts.push(ProviderAccount {
                                id,
                                label,
                                identity,
                                is_active: is_act,
                                // Antigravity's official quota payload carries no
                                // plan tier. Stored values from older releases were
                                // hard-coded "Google AI Pro"; ignore them rather than
                                // let a stale guess drive the plan badge.
                                plan_type: None,
                                five_hour_remaining_percent: None,
                                weekly_remaining_percent: None,
                                monthly_remaining_percent: None,
                                windows: Vec::new(),
                            });
                        }
                    }
                }
            }
        }

        accounts.sort_by(|a, b| a.identity.cmp(&b.identity));
        accounts
    }

    /// Mirrors the account the official CLI is signed into into the shell's account
    /// store, so an account added or re-authenticated in `agy` can be switched back
    /// to here. Local only: the credential comes from the same keyring `agy` uses.
    fn sync_active_gemini_account(&self, active_email: Option<&str>) {
        let Some(email) = active_email else {
            return;
        };
        let Some(token) = self.live_gemini_token() else {
            return;
        };
        let _ = self.sync_gemini_account_from_token(email, &token.to_string());
    }

    /// Reads the live Gemini token from the keyring, then the CLI token file.
    /// Only the token object is returned, never the surrounding auth metadata.
    fn live_gemini_token(&self) -> Option<serde_json::Value> {
        if self.custom_config_dir.is_some() {
            return None;
        }

        if let Ok(output) = Command::new("secret-tool")
            .args(["lookup", "service", "gemini", "username", "antigravity"])
            .output()
        {
            if output.status.success() && !output.stdout.is_empty() {
                if let Ok(payload) = serde_json::from_slice::<serde_json::Value>(&output.stdout) {
                    let token = payload.get("token").unwrap_or(&payload);
                    if token.get("access_token").and_then(|t| t.as_str()).is_some()
                        || token.get("refresh_token").and_then(|t| t.as_str()).is_some()
                    {
                        return Some(token.clone());
                    }
                }
            }
        }

        for path in [
            Self::get_gemini_cli_token_file(),
            Self::get_gemini_jetski_token_file(),
        ]
        .into_iter()
        .flatten()
        {
            if let Some(payload) = Self::read_json_file(&path) {
                let token = payload.get("token").unwrap_or(&payload);
                if token.get("access_token").and_then(|t| t.as_str()).is_some()
                    || token.get("refresh_token").and_then(|t| t.as_str()).is_some()
                {
                    return Some(token.clone());
                }
            }
        }

        None
    }

    /// Upserts one Gemini account record from a token the official CLI produced.
    ///
    /// Public and network-free so tests can pin the import path without a keyring.
    pub fn sync_gemini_account_from_token(
        &self,
        email: &str,
        credential: &str,
    ) -> Result<(), String> {
        let email = email.trim();
        if email.is_empty() {
            return Err("Cannot sync a Gemini account without an identity".to_string());
        }

        let dir = self
            .get_gemini_accounts_dir()
            .ok_or_else(|| "Cannot find gemini accounts directory".to_string())?;
        fs::create_dir_all(&dir)
            .map_err(|e| format!("Cannot create gemini accounts directory: {}", e))?;

        let mut found = false;
        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|s| s.to_str()) != Some("json") {
                    continue;
                }
                let Ok(content) = fs::read_to_string(&path) else {
                    continue;
                };
                let Ok(mut record) = serde_json::from_str::<serde_json::Value>(&content) else {
                    continue;
                };
                let identity = record
                    .get("identity")
                    .and_then(|i| i.as_str())
                    .unwrap_or("");
                let matches = identity.eq_ignore_ascii_case(email);
                let mut changed = false;

                if matches {
                    found = true;
                    if record.get("is_active").and_then(|a| a.as_bool()) != Some(true) {
                        if let Some(obj) = record.as_object_mut() {
                            obj.insert("is_active".to_string(), serde_json::Value::Bool(true));
                        }
                        changed = true;
                    }
                    if record.get("credential").and_then(|c| c.as_str()) != Some(credential) {
                        if let Some(obj) = record.as_object_mut() {
                            obj.insert(
                                "credential".to_string(),
                                serde_json::Value::String(credential.to_string()),
                            );
                        }
                        changed = true;
                    }
                } else if record.get("is_active").and_then(|a| a.as_bool()) == Some(true) {
                    if let Some(obj) = record.as_object_mut() {
                        obj.insert("is_active".to_string(), serde_json::Value::Bool(false));
                    }
                    changed = true;
                }

                if changed {
                    if let Ok(updated) = serde_json::to_string_pretty(&record) {
                        write_private(&path, &updated)
                            .map_err(|e| format!("Cannot update Gemini account record: {}", e))?;
                    }
                }
            }
        }

        if !found {
            let now = SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .unwrap_or_default();
            let stamp = now.as_millis();
            let mut id = format!("gemini_{stamp}");
            let mut target = dir.join(format!("{id}.json"));
            let mut suffix = 0;
            // Two accounts imported inside the same millisecond must not overwrite
            // each other; pick the first free filename.
            while target.exists() {
                suffix += 1;
                id = format!("gemini_{stamp}_{suffix}");
                target = dir.join(format!("{id}.json"));
            }
            let label = serde_json::from_str::<serde_json::Value>(credential)
                .ok()
                .and_then(|v| v.get("name").and_then(|n| n.as_str()).map(|s| s.to_string()))
                .filter(|name| !name.trim().is_empty())
                .unwrap_or_else(|| email.to_string());
            let record = serde_json::json!({
                "id": id,
                "provider_id": "gemini",
                "label": label,
                "identity": email,
                "auth_type": "google_oauth",
                "credential": credential,
                "is_active": true
            });
            let serialized = serde_json::to_string_pretty(&record)
                .map_err(|e| format!("Cannot serialize Gemini account record: {}", e))?;
            write_private(&target, &serialized)
                .map_err(|e| format!("Cannot write Gemini account record: {}", e))?;
        }

        let _ = fs::write(dir.join(".antigravity_last_active"), email);
        self.secure_storage();
        Ok(())
    }

    /// Loads all configured accounts for any provider from ~/.config/astral-plasma/accounts/<provider>/*.json
    pub fn load_provider_accounts(&self, provider_id: &str) -> Vec<ProviderAccount> {
        let mut accounts = Vec::new();
        let dir = match self.get_accounts_dir_for(provider_id) {
            Some(d) => d,
            None => return accounts,
        };
        if !dir.exists() {
            return accounts;
        }
        if let Ok(entries) = fs::read_dir(dir) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(content) = fs::read_to_string(&path) {
                        if let Ok(v) = serde_json::from_str::<serde_json::Value>(&content) {
                            let id = v
                                .get("id")
                                .and_then(|i| i.as_str())
                                .unwrap_or("")
                                .to_string();
                            let label = v
                                .get("label")
                                .and_then(|l| l.as_str())
                                .unwrap_or("")
                                .to_string();
                            let raw_identity = v
                                .get("identity")
                                .and_then(|id| id.as_str())
                                .unwrap_or("")
                                .trim()
                                .to_string();
                            let identity = if !raw_identity.is_empty() {
                                raw_identity
                            } else if !label.trim().is_empty() {
                                label.clone()
                            } else {
                                id.clone()
                            };
                            let is_act =
                                v.get("is_active").and_then(|a| a.as_bool()).unwrap_or(true);
                            let plan_type = v
                                .get("plan_type")
                                .and_then(|pt| pt.as_str())
                                .map(|s| s.to_string());
                            accounts.push(ProviderAccount {
                                id,
                                label,
                                identity,
                                is_active: is_act,
                                plan_type,
                                five_hour_remaining_percent: None,
                                weekly_remaining_percent: None,
                                monthly_remaining_percent: None,
                                windows: Vec::new(),
                            });
                        }
                    }
                }
            }
        }
        accounts.sort_by(|a, b| a.identity.cmp(&b.identity).then_with(|| a.id.cmp(&b.id)));
        accounts
    }

    /// Switches the active Gemini account directly in the Desktop Keyring and Antigravity CLI token file.
    pub fn switch_gemini_account(&self, target_id_or_email: &str) -> Result<String, String> {
        self.ensure_storage_migrated();

        let dir = self
            .get_gemini_accounts_dir()
            .ok_or_else(|| "Cannot find gemini accounts directory".to_string())?;

        let mut target_account: Option<(String, serde_json::Value)> = None;

        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let path = entry.path();
                if path.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(content) = fs::read_to_string(&path) {
                        if let Ok(mut v) = serde_json::from_str::<serde_json::Value>(&content) {
                            let id = v
                                .get("id")
                                .and_then(|i| i.as_str())
                                .unwrap_or("")
                                .to_string();
                            let identity = v
                                .get("identity")
                                .and_then(|i| i.as_str())
                                .unwrap_or("")
                                .to_string();

                            let is_target = id == target_id_or_email
                                || identity.eq_ignore_ascii_case(target_id_or_email);
                            if is_target {
                                target_account = Some((identity.clone(), v.clone()));
                                if let Some(obj) = v.as_object_mut() {
                                    obj.insert(
                                        "is_active".to_string(),
                                        serde_json::Value::Bool(true),
                                    );
                                }
                            } else if let Some(obj) = v.as_object_mut() {
                                obj.insert("is_active".to_string(), serde_json::Value::Bool(false));
                            }

                            // Write back is_active status
                            if let Ok(updated_json) = serde_json::to_string_pretty(&v) {
                                let _ = fs::write(&path, updated_json);
                            }
                        }
                    }
                }
            }
        }

        let (target_email, target_json) =
            target_account.ok_or_else(|| format!("Account '{}' not found", target_id_or_email))?;

        let raw_cred = target_json
            .get("credential")
            .and_then(|c| c.as_str())
            .unwrap_or("");
        if raw_cred.is_empty() {
            return Err("Account has no credential stored".to_string());
        }

        let cred_obj: serde_json::Value =
            serde_json::from_str(raw_cred).unwrap_or_else(|_| serde_json::json!({}));

        // Hand the stored credential to the official CLI. The shell never refreshes
        // Antigravity's OAuth token itself: `agy` owns that exchange, so the account
        // stays inside the sanctioned client and no third-party process impersonates
        // Antigravity's OAuth client.
        let access_tok = cred_obj
            .get("access_token")
            .and_then(|t| t.as_str())
            .unwrap_or("");
        let refresh_tok = cred_obj
            .get("refresh_token")
            .and_then(|t| t.as_str())
            .unwrap_or("");
        if access_tok.is_empty() && refresh_tok.is_empty() {
            return Err("Account has no usable Gemini credential".to_string());
        }

        let exp_ts = cred_obj
            .get("expires_at")
            .and_then(|e| e.as_i64())
            .unwrap_or(0);
        let mut token_obj = serde_json::Map::new();
        token_obj.insert(
            "access_token".to_string(),
            serde_json::Value::String(access_tok.to_string()),
        );
        token_obj.insert(
            "token_type".to_string(),
            serde_json::Value::String("Bearer".to_string()),
        );
        if !refresh_tok.is_empty() {
            token_obj.insert(
                "refresh_token".to_string(),
                serde_json::Value::String(refresh_tok.to_string()),
            );
        }
        if exp_ts > 0 {
            token_obj.insert(
                "expiry".to_string(),
                serde_json::Value::String(epoch_millis_to_rfc3339(exp_ts * 1000)),
            );
        }

        let token_payload = serde_json::json!({
            "token": token_obj,
            "auth_method": "consumer"
        });
        let token_json_str = serde_json::to_string_pretty(&token_payload).unwrap_or_default();

        // Update Desktop Keyring and ~/.gemini/ only when NOT in test mode (no custom_config_dir)
        if self.custom_config_dir.is_none() {
            if let Ok(mut child) = Command::new("secret-tool")
                .args([
                    "store",
                    "--label=gemini",
                    "service",
                    "gemini",
                    "username",
                    "antigravity",
                ])
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .stderr(Stdio::piped())
                .spawn()
            {
                if let Some(mut stdin) = child.stdin.take() {
                    let _ = stdin.write_all(token_json_str.as_bytes());
                }
                let _ = child.wait();
            }

            // Update ~/.gemini/antigravity-cli/antigravity-oauth-token
            if let Some(cli_token_path) = Self::get_gemini_cli_token_file() {
                if let Some(parent) = cli_token_path.parent() {
                    let _ = fs::create_dir_all(parent);
                }
                let _ = fs::write(&cli_token_path, &token_json_str);
                if let Some(jetski_path) = Self::get_gemini_jetski_token_file() {
                    let _ = fs::write(&jetski_path, &token_json_str);
                }
            }
        }

        // Update .antigravity_last_active marker in accounts directory
        let _ = fs::write(dir.join(".antigravity_last_active"), &target_email);

        // Invalidate cache so next poll is forced to fetch fresh metrics for the new account
        if let Some(cache_path) = self.get_cache_file() {
            let _ = fs::remove_file(cache_path);
        }

        Ok(target_email)
    }

    /// Saves or re-authenticates a Google Gemini account from OAuth token and userinfo responses.
    /// Preserves the existing account ID if an account with this identity already exists (in-place re-auth).
    pub fn save_gemini_oauth_account(
        &self,
        token_response_json: &str,
        userinfo_json: &str,
    ) -> Result<serde_json::Value, String> {
        let dir = self
            .get_gemini_accounts_dir()
            .ok_or_else(|| "Cannot find gemini accounts directory".to_string())?;
        let _ = fs::create_dir_all(&dir);

        let mut token_val: serde_json::Value = serde_json::from_str(token_response_json)
            .map_err(|e| format!("Invalid token response JSON: {}", e))?;
        let userinfo_val: serde_json::Value = serde_json::from_str(userinfo_json)
            .map_err(|e| format!("Invalid userinfo response JSON: {}", e))?;

        let email = userinfo_val
            .get("email")
            .and_then(|e| e.as_str())
            .unwrap_or("")
            .trim()
            .to_string();
        let name = userinfo_val
            .get("name")
            .and_then(|n| n.as_str())
            .unwrap_or("")
            .trim()
            .to_string();

        if email.is_empty() {
            return Err("OAuth userinfo does not contain an email address".to_string());
        }

        let access_tok = token_val
            .get("access_token")
            .and_then(|t| t.as_str())
            .unwrap_or("")
            .to_string();
        let refresh_tok = token_val
            .get("refresh_token")
            .and_then(|t| t.as_str())
            .unwrap_or("")
            .to_string();
        let expires_in = token_val
            .get("expires_in")
            .and_then(|e| e.as_i64())
            .unwrap_or(3600);

        let now_sec = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .map(|d| d.as_secs() as i64)
            .unwrap_or(0);
        let expires_at = now_sec + expires_in;

        if let Some(obj) = token_val.as_object_mut() {
            obj.insert(
                "email".to_string(),
                serde_json::Value::String(email.clone()),
            );
            if !name.is_empty() {
                obj.insert("name".to_string(), serde_json::Value::String(name.clone()));
            }
            obj.insert(
                "expires_at".to_string(),
                serde_json::Value::Number(expires_at.into()),
            );
        }

        // Check if an existing account with this identity/email already exists
        let mut existing_file: Option<std::path::PathBuf> = None;
        let mut existing_id: Option<String> = None;
        let mut existing_label: Option<String> = None;

        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(c) = fs::read_to_string(&p) {
                        if let Ok(v) = serde_json::from_str::<serde_json::Value>(&c) {
                            if let Some(id_val) = v.get("identity").and_then(|i| i.as_str()) {
                                if id_val.eq_ignore_ascii_case(&email) {
                                    existing_file = Some(p.clone());
                                    existing_id =
                                        v.get("id").and_then(|i| i.as_str()).map(|s| s.to_string());
                                    existing_label = v
                                        .get("label")
                                        .and_then(|l| l.as_str())
                                        .map(|s| s.to_string());
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }

        let is_reauth = existing_file.is_some();
        let account_id = existing_id.unwrap_or_else(|| format!("gemini_{}", now_sec));

        let target_file = existing_file.unwrap_or_else(|| dir.join(format!("{}.json", account_id)));

        let final_label = if let Some(l) = existing_label {
            if !l.is_empty() {
                l
            } else if !name.is_empty() {
                name.clone()
            } else {
                email.clone()
            }
        } else if !name.is_empty() {
            name.clone()
        } else {
            email.clone()
        };

        // First set is_active: false on all other gemini accounts
        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p != target_file && p.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(c) = fs::read_to_string(&p) {
                        if let Ok(mut v) = serde_json::from_str::<serde_json::Value>(&c) {
                            if let Some(obj) = v.as_object_mut() {
                                obj.insert("is_active".to_string(), serde_json::Value::Bool(false));
                                if let Ok(s) = serde_json::to_string_pretty(&v) {
                                    let _ = fs::write(&p, s);
                                }
                            }
                        }
                    }
                }
            }
        }

        let now_ms = (now_sec * 1000) as i64;
        let iso_now = epoch_millis_to_rfc3339(now_ms);

        let account_obj = serde_json::json!({
            "id": account_id,
            "provider_id": "gemini",
            "label": final_label,
            "identity": email,
            "auth_type": "google_oauth",
            "credential": token_val.to_string(),
            "is_active": true,
            "created_at": iso_now,
            "last_used_at": iso_now
        });

        let json_pretty = serde_json::to_string_pretty(&account_obj)
            .map_err(|e| format!("Failed to serialize account JSON: {}", e))?;
        fs::write(&target_file, &json_pretty)
            .map_err(|e| format!("Failed to write account file: {}", e))?;

        // Update .antigravity_last_active
        let _ = fs::write(dir.join(".antigravity_last_active"), &email);

        // Update Desktop Keyring & Antigravity CLI tokens when not in test mode
        if self.custom_config_dir.is_none() {
            let _ = Command::new("secret-tool")
                .args([
                    "store",
                    "--label=gemini",
                    "service",
                    "gemini",
                    "username",
                    "antigravity",
                ])
                .stdin(Stdio::piped())
                .spawn()
                .and_then(|mut child| {
                    if let Some(mut stdin) = child.stdin.take() {
                        let _ = stdin.write_all(token_val.to_string().as_bytes());
                    }
                    child.wait()
                });

            if let Some(cli_token_path) = Self::get_gemini_cli_token_file() {
                if let Some(parent) = cli_token_path.parent() {
                    let _ = fs::create_dir_all(parent);
                }
                let token_payload = serde_json::json!({
                    "token": {
                        "access_token": access_tok,
                        "token_type": "Bearer",
                        "refresh_token": refresh_tok,
                        "expiry": "2030-01-01T00:00:00Z"
                    },
                    "auth_method": "consumer"
                });
                if let Ok(json_str) = serde_json::to_string_pretty(&token_payload) {
                    let _ = fs::write(&cli_token_path, &json_str);
                    if let Some(jetski_path) = Self::get_gemini_jetski_token_file() {
                        let _ = fs::write(&jetski_path, &json_str);
                    }
                }
            }
        }

        // Invalidate cache
        if let Some(cache_path) = self.get_cache_file() {
            let _ = fs::remove_file(cache_path);
        }

        Ok(serde_json::json!({
            "success": true,
            "provider": "gemini",
            "account_id": account_id,
            "identity": email,
            "label": final_label,
            "reauthenticated": is_reauth
        }))
    }

    pub fn remove_account(
        &self,
        provider_id: &str,
        target_id_or_email: &str,
    ) -> Result<String, String> {
        let dir = self
            .get_accounts_dir_for(provider_id)
            .ok_or_else(|| format!("Cannot find accounts directory for '{}'", provider_id))?;
        if !dir.exists() {
            return Err(format!(
                "Accounts directory for '{}' does not exist",
                provider_id
            ));
        }

        let mut target_file: Option<std::path::PathBuf> = None;
        let mut was_active = false;
        let mut target_identity = target_id_or_email.to_string();

        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(c) = fs::read_to_string(&p) {
                        if let Ok(v) = serde_json::from_str::<serde_json::Value>(&c) {
                            let id = v.get("id").and_then(|i| i.as_str()).unwrap_or("");
                            let identity = v.get("identity").and_then(|i| i.as_str()).unwrap_or("");
                            let is_target = id == target_id_or_email
                                || identity.eq_ignore_ascii_case(target_id_or_email);
                            if is_target {
                                target_file = Some(p.clone());
                                was_active = v
                                    .get("is_active")
                                    .and_then(|b| b.as_bool())
                                    .unwrap_or(false);
                                if !identity.is_empty() {
                                    target_identity = identity.to_string();
                                }
                                break;
                            }
                        }
                    }
                }
            }
        }

        let file_to_remove = target_file.ok_or_else(|| {
            format!(
                "Account '{}' not found for provider '{}'",
                target_id_or_email, provider_id
            )
        })?;

        fs::remove_file(&file_to_remove)
            .map_err(|e| format!("Failed to remove account file: {}", e))?;

        // If the removed account was active, auto-promote the next available account
        if was_active {
            let mut next_account: Option<(String, String, std::path::PathBuf)> = None;
            if let Ok(entries) = fs::read_dir(&dir) {
                for entry in entries.flatten() {
                    let p = entry.path();
                    if p.extension().and_then(|s| s.to_str()) == Some("json") {
                        if let Ok(c) = fs::read_to_string(&p) {
                            if let Ok(v) = serde_json::from_str::<serde_json::Value>(&c) {
                                let identity =
                                    v.get("identity").and_then(|i| i.as_str()).unwrap_or("");
                                let label = v.get("label").and_then(|l| l.as_str()).unwrap_or("");
                                let id = v.get("id").and_then(|i| i.as_str()).unwrap_or("");
                                let cred =
                                    v.get("credential").and_then(|cr| cr.as_str()).unwrap_or("");
                                let resolved = if !identity.is_empty() {
                                    identity
                                } else if !label.is_empty() {
                                    label
                                } else {
                                    id
                                };
                                if !resolved.is_empty() {
                                    next_account =
                                        Some((resolved.to_string(), cred.to_string(), p.clone()));
                                    break;
                                }
                            }
                        }
                    }
                }
            }

            if let Some((next_email, next_cred, next_path)) = next_account {
                if let Ok(c) = fs::read_to_string(&next_path) {
                    if let Ok(mut v) = serde_json::from_str::<serde_json::Value>(&c) {
                        if let Some(obj) = v.as_object_mut() {
                            obj.insert("is_active".to_string(), serde_json::Value::Bool(true));
                            if let Ok(s) = serde_json::to_string_pretty(&v) {
                                let _ = fs::write(&next_path, s);
                            }
                        }
                    }
                }
                if provider_id == "gemini" {
                    let _ = fs::write(dir.join(".antigravity_last_active"), &next_email);
                } else if !next_cred.is_empty() {
                    self.write_credential_fallback(provider_id, &next_cred);
                }
            } else if provider_id == "gemini" {
                let _ = fs::remove_file(dir.join(".antigravity_last_active"));
            }
        }

        // Invalidate cache
        if let Some(cache_path) = self.get_cache_file() {
            let _ = fs::remove_file(cache_path);
        }

        Ok(target_identity)
    }

    fn write_credential_fallback(&self, provider_id: &str, credential: &str) {
        if let Some(creds_path) = self.get_credentials_file() {
            if let Some(parent) = creds_path.parent() {
                ensure_private_dir(parent);
            }
            let mut creds_map: serde_json::Map<String, serde_json::Value> = if creds_path.exists() {
                fs::read_to_string(&creds_path)
                    .ok()
                    .and_then(|s| serde_json::from_str(&s).ok())
                    .unwrap_or_default()
            } else {
                serde_json::Map::new()
            };
            creds_map.insert(
                provider_id.to_string(),
                serde_json::Value::String(credential.to_string()),
            );
            if let Ok(updated) = serde_json::to_string_pretty(&creds_map) {
                let _ = write_private(&creds_path, &updated);
            }
        }
    }

    /// Switches the active account for any provider (`gemini` or API-key/session providers).
    pub fn switch_provider_account(
        &self,
        provider_id: &str,
        target_id_or_email: &str,
    ) -> Result<String, String> {
        if provider_id == "gemini" {
            return self.switch_gemini_account(target_id_or_email);
        }

        let dir = self
            .get_accounts_dir_for(provider_id)
            .ok_or_else(|| format!("Cannot find accounts directory for '{}'", provider_id))?;
        if !dir.exists() {
            return Err(format!(
                "Accounts directory for '{}' does not exist",
                provider_id
            ));
        }

        let mut matched_identity: Option<String> = None;
        let mut matched_credential: Option<String> = None;
        let mut matched_path: Option<PathBuf> = None;

        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(c) = fs::read_to_string(&p) {
                        if let Ok(v) = serde_json::from_str::<serde_json::Value>(&c) {
                            let id = v.get("id").and_then(|i| i.as_str()).unwrap_or("");
                            let identity = v.get("identity").and_then(|i| i.as_str()).unwrap_or("");
                            let label = v.get("label").and_then(|l| l.as_str()).unwrap_or("");
                            let cred = v.get("credential").and_then(|cr| cr.as_str()).unwrap_or("");
                            if id == target_id_or_email
                                || (!identity.is_empty()
                                    && identity.eq_ignore_ascii_case(target_id_or_email))
                                || (!label.is_empty()
                                    && label.eq_ignore_ascii_case(target_id_or_email))
                            {
                                let resolved = if !identity.trim().is_empty() {
                                    identity.trim().to_string()
                                } else if !label.trim().is_empty() {
                                    label.trim().to_string()
                                } else {
                                    id.to_string()
                                };
                                matched_identity = Some(resolved);
                                matched_credential = Some(cred.to_string());
                                matched_path = Some(p);
                                break;
                            }
                        }
                    }
                }
            }
        }

        let target_path = matched_path.ok_or_else(|| {
            format!(
                "Account '{}' not found for provider '{}'",
                target_id_or_email, provider_id
            )
        })?;
        let switched_identity = matched_identity.unwrap_or_else(|| target_id_or_email.to_string());

        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(c) = fs::read_to_string(&p) {
                        if let Ok(mut v) = serde_json::from_str::<serde_json::Value>(&c) {
                            let is_target = p == target_path;
                            if let Some(obj) = v.as_object_mut() {
                                obj.insert(
                                    "is_active".to_string(),
                                    serde_json::Value::Bool(is_target),
                                );
                                if let Ok(s) = serde_json::to_string_pretty(&v) {
                                    let _ = fs::write(&p, s);
                                }
                            }
                        }
                    }
                }
            }
        }

        if let Some(cred) = matched_credential {
            if !cred.is_empty() {
                self.write_credential_fallback(provider_id, &cred);
            }
        }

        if let Some(cache_path) = self.get_cache_file() {
            let _ = fs::remove_file(cache_path);
        }

        Ok(switched_identity)
    }

    /// Adds a configured account or API token for a provider.
    pub fn add_account(
        &self,
        provider_id: &str,
        credential: &str,
        label: Option<&str>,
        is_session: bool,
    ) -> Result<String, String> {
        let dir = self
            .get_accounts_dir_for(provider_id)
            .ok_or_else(|| format!("Cannot find accounts directory for '{}'", provider_id))?;
        ensure_private_dir(&dir);

        // Deactivate any previously active accounts for this provider
        if let Ok(entries) = fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let p = entry.path();
                if p.extension().and_then(|s| s.to_str()) == Some("json") {
                    if let Ok(c) = fs::read_to_string(&p) {
                        if let Ok(mut v) = serde_json::from_str::<serde_json::Value>(&c) {
                            if let Some(obj) = v.as_object_mut() {
                                obj.insert("is_active".to_string(), serde_json::Value::Bool(false));
                                if let Ok(s) = serde_json::to_string_pretty(&v) {
                                    let _ = fs::write(&p, s);
                                }
                            }
                        }
                    }
                }
            }
        }

        let now_ms = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .map(|d| d.as_millis() as i64)
            .unwrap_or(0);
        let iso_time = epoch_millis_to_rfc3339(now_ms);

        let account_id = format!("{}_{}", provider_id, now_ms);
        let final_label = label
            .filter(|s| !s.trim().is_empty())
            .unwrap_or(provider_id);
        let auth_type = if is_session {
            "cookie_session"
        } else {
            "token"
        };

        let acc_obj = serde_json::json!({
            "id": account_id,
            "provider_id": provider_id,
            "label": final_label,
            "identity": final_label,
            "auth_type": auth_type,
            "credential": credential,
            "is_active": true,
            "created_at": iso_time,
            "last_used_at": iso_time
        });

        let target_file = dir.join(format!("{}.json", account_id));
        let pretty = serde_json::to_string_pretty(&acc_obj)
            .map_err(|e| format!("Failed to serialize account JSON: {}", e))?;
        write_private(&target_file, &pretty)
            .map_err(|e| format!("Failed to write account file: {}", e))?;

        // Update credentials.json fallback
        self.write_credential_fallback(provider_id, credential);

        // Invalidate cache
        if let Some(cache_path) = self.get_cache_file() {
            let _ = fs::remove_file(cache_path);
        }

        Ok(account_id)
    }

    /// Lists accounts for a provider, or across all configured providers.
    pub fn list_accounts(&self, provider_id: Option<&str>) -> Result<serde_json::Value, String> {
        let active_email = self.get_active_gemini_email();
        let mut results = Vec::new();

        let providers = match provider_id {
            Some(p) => vec![p.to_string()],
            None => {
                let mut list = vec![
                    "gemini".to_string(),
                    "minimax-cn".to_string(),
                    "opencode-go".to_string(),
                    "xiaomi-mimo-cn".to_string(),
                ];
                if let Some(cfg) = self.get_config_dir() {
                    let acc_root = cfg.join("accounts");
                    if let Ok(entries) = fs::read_dir(acc_root) {
                        for e in entries.flatten() {
                            if e.path().is_dir() {
                                if let Some(n) = e.file_name().to_str() {
                                    if !list.contains(&n.to_string()) {
                                        list.push(n.to_string());
                                    }
                                }
                            }
                        }
                    }
                }
                list
            }
        };

        for prov in providers {
            let accs = if prov == "gemini" {
                self.load_configured_gemini_accounts(active_email.as_deref())
            } else {
                self.load_provider_accounts(&prov)
            };
            for a in accs {
                results.push(serde_json::json!({
                    "id": a.id,
                    "provider_id": prov,
                    "label": a.label,
                    "identity": a.identity,
                    "is_active": a.is_active,
                    "plan_type": a.plan_type
                }));
            }
        }

        Ok(serde_json::Value::Array(results))
    }

    /// Resolves an API key or bearer token for a provider.
    /// Checks environment variables -> accounts/<provider>/*.json (preferring is_active) -> credentials.json -> tool config scanners.
    pub fn get_provider_api_key(
        &self,
        provider_id: &str,
        env_var: &str,
        alt_keys: &[&str],
    ) -> Option<String> {
        // 1. Direct explicit environment variable lookup
        if !env_var.is_empty() {
            if let Ok(val) = std::env::var(env_var) {
                if !val.trim().is_empty() {
                    return Some(val.trim().to_string());
                }
            }
        }

        // 2. Check accounts/<provider_id>/*.json (preferring is_active == true)
        if let Some(acc_dir) = self.get_accounts_dir_for(provider_id) {
            if let Ok(entries) = fs::read_dir(acc_dir) {
                let mut fallback_cred: Option<String> = None;
                for entry in entries.flatten() {
                    let path = entry.path();
                    if path.extension().and_then(|s| s.to_str()) == Some("json") {
                        if let Ok(c) = fs::read_to_string(&path) {
                            if let Ok(v) = serde_json::from_str::<serde_json::Value>(&c) {
                                if let Some(k) = v.get("credential").and_then(|k| k.as_str()) {
                                    let trimmed = k.trim();
                                    if !trimmed.is_empty() {
                                        let is_act = v
                                            .get("is_active")
                                            .and_then(|b| b.as_bool())
                                            .unwrap_or(false);
                                        if is_act {
                                            return Some(trimmed.to_string());
                                        }
                                        if fallback_cred.is_none() {
                                            fallback_cred = Some(trimmed.to_string());
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if let Some(cred) = fallback_cred {
                    return Some(cred);
                }
            }
        }

        // 3. Check credentials.json in astral-plasma config dir
        if let Some(cred_file) = self.get_credentials_file() {
            if let Ok(content) = fs::read_to_string(&cred_file) {
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(&content) {
                    for key in alt_keys {
                        if let Some(k) = v.get(*key).and_then(|k| k.as_str()) {
                            if !k.trim().is_empty() {
                                return Some(k.trim().to_string());
                            }
                        }
                    }
                }
            }
        }

        // 4. Candidate environment variables
        for alt in alt_keys {
            let alt_upper = alt.to_uppercase().replace('-', "_");
            let candidates = [
                format!("{}_API_KEY", alt_upper),
                format!("{}_KEY", alt_upper),
                format!("TOKEN_{}", alt_upper),
            ];
            for cand in &candidates {
                if let Ok(val) = std::env::var(cand) {
                    if !val.trim().is_empty() {
                        return Some(val.trim().to_string());
                    }
                }
            }
        }

        // 5. Deterministic AI agent tool config scanners (Pi, OMP, OpenCode, Antigravity)
        let aggregator = ToolConfigAggregator::new();
        if let Some(discovered) = aggregator.find_credential_for(provider_id, alt_keys) {
            if !discovered.credential.trim().is_empty() {
                return Some(discovered.credential);
            }
        }

        None
    }

    /// Queries live OpenCode Go usage
    /// Builds an empty provider entry that explains why it has no quota windows.
    ///
    /// A provider that fails to authenticate must still be reported. Returning
    /// `None` instead hid it behind a blank panel with nothing to act on.
    fn provider_failure_quota(provider_id: &str, message: &str) -> AiProviderQuota {
        AiProviderQuota {
            provider_id: provider_id.to_string(),
            display_name: provider_display_name(provider_id).to_string(),
            icon: provider_icon(provider_id).to_string(),
            plan_type: None,
            account_email: None,
            account_name: None,
            is_available: false,
            windows: Vec::new(),
            accounts: Vec::new(),
            error_message: Some(message.to_string()),
            cache_stats: None,
        }
    }

    fn query_opencode_usage(&self) -> Option<AiProviderQuota> {
        let key = self.get_provider_api_key(
            "opencode-go",
            "TOKEN_OPENCODE_GO",
            &["opencode-go", "opencode"],
        )?;
        // OpenCode stores a browser cookie session (`provider=<jwt>`), not a bearer token.
        let is_cookie = key.contains('=') && !key.contains(' ');
        let mut cmd = Command::new("curl");
        cmd.args(["-s", "-m", "5"]);
        if is_cookie {
            cmd.args(["-H", &format!("Cookie: {}", key)]);
        } else {
            cmd.args(["-H", &format!("Authorization: Bearer {}", key)]);
        }
        cmd.arg("https://opencode.ai/zen/go/v1/usage");
        let output = cmd.output().ok()?;

        if output.status.success() {
            let body = String::from_utf8_lossy(&output.stdout);
            if let Ok(mut quota) = parse_opencode_usage(&body) {
                quota.accounts = self.load_provider_accounts("opencode-go");
                return Some(quota);
            }
            if let Some(message) = provider_failure_message(&body) {
                return Some(Self::provider_failure_quota("opencode-go", &message));
            }
        }
        None
    }

    /// Queries live MiniMax coding plan remains
    fn query_minimax_quota(&self) -> Option<AiProviderQuota> {
        let key =
            self.get_provider_api_key("minimax-cn", "TOKEN_MINIMAX", &["minimax-cn", "minimax"])?;
        let is_cookie = key.contains(';') || key.contains('=') || key.starts_with("_c_");

        let mut cmd = Command::new("curl");
        cmd.args(["-s", "-m", "5"]);
        if is_cookie {
            cmd.args([
                "-H",
                &format!("Cookie: {}", key),
                "-H",
                "User-Agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36",
                "-H",
                "Referer: https://platform.minimaxi.com/",
                "-H",
                "Origin: https://platform.minimaxi.com",
            ]);
        } else {
            cmd.args(["-H", &format!("Authorization: Bearer {}", key)]);
        }
        cmd.arg("https://api.minimaxi.com/v1/api/openplatform/coding_plan/remains");

        let output = cmd.output().ok()?;

        let accounts = self.load_provider_accounts("minimax-cn");
        let acc_name = accounts.first().map(|a| {
            if !a.label.is_empty() {
                a.label.clone()
            } else {
                a.identity.clone()
            }
        });

        let mut failure_message: Option<String> = None;
        if output.status.success() {
            let body = String::from_utf8_lossy(&output.stdout);
            // The lenient coding-plan parser happily accepts an error envelope as an
            // empty quota, which is how a rejected cookie used to render as a blank
            // provider. The failure envelope wins.
            match provider_failure_message(&body) {
                Some(message) => failure_message = Some(message),
                None => {
                    if let Ok(mut quota) = parse_minimax_usage(&body) {
                        quota.accounts = accounts;
                        if quota.account_name.is_none() {
                            quota.account_name = acc_name;
                        }
                        return Some(quota);
                    }
                }
            }
        }

        // If coding_plan/remains returned 2062 or no plan, try usage_summary for cookie session
        if is_cookie {
            if let Ok(sum_out) = Command::new("curl")
                .args([
                    "-s",
                    "-m",
                    "5",
                    "-H",
                    &format!("Cookie: {}", key),
                    "-H",
                    "User-Agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36",
                    "-H",
                    "Referer: https://platform.minimaxi.com/",
                    "-H",
                    "Origin: https://platform.minimaxi.com",
                    "https://www.minimaxi.com/backend/account/token_plan/usage_summary",
                ])
                .output()
            {
                if sum_out.status.success() {
                    let sum_body = String::from_utf8_lossy(&sum_out.stdout);
                    if failure_message.is_none() {
                        failure_message = provider_failure_message(&sum_body);
                    }
                    if let Ok(sum_v) = serde_json::from_str::<serde_json::Value>(&sum_body) {
                        if let Some(tokens) =
                            sum_v.get("total_token_consumed").and_then(|t| t.as_str())
                        {
                            return Some(AiProviderQuota {
                                provider_id: "minimax-cn".to_string(),
                                display_name: "MiniMax".to_string(),
                                icon: "bolt".to_string(),
                                plan_type: Some("Pay-as-you-go".to_string()),
                                account_email: None,
                                account_name: acc_name,
                                is_available: true,
                                windows: vec![QuotaWindow {
                                    label: "consumed".to_string(),
                                    used_percent: 0.0,
                                    remaining_percent: 100.0,
                                    reset_at: Some(format!("Total: {} tokens", tokens)),
                                }],
                                accounts,
                                error_message: None,
                                cache_stats: None,
                            });
                        }
                    }
                }
            }
        }

        // Still report the provider so the panel can explain why it is empty.
        if let Some(message) = failure_message {
            return Some(Self::provider_failure_quota("minimax-cn", &message));
        }

        // Strictly return None if provider is not authenticated or has no valid coding plan/usage
        None
    }

    /// Queries live Xiaomi MiMo coding plan remains
    fn query_xiaomi_quota(&self) -> Option<AiProviderQuota> {
        let key = self.get_provider_api_key(
            "xiaomi-mimo-cn",
            "TOKEN_XIAOMI_MIMO",
            &["xiaomi-mimo-cn", "xiaomi-mimo", "xiaomi"],
        )?;
        let output = Command::new("curl")
            .args([
                "-s",
                "-m",
                "5",
                "-H",
                &format!("Authorization: Bearer {}", key),
                "https://token-plan-cn.xiaomimimo.com/v1/api/openplatform/coding_plan/remains",
            ])
            .output()
            .ok()?;

        if output.status.success() {
            let body = String::from_utf8_lossy(&output.stdout);
            if let Ok(mut quota) = parse_xiaomi_usage(&body) {
                quota.accounts = self.load_provider_accounts("xiaomi-mimo-cn");
                return Some(quota);
            }
        }
        None
    }

    /// Queries Gemini quota through the official Antigravity CLI.
    ///
    /// This is the only Gemini quota read path. The shell does not call Google's
    /// internal Cloud Code endpoints and does not impersonate the Antigravity client:
    /// `agy` owns authentication, token refresh, and the backend request.
    ///
    /// A background poll must never take over the desktop. The child runs with the
    /// browser and display disabled, and the outer timeout sits above the CLI's own
    /// silent-auth budget, so a revoked credential fails instead of opening OAuth.
    fn query_agy_quota(&self, active_email: Option<String>) -> Result<AiProviderQuota, String> {
        if !self.agy_credential_available() {
            return Err(
                "Antigravity CLI is not signed in — run `agy` once and use /usage".to_string(),
            );
        }

        let timeout_secs = AGY_PROBE_TIMEOUT_SECS.to_string();
        let output = Command::new("timeout")
            .args([
                timeout_secs.as_str(),
                "agy",
                "--output-format",
                "json",
                "-p=/quota",
            ])
            .env("BROWSER", "/bin/false")
            .env_remove("DISPLAY")
            .env_remove("WAYLAND_DISPLAY")
            .output()
            .map_err(|e| format!("Antigravity CLI could not be started: {}", e))?;

        if !output.status.success() {
            let reason = match output.status.code() {
                Some(124) => "Antigravity CLI timed out while reading quota",
                Some(127) => "Antigravity CLI (agy) is not installed",
                _ => "Antigravity CLI did not return quota",
            };
            return Err(format!("{} — open Antigravity and run /usage", reason));
        }

        let body = String::from_utf8_lossy(&output.stdout);
        let mut quota = parse_agy_quota(&body, active_email.clone())?;
        quota.accounts = self.load_configured_gemini_accounts(active_email.as_deref());

        // The CLI runs as the active account. Copy the group meters onto that
        // account so the account row and the provider card agree; inactive accounts
        // stay empty until the user actually switches to them.
        for account in &mut quota.accounts {
            if account.is_active {
                account.five_hour_remaining_percent = quota
                    .windows
                    .iter()
                    .find(|w| w.label == "5h")
                    .map(|w| w.remaining_percent);
                account.weekly_remaining_percent = quota
                    .windows
                    .iter()
                    .find(|w| w.label == "weekly")
                    .map(|w| w.remaining_percent);
                account.windows = quota.windows.clone();
            }
        }

        Ok(quota)
    }

    /// Whether the official CLI has a credential it can use without asking the user.
    ///
    /// The keyring is what `agy` authenticates against; the token files are the
    /// fallback. A refresh token is enough because `agy` owns the refresh, but the
    /// probe disables the browser so a revoked token cannot open an OAuth window.
    fn agy_credential_available(&self) -> bool {
        // Tests must never reach the live keyring or the user's home token files.
        if self.custom_config_dir.is_some() {
            return false;
        }

        let now_secs = SystemTime::now()
            .duration_since(SystemTime::UNIX_EPOCH)
            .map(|d| d.as_secs() as i64)
            .unwrap_or(0);

        if let Ok(output) = Command::new("secret-tool")
            .args(["lookup", "service", "gemini", "username", "antigravity"])
            .output()
        {
            if output.status.success() && !output.stdout.is_empty() {
                if let Ok(payload) = serde_json::from_slice::<serde_json::Value>(&output.stdout) {
                    if agy_credential_can_probe_value(&payload, now_secs) {
                        return true;
                    }
                }
            }
        }

        for path in [
            Self::get_gemini_cli_token_file(),
            Self::get_gemini_jetski_token_file(),
        ]
        .into_iter()
        .flatten()
        {
            if let Ok(content) = fs::read_to_string(path) {
                if let Ok(payload) = serde_json::from_str::<serde_json::Value>(&content) {
                    if agy_credential_can_probe_value(&payload, now_secs) {
                        return true;
                    }
                }
            }
        }

        false
    }

    fn query_gemini_quota(&self, active_email: Option<String>) -> Result<AiProviderQuota, String> {
        self.query_agy_quota(active_email)
    }

    /// Aggregated snapshot fetcher:
    /// 1. Resolves active Gemini identity from Desktop Keyring SSOT.
    /// 2. If fresh cache exists (< 5 min) and matches active identity, returns it.
    /// 3. Reads Gemini through the official `agy` CLI; other providers use their
    ///    documented endpoints.
    /// 4. Writes snapshot to ~/.cache/astral-plasma/ai_quotas.json.
    pub fn get_snapshot(
        &self,
        warning_thr: f64,
        critical_thr: f64,
        force_refresh: bool,
    ) -> AiQuotaSnapshot {
        self.ensure_storage_migrated();
        let active_gemini_email = self.get_active_gemini_email();
        // Keep the shell's account switcher in step with an account added or
        // re-authenticated in the official CLI. Local credentials only.
        self.sync_active_gemini_account(active_gemini_email.as_deref());

        // 1. Try reading astral-plasma's own cache if not forcing refresh
        if !force_refresh {
            if let Some(cache_path) = self.get_cache_file() {
                if cache_path.exists() {
                    let is_fresh = fs::metadata(&cache_path)
                        .and_then(|m| m.modified())
                        .map(|mtime| {
                            SystemTime::now()
                                .duration_since(mtime)
                                .unwrap_or(Duration::from_secs(9999))
                                < Duration::from_secs(300)
                        })
                        .unwrap_or(false);

                    if is_fresh {
                        if let Ok(content) = fs::read_to_string(&cache_path) {
                            if let Ok(mut snap) = serde_json::from_str::<AiQuotaSnapshot>(&content)
                            {
                                let cache_gemini_matches =
                                    match (&active_gemini_email, &snap.active_gemini_email) {
                                        (Some(a), Some(b)) => a.eq_ignore_ascii_case(b),
                                        (None, None) => true,
                                        _ => false,
                                    };

                                if cache_gemini_matches {
                                    let mut legacy_gemini_cache = false;
                                    for p in &mut snap.providers {
                                        if p.provider_id == "gemini" {
                                            if p.accounts.is_empty() {
                                                p.accounts = self.load_configured_gemini_accounts(
                                                    active_gemini_email.as_deref(),
                                                );
                                            }
                                            // Caches written before the official-CLI switch
                                            // carry a guessed plan, monthly windows, and
                                            // per-account quotas fetched by the removed
                                            // direct API. Rebuild instead of showing them.
                                            legacy_gemini_cache |= p.plan_type.is_some()
                                                || p.windows.iter().any(|w| w.label == "monthly")
                                                || p.accounts.iter().any(|a| {
                                                    !a.is_active
                                                        && (!a.windows.is_empty()
                                                            || a.five_hour_remaining_percent
                                                                .is_some()
                                                            || a.weekly_remaining_percent.is_some())
                                                });
                                            p.plan_type = None;
                                            p.windows
                                                .retain(|w| w.label == "5h" || w.label == "weekly");
                                            for acc in &mut p.accounts {
                                                acc.plan_type = None;
                                                acc.monthly_remaining_percent = None;
                                                acc.windows.retain(|w| {
                                                    w.label == "5h" || w.label == "weekly"
                                                });
                                                if !acc.is_active {
                                                    acc.windows.clear();
                                                    acc.five_hour_remaining_percent = None;
                                                    acc.weekly_remaining_percent = None;
                                                }
                                            }
                                        } else {
                                            let fresh_accs =
                                                self.load_provider_accounts(&p.provider_id);
                                            if !fresh_accs.is_empty() || !p.accounts.is_empty() {
                                                p.accounts = fresh_accs;
                                            }
                                        }
                                    }
                                    if !legacy_gemini_cache {
                                        if snap.global_cache_stats.is_none() {
                                            let (global_stats, per_prov) =
                                                TokenCacheAnalytics::calculate_stats();
                                            for p in &mut snap.providers {
                                                if let Some(cs) = per_prov.get(&p.provider_id) {
                                                    p.cache_stats = Some(cs.clone());
                                                }
                                            }
                                            snap.global_cache_stats = Some(global_stats);
                                        }
                                        snap.compute_metrics(warning_thr, critical_thr);
                                        return snap;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // 2. Autonomous querying: fetch all providers directly
        let mut providers = Vec::new();

        match self.query_gemini_quota(active_gemini_email.clone()) {
            Ok(gemini) => providers.push(gemini),
            Err(message) => {
                let gemini_accs =
                    self.load_configured_gemini_accounts(active_gemini_email.as_deref());
                if !gemini_accs.is_empty() || active_gemini_email.is_some() {
                    providers.push(AiProviderQuota {
                        provider_id: "gemini".to_string(),
                        display_name: "Google Gemini (Antigravity)".to_string(),
                        icon: "spark".to_string(),
                        plan_type: None,
                        account_email: active_gemini_email.clone(),
                        account_name: active_gemini_email.clone(),
                        is_available: false,
                        windows: Vec::new(),
                        accounts: gemini_accs,
                        error_message: Some(message),
                        cache_stats: None,
                    });
                }
            }
        }

        if let Some(opencode) = self.query_opencode_usage() {
            providers.push(opencode);
        }

        if let Some(minimax) = self.query_minimax_quota() {
            providers.push(minimax);
        }

        if let Some(xiaomi) = self.query_xiaomi_quota() {
            providers.push(xiaomi);
        }

        // Preserve previously cached non-Gemini providers only during soft background refresh
        // and only if the provider's credentials are still detected
        if !force_refresh {
            if let Some(cache_path) = self.get_cache_file() {
                if let Ok(content) = fs::read_to_string(&cache_path) {
                    if let Ok(prev_snap) = serde_json::from_str::<AiQuotaSnapshot>(&content) {
                        for mut prev_p in prev_snap.providers {
                            if prev_p.provider_id != "gemini"
                                && !providers
                                    .iter()
                                    .any(|p| p.provider_id == prev_p.provider_id)
                                && self
                                    .get_provider_api_key(
                                        &prev_p.provider_id,
                                        "",
                                        &[&prev_p.provider_id],
                                    )
                                    .is_some()
                            {
                                prev_p.accounts = self.load_provider_accounts(&prev_p.provider_id);
                                providers.push(prev_p);
                            }
                        }
                    }
                }
            }
        }

        // Surface any user-configured provider accounts from ~/.config/astral-plasma/accounts/<provider>/
        // that were not already added by live quota queries above.
        if let Some(cfg) = self.get_config_dir() {
            let acc_root = cfg.join("accounts");
            if let Ok(entries) = fs::read_dir(acc_root) {
                let mut extra_dirs: Vec<String> = entries
                    .flatten()
                    .filter(|e| e.path().is_dir())
                    .filter_map(|e| e.file_name().into_string().ok())
                    .collect();
                extra_dirs.sort();
                for prov_id in extra_dirs {
                    if prov_id == "gemini" || providers.iter().any(|p| p.provider_id == prov_id) {
                        continue;
                    }
                    let accs = self.load_provider_accounts(&prov_id);
                    if accs.is_empty() {
                        continue;
                    }
                    let active_acc = accs.iter().find(|a| a.is_active).or_else(|| accs.first());
                    let acc_identity = active_acc.map(|a| a.identity.clone());
                    let (display_name, icon, default_plan) = match prov_id.as_str() {
                        "opencode-go" => ("OpenCode Go", "terminal", "Go Plan"),
                        "minimax-cn" | "minimax" => ("MiniMax", "bolt", "Pay-as-you-go"),
                        "xiaomi-mimo-cn" | "xiaomi-mimo" => {
                            ("Xiaomi MiMo", "smartphone", "Coding Plan")
                        }
                        "deepseek" => ("DeepSeek", "psychology", "API Key"),
                        "claude" | "anthropic" => ("Anthropic Claude", "auto_awesome", "API Key"),
                        "openai" => ("OpenAI", "auto_awesome", "API Key"),
                        _ => (prov_id.as_str(), "auto_awesome", "Configured"),
                    };
                    providers.push(AiProviderQuota {
                        provider_id: prov_id.clone(),
                        display_name: display_name.to_string(),
                        icon: icon.to_string(),
                        plan_type: Some(default_plan.to_string()),
                        account_email: acc_identity.clone(),
                        account_name: acc_identity,
                        is_available: true,
                        windows: Vec::new(),
                        accounts: accs,
                        error_message: None,
                        cache_stats: None,
                    });
                }
            }
        }

        let (global_cache_stats, per_provider_cache) = TokenCacheAnalytics::calculate_stats();
        for p in &mut providers {
            if let Some(cs) = per_provider_cache.get(&p.provider_id) {
                p.cache_stats = Some(cs.clone());
            }
        }

        let now_rfc3339 = chrono_lite_rfc3339();

        let mut snapshot = AiQuotaSnapshot {
            providers,
            highest_used_percent: 0.0,
            lowest_remaining_percent: 100.0,
            warning_level: "normal".to_string(),
            fetched_at: now_rfc3339,
            active_gemini_email,
            global_cache_stats: Some(global_cache_stats),
        };

        snapshot.compute_metrics(warning_thr, critical_thr);

        // Save to astral-plasma's own cache file
        if let Some(cache_path) = self.get_cache_file() {
            if let Some(parent) = cache_path.parent() {
                let _ = fs::create_dir_all(parent);
            }
            if let Ok(json_str) = serde_json::to_string_pretty(&snapshot) {
                let _ = fs::write(cache_path, json_str);
            }
        }

        snapshot
    }
}

impl crate::domain::ports::AiQuotaPort for AiQuotaAdapter {
    fn get_snapshot(
        &self,
        warning_thr: f64,
        critical_thr: f64,
        force_refresh: bool,
    ) -> AiQuotaSnapshot {
        self.get_snapshot(warning_thr, critical_thr, force_refresh)
    }

    fn switch_gemini_account(&self, target_id_or_email: &str) -> Result<String, String> {
        self.switch_gemini_account(target_id_or_email)
    }

    fn switch_provider_account(
        &self,
        provider_id: &str,
        target_id_or_email: &str,
    ) -> Result<String, String> {
        self.switch_provider_account(provider_id, target_id_or_email)
    }

    fn remove_account(
        &self,
        provider_id: &str,
        target_id_or_email: &str,
    ) -> Result<String, String> {
        self.remove_account(provider_id, target_id_or_email)
    }

    fn add_account(
        &self,
        provider_id: &str,
        credential: &str,
        label: Option<&str>,
        is_session: bool,
    ) -> Result<String, String> {
        self.add_account(provider_id, credential, label, is_session)
    }

    fn list_accounts(&self, provider_id: Option<&str>) -> Result<serde_json::Value, String> {
        self.list_accounts(provider_id)
    }
}

fn chrono_lite_rfc3339() -> String {
    use std::time::UNIX_EPOCH;
    let dur = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    format!("{}.{:03}Z", dur.as_secs(), dur.subsec_millis())
}
