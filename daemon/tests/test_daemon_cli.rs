use serde_json::Value;
use std::process::Command;

fn get_bin_path() -> String {
    if let Ok(exe) = std::env::var("CARGO_BIN_EXE_astral-plasma") {
        return exe;
    }
    let manifest_dir = env!("CARGO_MANIFEST_DIR");
    let target_debug = format!("{}/target/debug/astral-plasma", manifest_dir);
    if std::path::Path::new(&target_debug).exists() {
        return target_debug;
    }
    format!("{}/../bin/astral-plasma", manifest_dir)
}

#[test]
fn test_daemon_metrics_output() {
    let bin = get_bin_path();
    let out = Command::new(&bin)
        .arg("metrics")
        .output()
        .expect("Failed to run daemon metrics");
    assert!(out.status.success(), "Metrics command must exit 0");

    let stdout_str = String::from_utf8_lossy(&out.stdout);
    let val: Value = serde_json::from_str(stdout_str.trim()).expect("Metrics must be valid JSON");
    assert!(val.get("uptime").is_some(), "Must have uptime field");
    assert!(val.get("ram").is_some(), "Must have ram field");

    let uptime = val["uptime"].as_str().unwrap();
    assert!(uptime.starts_with("up "), "Uptime must start with 'up '");

    let ram = val["ram"].as_f64().unwrap();
    assert!(
        ram >= 0.0 && ram <= 1.0,
        "RAM fraction must be between 0.0 and 1.0"
    );
}

#[test]
fn test_daemon_workspaces_output() {
    let bin = get_bin_path();
    let out = Command::new(&bin)
        .args(["workspaces", "query"])
        .output()
        .expect("Failed to run workspaces query");
    assert!(out.status.success());

    let val: Value = serde_json::from_str(String::from_utf8_lossy(&out.stdout).trim())
        .expect("Workspaces must be valid JSON");
    assert!(val.get("count").is_some());
    assert!(val.get("current").is_some());
    assert!(val.get("items").is_some());
    assert!(val["items"].is_array());
}

#[test]
fn test_daemon_preview_usage() {
    let bin = get_bin_path();
    let out = Command::new(&bin)
        .arg("preview")
        .output()
        .expect("Failed to run daemon preview");
    let stderr_str = String::from_utf8_lossy(&out.stderr);
    assert!(stderr_str.contains("Usage:"));
}

#[test]
fn test_daemon_config_write() {
    let bin = get_bin_path();
    let test_dir = std::env::temp_dir().join("astral_plasma_test_config");
    let test_file = test_dir.join("test_settings.json");
    let content = r#"{"test_key":"test_val"}"#;

    let out = Command::new(&bin)
        .args(["config", "write", test_file.to_str().unwrap(), content])
        .output()
        .expect("Failed to run daemon config write");
    assert!(out.status.success());

    let read_back = std::fs::read_to_string(&test_file).expect("File must be readable");
    assert_eq!(read_back, content);

    let _ = std::fs::remove_dir_all(&test_dir);
}

#[test]
fn test_daemon_desktop_cli() {
    let bin = get_bin_path();
    let out = Command::new(&bin)
        .args(["desktop", "unknown"])
        .output()
        .expect("Failed to run desktop command");
    let stderr_str = String::from_utf8_lossy(&out.stderr);
    assert!(
        stderr_str.contains("Usage: astral-plasma desktop <status|install|remove>")
            || stderr_str.contains("Usage: astral-plasma desktop <install|cleanup>")
    );
}

#[test]
fn test_daemon_omarchy_cli() {
    let bin = get_bin_path();
    let temp_home = tempfile::tempdir().unwrap();

    // 1. Initial status: not installed
    let out = Command::new(&bin)
        .env("HOME", temp_home.path())
        .args(["omarchy", "status"])
        .output()
        .expect("omarchy status");
    assert!(out.status.success());
    let val: Value = serde_json::from_str(String::from_utf8_lossy(&out.stdout).trim()).unwrap();
    assert_eq!(val["installed"], false);

    // 2. Install
    let out = Command::new(&bin)
        .env("HOME", temp_home.path())
        .args(["omarchy", "install"])
        .output()
        .expect("omarchy install");
    assert!(out.status.success());

    // 3. Status: installed
    let out = Command::new(&bin)
        .env("HOME", temp_home.path())
        .args(["omarchy", "status"])
        .output()
        .expect("omarchy status");
    assert!(out.status.success());
    let val: Value = serde_json::from_str(String::from_utf8_lossy(&out.stdout).trim()).unwrap();
    assert_eq!(val["installed"], true);
    assert_eq!(val["pluginId"], "org.astralplasma.omarchy");

    // 4. Remove
    let out = Command::new(&bin)
        .env("HOME", temp_home.path())
        .args(["omarchy", "remove"])
        .output()
        .expect("omarchy remove");
    assert!(out.status.success());

    // 5. Status: not installed
    let out = Command::new(&bin)
        .env("HOME", temp_home.path())
        .args(["omarchy", "status"])
        .output()
        .expect("omarchy status");
    assert!(out.status.success());
    let val: Value = serde_json::from_str(String::from_utf8_lossy(&out.stdout).trim()).unwrap();
    assert_eq!(val["installed"], false);
}
