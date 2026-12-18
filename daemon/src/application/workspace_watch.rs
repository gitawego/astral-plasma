//! Event-driven workspace stream for the shell.
//!
//! KWin's VirtualDesktopManager publishes `current`/`desktops` properties and
//! emits change signals. The shell used to fork two `qdbus6` processes every
//! 6 seconds to re-read them; this keeps one zbus connection and pushes the
//! same JSON shape as `workspaces query` only when the state changes.

use crate::application::workspace_control::WorkspaceControlUseCase;
use crate::domain::ports::DynResult;
use futures_util::StreamExt;
use serde_json::json;
use std::io::Write;
use std::time::Duration;
use zbus::Connection;

const KWIN_DEST: &str = "org.kde.KWin";
const KWIN_PATH: &str = "/VirtualDesktopManager";
const KWIN_IFACE: &str = "org.kde.KWin.VirtualDesktopManager";

/// Shape the KWin desktop list exactly like `workspaces query`.
pub fn workspaces_payload(desktops: &[(u32, String, String)], current: &str) -> serde_json::Value {
    let mut ordered: Vec<&(u32, String, String)> = desktops.iter().collect();
    ordered.sort_by_key(|(index, _, _)| *index);
    let items: Vec<serde_json::Value> = ordered
        .iter()
        .map(|(index, id, name)| {
            json!({
                "index": index,
                "id": id,
                "name": name,
                "active": id == current,
            })
        })
        .collect();
    json!({
        "count": items.len(),
        "current": current,
        "items": items,
    })
}

fn emit(value: &serde_json::Value) -> bool {
    let mut out = std::io::stdout();
    if writeln!(out, "{}", value).is_err() || out.flush().is_err() {
        return false;
    }
    true
}

async fn query_from_proxy(proxy: &zbus::Proxy<'_>) -> Result<serde_json::Value, zbus::Error> {
    let desktops: Vec<(u32, String, String)> = proxy.get_property("desktops").await?;
    let current: String = proxy.get_property("current").await?;
    Ok(workspaces_payload(&desktops, &current))
}

/// One connection, signal-driven updates, plus a 30s reconciliation tick (in
/// process, no subprocess) in case a compositor misses a signal around restart.
async fn run_kwin_watch() -> Result<(), zbus::Error> {
    let conn = Connection::session().await?;
    let proxy = zbus::Proxy::new(&conn, KWIN_DEST, KWIN_PATH, KWIN_IFACE).await?;
    let mut signals = zbus::MessageStream::for_match_rule(
        "type='signal',path='/VirtualDesktopManager',interface='org.kde.KWin.VirtualDesktopManager'",
        &conn,
        Some(32),
    )
    .await?;

    let initial = query_from_proxy(&proxy).await?;
    let mut last = initial.to_string();
    if !emit(&initial) {
        return Ok(());
    }

    let mut tick = tokio::time::interval(Duration::from_secs(30));
    tick.tick().await; // consume immediate tick
    loop {
        tokio::select! {
            msg = signals.next() => {
                if msg.is_none() {
                    return Err(zbus::Error::Failure("workspace signal stream ended".into()));
                }
            }
            _ = tick.tick() => {}
        }
        let payload = query_from_proxy(&proxy).await?;
        let encoded = payload.to_string();
        if encoded != last {
            last = encoded;
            if !emit(&payload) {
                return Ok(());
            }
        }
    }
}

/// Non-KWin fallback (e.g. Hyprland): keep the workspace port polling *inside*
/// this process instead of forking a query command from QML. Event-driven KWin
/// is the normal path; the fallback still emits the same JSON contract.
async fn run_fallback_watch() -> DynResult<()> {
    let mut last = String::new();
    let mut tick = tokio::time::interval(Duration::from_secs(5));
    loop {
        tick.tick().await;
        let port = crate::infrastructure::desktop_factory::create_workspace_port();
        let use_case = WorkspaceControlUseCase::new(port);
        let Ok(text) = use_case.query_json() else {
            continue;
        };
        if text != last {
            last = text.clone();
            let mut out = std::io::stdout();
            if writeln!(out, "{}", text).is_err() || out.flush().is_err() {
                break;
            }
        }
    }
    Ok(())
}

pub async fn run_workspaces_watch() -> DynResult<()> {
    match run_kwin_watch().await {
        Ok(()) => Ok(()),
        Err(error) => {
            eprintln!(
                "[workspaces watch] KWin VirtualDesktopManager unavailable ({error}); using in-process fallback"
            );
            run_fallback_watch().await
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn order_is_normalized_and_missing_current_is_inactive() {
        let payload = workspaces_payload(
            &[(1, "b".into(), "Two".into()), (0, "a".into(), "One".into())],
            "absent",
        );
        assert_eq!(payload["count"], 2);
        assert_eq!(payload["items"][0]["id"], "a");
        assert_eq!(payload["items"][1]["id"], "b");
        assert_eq!(payload["items"][0]["active"], false);
        assert_eq!(payload["items"][1]["active"], false);
    }
}
