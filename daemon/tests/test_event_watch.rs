//! Pure pieces of the event-driven resource streams: workspaces + power.
//!
//! The async watchers connect to KWin / UPower / PowerProfiles D-Bus, but the
//! payload shaping and fallback parsing are pure and pinned here.

use astral_plasma::application::watch_events::window_is_wine_media;
use astral_plasma::domain::model::Window;
use astral_plasma::application::power_watch::{
    battery_from_uevent, battery_state_name, is_charging_state, parse_acpi_profile, power_payload,
    PowerWatchPayload,
};
use astral_plasma::application::workspace_watch::workspaces_payload;

fn window_fixture(app_id: &str, icon_name: &str, app_name: &str) -> Window {
    Window {
        id: "w".to_string(),
        title: "Always - Daniel Caesar".to_string(),
        app_name: app_name.to_string(),
        icon_name: icon_name.to_string(),
        material_icon: "window".to_string(),
        app_id: app_id.to_string(),
        desktop_file: app_id.to_string(),
        is_active: true,
        is_maximized: false,
        is_fullscreen: false,
        desktop_ids: Vec::new(),
        on_all_desktops: false,
    }
}

#[test]
fn localized_wine_media_window_is_detected_from_resolved_identity() {
    // Live case: KWin sends cls=cloudmusic.exe and desktopFileName=网易云音乐.
    // The resolved Window keeps neither raw class: app_id/app_name/desktop_file
    // are the localized display name and only the Wine icon path preserves
    // "cloudmusic". The lazy MPRIS bridge must still attach for this window.
    let live = window_fixture(
        "网易云音乐",
        "/usr/share/icons/hicolor/256x256/apps/C18B_cloudmusic.0.png",
        "网易云音乐",
    );
    assert!(
        window_is_wine_media(&live),
        "resolved Chinese NetEase window must be recognized as a Wine media window"
    );

    let exe = window_fixture("cloudmusic.exe", "", "NetEase Cloud Music");
    assert!(window_is_wine_media(&exe), "raw .exe class remains recognized");

    let native = window_fixture("org.kde.dolphin", "/usr/share/icons/dolphin.png", "Dolphin");
    assert!(!window_is_wine_media(&native), "ordinary apps must not attach the Wine bridge");
}

#[test]
fn workspaces_payload_keeps_kwin_order_and_marks_the_active_desktop() {
    let desktops = vec![
        (2, "uuid-c".to_string(), "Desktop 3".to_string()),
        (0, "uuid-a".to_string(), "Desktop 1".to_string()),
        (1, "uuid-b".to_string(), "Desktop 2".to_string()),
    ];
    let payload = workspaces_payload(&desktops, "uuid-b");
    assert_eq!(payload["count"], 3);
    assert_eq!(payload["current"], "uuid-b");
    let items = payload["items"].as_array().expect("items array");
    assert_eq!(items.len(), 3);
    assert_eq!(items[0]["index"], 0);
    assert_eq!(items[0]["id"], "uuid-a");
    assert_eq!(items[0]["name"], "Desktop 1");
    assert_eq!(items[0]["active"], false);
    assert_eq!(
        items[1]["active"], true,
        "current desktop id gets active=true"
    );
    assert_eq!(items[2]["index"], 2);
}

#[test]
fn workspaces_payload_is_serializable_for_the_stream_contract() {
    let payload = workspaces_payload(&[(0, "id-0".to_string(), "One".to_string())], "id-0");
    let text = serde_json::to_string(&payload).unwrap();
    let parsed: serde_json::Value = serde_json::from_str(&text).unwrap();
    assert_eq!(parsed["items"][0]["name"], "One");
    assert_eq!(parsed["items"][0]["active"], true);
}

#[test]
fn power_profiles_accept_the_three_known_names_only() {
    assert_eq!(parse_acpi_profile("performance"), Some("performance"));
    assert_eq!(parse_acpi_profile("balanced\n"), Some("balanced"));
    assert_eq!(parse_acpi_profile("low-power"), Some("power-saver"));
    assert_eq!(parse_acpi_profile("power-saver"), Some("power-saver"));
    assert_eq!(parse_acpi_profile("cool"), None);
}

#[test]
fn upower_states_map_to_battery_strings_and_charging() {
    assert_eq!(battery_state_name(1), "charging");
    assert_eq!(battery_state_name(2), "discharging");
    assert_eq!(battery_state_name(4), "fully-charged");
    assert!(is_charging_state(1));
    assert!(is_charging_state(4));
    assert!(!is_charging_state(2));
}

#[test]
fn battery_uevent_fallback_parses_capacity_and_status() {
    let uevent = "\
POWER_SUPPLY_NAME=BAT0
POWER_SUPPLY_STATUS=Discharging
POWER_SUPPLY_PRESENT=1
POWER_SUPPLY_CAPACITY=73
";
    let battery = battery_from_uevent(uevent).expect("battery present");
    assert_eq!(battery.percentage, 73);
    assert_eq!(battery.is_charging, false);
    assert_eq!(battery.state, "discharging");
}

#[test]
fn missing_battery_uevent_is_not_invented() {
    assert_eq!(battery_from_uevent(""), None);
    assert_eq!(
        battery_from_uevent("POWER_SUPPLY_PRESENT=0\nPOWER_SUPPLY_CAPACITY=99\n"),
        None
    );
}

#[test]
fn power_payload_carries_ground_truth_and_snake_case_is_not_used() {
    let payload = PowerWatchPayload {
        profile: Some("balanced".to_string()),
        has_power_profiles: true,
        battery_percentage: 73,
        has_battery: true,
        is_charging: false,
        battery_string: "Battery: 73% (discharging)".to_string(),
    };
    let value = serde_json::to_value(&payload).unwrap();
    assert_eq!(value["profile"], "balanced");
    assert_eq!(value["hasPowerProfiles"], true);
    assert_eq!(value["batteryPercentage"], 73);
    assert_eq!(value["hasBattery"], true);
    assert_eq!(value["isCharging"], false);
    assert_eq!(value["batteryString"], "Battery: 73% (discharging)");

    let none = power_payload(None, false, None);
    assert_eq!(none["hasPowerProfiles"], false);
    assert_eq!(none["hasBattery"], false);
    assert_eq!(none["batteryString"], "No battery detected");
}
