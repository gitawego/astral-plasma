//! Event-driven power/battery stream for the shell.
//!
//! `PowerService.qml` used to run `powerprofilesctl get` (a Python process,
//! ~75 ms CPU) and `upower -i` every 10 seconds forever. This watcher connects
//! to the *system* D-Bus once, subscribes to PowerProfiles + UPower property
//! changes, and pushes compact JSON only when something changes. It falls back
//! to sysfs reads (in-process, no subprocess) if those services are absent.

use crate::domain::ports::DynResult;
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Write;
use std::time::Duration;
use zbus::Connection;

const PP_DEST: &str = "net.hadess.PowerProfiles";
const PP_PATH: &str = "/net/hadess/PowerProfiles";
const PP_IFACE: &str = "net.hadess.PowerProfiles";

const UP_DEST: &str = "org.freedesktop.UPower";
const UP_DISPLAY_PATH: &str = "/org/freedesktop/UPower/devices/DisplayDevice";
const UP_IFACE: &str = "org.freedesktop.UPower.Device";

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PowerWatchPayload {
    pub profile: Option<String>,
    pub has_power_profiles: bool,
    pub battery_percentage: u32,
    pub has_battery: bool,
    pub is_charging: bool,
    pub battery_string: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BatteryView {
    pub percentage: u32,
    pub is_charging: bool,
    pub state: String,
}

pub fn battery_state_name(state: u32) -> &'static str {
    match state {
        1 => "charging",
        2 => "discharging",
        3 => "empty",
        4 => "fully-charged",
        5 => "pending-charge",
        6 => "pending-discharge",
        _ => "unknown",
    }
}

pub fn is_charging_state(state: u32) -> bool {
    // QML's previous contract: `charging` or `fully-charged` keeps the dock's
    // charging/battery-full icon path truthful.
    state == 1 || state == 4
}

pub fn parse_acpi_profile(raw: &str) -> Option<&'static str> {
    match raw.trim() {
        "performance" => Some("performance"),
        "balanced" => Some("balanced"),
        "low-power" | "power-saver" => Some("power-saver"),
        _ => None,
    }
}

/// Parse the sysfs battery uevent as a no-D-Bus fallback.
pub fn battery_from_uevent(uevent: &str) -> Option<BatteryView> {
    if uevent.trim().is_empty() {
        return None;
    }
    let mut present = true;
    let mut saw_present = false;
    let mut capacity: Option<u32> = None;
    let mut status = String::new();
    for line in uevent.lines() {
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        let value = value.trim();
        match key.trim() {
            "POWER_SUPPLY_PRESENT" => {
                saw_present = true;
                present = value == "1";
            }
            "POWER_SUPPLY_CAPACITY" => capacity = value.parse::<u32>().ok(),
            "POWER_SUPPLY_STATUS" => status = value.to_ascii_lowercase(),
            _ => {}
        }
    }
    if saw_present && !present {
        return None;
    }
    let state = match status.as_str() {
        "charging" => "charging",
        "discharging" => "discharging",
        "full" | "fully-charged" => "fully-charged",
        "not charging" => "pending-charge",
        other if !other.is_empty() => other,
        _ => "unknown",
    }
    .to_string();
    let percentage = capacity?;
    Some(BatteryView {
        percentage,
        is_charging: state == "charging" || state == "fully-charged",
        state,
    })
}

pub fn power_payload(
    profile: Option<&str>,
    has_power_profiles: bool,
    battery: Option<&BatteryView>,
) -> serde_json::Value {
    let payload = PowerWatchPayload {
        profile: profile.map(str::to_string),
        has_power_profiles,
        battery_percentage: battery.map(|b| b.percentage).unwrap_or(0),
        has_battery: battery.is_some(),
        is_charging: battery.map(|b| b.is_charging).unwrap_or(false),
        battery_string: battery
            .map(|b| format!("Battery: {}% ({})", b.percentage, b.state))
            .unwrap_or_else(|| "No battery detected".to_string()),
    };
    serde_json::to_value(payload).unwrap_or_else(|_| serde_json::json!({}))
}

async fn read_profile(proxy: Option<&zbus::Proxy<'_>>) -> (Option<String>, bool) {
    if let Some(proxy) = proxy {
        if let Ok(profile) = proxy.get_property::<String>("ActiveProfile").await {
            let trimmed = profile.trim().to_string();
            if matches!(trimmed.as_str(), "performance" | "balanced" | "power-saver") {
                return (Some(trimmed), true);
            }
        }
    }
    // No PowerProfiles D-Bus: sysfs exposes the same kernel choice on many
    // laptops. Read it in-process instead of spawning Python.
    if let Ok(raw) = fs::read_to_string("/sys/firmware/acpi/platform_profile") {
        if let Some(profile) = parse_acpi_profile(&raw) {
            return (Some(profile.to_string()), true);
        }
    }
    (None, false)
}

async fn read_battery(proxy: Option<&zbus::Proxy<'_>>) -> Option<BatteryView> {
    if let Some(proxy) = proxy {
        let present = proxy
            .get_property::<bool>("IsPresent")
            .await
            .unwrap_or(false);
        if present {
            let percentage = proxy
                .get_property::<f64>("Percentage")
                .await
                .map(|p| p.round().clamp(0.0, 100.0) as u32)
                .ok();
            let state = proxy.get_property::<u32>("State").await.unwrap_or(0);
            if let Some(percentage) = percentage {
                return Some(BatteryView {
                    percentage,
                    is_charging: is_charging_state(state),
                    state: battery_state_name(state).to_string(),
                });
            }
        }
    }
    let uevent = fs::read_to_string("/sys/class/power_supply/BAT0/uevent")
        .or_else(|_| fs::read_to_string("/sys/class/power_supply/BAT1/uevent"))
        .ok()?;
    battery_from_uevent(&uevent)
}

async fn query_state(
    pp_proxy: Option<&zbus::Proxy<'_>>,
    up_proxy: Option<&zbus::Proxy<'_>>,
) -> serde_json::Value {
    let (profile, has_power_profiles) = read_profile(pp_proxy).await;
    let battery = read_battery(up_proxy).await;
    power_payload(profile.as_deref(), has_power_profiles, battery.as_ref())
}

fn emit(value: &serde_json::Value) -> bool {
    let mut out = std::io::stdout();
    writeln!(out, "{}", value).is_ok() && out.flush().is_ok()
}

pub async fn run_power_watch() -> DynResult<()> {
    let conn = Connection::system().await?;
    let pp_proxy = zbus::Proxy::new(&conn, PP_DEST, PP_PATH, PP_IFACE)
        .await
        .ok();
    let up_proxy = zbus::Proxy::new(&conn, UP_DEST, UP_DISPLAY_PATH, UP_IFACE)
        .await
        .ok();

    let mut pp_signals = zbus::MessageStream::for_match_rule(
        "type='signal',path='/net/hadess/PowerProfiles',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'",
        &conn,
        Some(16),
    )
    .await?;
    let mut up_signals = zbus::MessageStream::for_match_rule(
        "type='signal',path='/org/freedesktop/UPower/devices/DisplayDevice',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'",
        &conn,
        Some(16),
    )
    .await?;

    let initial = query_state(pp_proxy.as_ref(), up_proxy.as_ref()).await;
    let mut last = initial.to_string();
    if !emit(&initial) {
        return Ok(());
    }

    // Safety net: some UPower builds only refresh DisplayDevice lazily; a
    // 30 s in-process re-read costs two syscalls and never forks.
    let mut tick = tokio::time::interval(Duration::from_secs(30));
    tick.tick().await;
    loop {
        tokio::select! {
            msg = pp_signals.next() => {
                if msg.is_none() { break; }
            }
            msg = up_signals.next() => {
                if msg.is_none() { break; }
            }
            _ = tick.tick() => {}
        }
        let payload = query_state(pp_proxy.as_ref(), up_proxy.as_ref()).await;
        let encoded = payload.to_string();
        if encoded != last {
            last = encoded;
            if !emit(&payload) {
                break;
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn uevent_with_present_one_needs_capacity() {
        assert!(battery_from_uevent("POWER_SUPPLY_PRESENT=1\n").is_none());
        let v = battery_from_uevent(
            "POWER_SUPPLY_PRESENT=1\nPOWER_SUPPLY_CAPACITY=44\nPOWER_SUPPLY_STATUS=Charging\n",
        )
        .unwrap();
        assert_eq!(v.percentage, 44);
        assert!(v.is_charging);
    }
}
