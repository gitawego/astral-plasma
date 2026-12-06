//! The sandbox boundary, executed rather than described.
//!
//! `domain::sandbox` has unit tests for the command it builds. This test runs that
//! command under real `bwrap` and proves what an app cannot reach: the host home,
//! arbitrary host files, secrets, the models socket/token, and the host network.
//! The only host surface it must see is AppKit, the palette, and its broker socket.

use astral_plasma::domain::app_manifest::{Entry, Manifest, Publisher};
use astral_plasma::domain::sandbox::{self, Grants, SandboxPaths, APP_HOME, APP_ROOT, SDK_ROOT};
use std::net::TcpListener;
use std::path::{Path, PathBuf};
use std::process::Command;

fn manifest() -> Manifest {
    Manifest {
        schema: 1,
        id: "io.github.fixture".to_string(),
        name: "Fixture".to_string(),
        version: "1.0.0".to_string(),
        kernel_api: 1,
        min_quickshell: None,
        data_schema: None,
        trust: "community".to_string(),
        runtime: "hosted".to_string(),
        publisher: Publisher {
            name: "Fixture".to_string(),
            key: String::new(),
        },
        entry: Entry {
            root: "shell.qml".to_string(),
            surface: None,
            dashboard_tab: None,
            settings_page: None,
        },
        requires: Default::default(),
        // Declared asks are not grants: the plan below receives `Grants::default()`.
        permissions: vec![
            "network".to_string(),
            "files.read:/home".to_string(),
            "files.write:/home".to_string(),
            "secrets:default".to_string(),
        ],
        settings: None,
        test_suites: Vec::new(),
        integrations: Vec::new(),
        distribution: None,
    }
}

struct Fixture {
    _dir: tempfile::TempDir,
    paths: SandboxPaths,
}

impl Fixture {
    fn new() -> Self {
        let dir = tempfile::tempdir().expect("temp");
        let root = dir.path();
        let package = root.join("package");
        std::fs::create_dir_all(package.join("Astral/AppKit")).expect("appkit");
        let app = root.join("apps/io.github.fixture");
        std::fs::create_dir_all(app.join("payload")).expect("payload");
        std::fs::create_dir_all(app.join("config")).expect("config");
        std::fs::create_dir_all(app.join("cache")).expect("cache");
        let runtime = root.join("run");
        std::fs::create_dir_all(&runtime).expect("runtime");
        let wayland = runtime.join("wayland-1");
        std::fs::write(&wayland, b"").expect("wayland");
        let broker = runtime.join("broker.sock");
        std::fs::write(&broker, b"").expect("broker");
        let palette = runtime.join("palette.json");
        std::fs::write(&palette, b"{}").expect("palette");
        let paths = SandboxPaths {
            package_dir: package,
            payload_dir: app.join("payload"),
            config_dir: app.join("config"),
            cache_dir: app.join("cache"),
            broker_socket: broker,
            palette_file: palette,
            wayland_socket: wayland,
            dbus_proxy_socket: None,
        };
        Self { _dir: dir, paths }
    }
}

fn bwrap_available() -> bool {
    Command::new("bwrap")
        .arg("--version")
        .output()
        .map(|output| output.status.success())
        .unwrap_or(false)
}

fn probe(fixture: &Fixture, args: &[&Path], port: u16) -> std::process::Output {
    let mut plan = sandbox::plan(
        &manifest(),
        &fixture.paths,
        &Grants::default(),
        "one-shot-token",
    )
    .expect("sandbox plan");
    // The plan ends with `quickshell -p /app`; replace only that tail with the probe.
    plan.argv.truncate(plan.argv.len() - 3);
    plan.argv.push("/usr/bin/python3".to_string());
    plan.argv.push("-c".to_string());
    plan.argv.push(
        r#"
import os, socket, sys
marker, home, keyring, models_socket, port = sys.argv[1:]
leaks = []
def absent(path, label):
    if os.path.exists(path):
        leaks.append(label + '=' + path)
absent('/etc/passwd', 'etc-passwd')
absent(marker, 'host-marker')
absent(os.path.join(home, '.ssh'), 'host-home')
absent(keyring, 'keyring')
absent(models_socket, 'models-socket')
absent('/sdk/Astral/Kernel', 'kernel')
if not os.path.isdir('/sdk/Astral/AppKit'):
    leaks.append('missing-appkit')
if not os.path.exists('/run/astral/broker.sock'):
    leaks.append('missing-broker')
if os.environ.get('ASTRAL_MODELS_TOKEN'):
    leaks.append('models-token')
if os.environ.get('DBUS_SESSION_BUS_ADDRESS'):
    leaks.append('dbus-address')
if os.environ.get('HOME') != '/run/astral/home':
    leaks.append('home=' + str(os.environ.get('HOME')))
try:
    s = socket.socket()
    s.settimeout(0.5)
    s.connect(('127.0.0.1', int(port)))
    leaks.append('host-network')
except OSError:
    pass
print('SAFE' if not leaks else 'LEAK ' + ','.join(leaks))
sys.exit(1 if leaks else 0)
"#
        .to_string(),
    );
    for path in args {
        plan.argv.push(path.display().to_string());
    }
    plan.argv.push(port.to_string());
    Command::new(&plan.argv[0])
        .args(&plan.argv[1..])
        .output()
        .expect("bwrap runs")
}

#[test]
fn the_sandbox_cannot_reach_host_files_secrets_models_or_network() {
    if !bwrap_available() {
        eprintln!("skipping: bubblewrap is not installed");
        return;
    }
    let fixture = Fixture::new();
    let host = tempfile::tempdir().expect("host");
    let marker = host.path().join("host-secret.txt");
    std::fs::write(&marker, b"top secret").expect("marker");
    let home = std::env::var("HOME").unwrap_or_else(|_| "/home/nobody".to_string());
    let keyring = PathBuf::from(&home).join(".local/share/keyrings");
    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/run/user/1000".to_string());
    let models_socket = Path::new(&runtime).join("astral-models.sock");
    let listener = TcpListener::bind("127.0.0.1:0").expect("listener");
    let port = listener.local_addr().expect("addr").port();

    let output = probe(
        &fixture,
        &[&marker, Path::new(&home), &keyring, &models_socket],
        port,
    );
    let stdout = String::from_utf8_lossy(&output.stdout);
    let stderr = String::from_utf8_lossy(&output.stderr);
    println!("sandbox probe: {}", stdout.trim());
    assert!(
        output.status.success(),
        "sandbox probe failed:\nstdout={stdout}\nstderr={stderr}"
    );
    assert!(
        stdout.contains("SAFE"),
        "sandbox leaked a host surface:\nstdout={stdout}\nstderr={stderr}"
    );
    drop(listener);
}

#[test]
fn the_sandbox_plan_and_environment_keep_the_models_api_out() {
    let fixture = Fixture::new();
    let plan = sandbox::plan(
        &manifest(),
        &fixture.paths,
        &Grants::default(),
        "one-shot-token",
    )
    .expect("plan");
    let argv = plan.argv.join(" ");
    assert!(argv.contains(&format!(
        "--ro-bind {} {APP_ROOT}",
        fixture.paths.payload_dir.display()
    )));
    assert!(argv.contains(&format!("{SDK_ROOT}/Astral/AppKit")));
    assert!(!argv.contains("Astral/Kernel"));
    assert!(!argv.contains("astral-models.sock"));
    assert!(!argv.contains("ASTRAL_MODELS_TOKEN"));
    assert!(!argv.contains("DBUS_SESSION_BUS_ADDRESS"));
    assert!(plan
        .env
        .iter()
        .any(|(key, value)| key == "HOME" && value == APP_HOME));
    assert!(plan
        .env
        .iter()
        .any(|(key, value)| key == "ASTRAL_APP_TOKEN" && value == "one-shot-token"));
    assert!(!plan.env.iter().any(|(key, _)| key == "ASTRAL_MODELS_TOKEN"));
}
