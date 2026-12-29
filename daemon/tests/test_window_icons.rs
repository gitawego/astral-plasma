//! Window icons for applications that ship no desktop entry.
//!
//! X11 clients without an installed entry - Wine applications, and Proton/Steam
//! games that run as `steam_app_default` - publish their own icon through
//! `_NET_WM_ICON`; that is the only truthful source for their identity. Without
//! it the shell could only show a generic glyph, which is what the taskbar showed
//! after identity resolution became data-driven.

use astral_plasma::infrastructure::window_icons::{
    decode_net_wm_icon, icon_cache_path, should_extract_window_icon, theme_icon_exists_in,
};

#[test]
fn decodes_the_largest_image_from_net_wm_icon() {
    // Two images in one property: a 1x1 red and a 2x2 blue, both ARGB.
    let data: Vec<u32> = vec![
        1, 1, 0xFFFF0000, //
        2, 2, 0xFF0000FF, 0xFF0000FF, 0xFF0000FF, 0xFF0000FF,
    ];

    let (width, height, rgba) = decode_net_wm_icon(&data).expect("a valid property decodes");

    assert_eq!((width, height), (2, 2), "the largest image wins");
    assert_eq!(rgba.len(), 2 * 2 * 4);
    assert_eq!(
        &rgba[0..4],
        &[0x00, 0x00, 0xFF, 0xFF],
        "ARGB is converted to RGBA"
    );
}

#[test]
fn rejects_truncated_or_degenerate_icon_data() {
    assert!(
        decode_net_wm_icon(&[]).is_none(),
        "an empty property has no image"
    );
    assert!(
        decode_net_wm_icon(&[4, 4, 0xFF112233]).is_none(),
        "a pixel count that does not match width*height must be rejected"
    );
    assert!(
        decode_net_wm_icon(&[0, 0]).is_none(),
        "a zero-sized image is unusable"
    );
}

#[test]
fn icon_cache_lives_in_the_xdg_cache_and_is_named_after_the_class() {
    let path = icon_cache_path("cloudmusic.exe");
    assert!(
        path.to_string_lossy().contains("window-icons"),
        "icons belong in their own cache subdirectory, got {}",
        path.display()
    );
    assert!(path.to_string_lossy().ends_with("cloudmusic.exe.png"));

    // A hostile class must not escape the cache directory.
    let hostile = icon_cache_path("weird/../../class name");
    assert_eq!(hostile.parent(), path.parent(), "the directory is fixed");
    let hostile_name = hostile.file_name().unwrap().to_string_lossy().to_string();
    assert!(
        !hostile_name.contains('/') && !hostile_name.contains(".."),
        "the file name must not contain separators or traversal, got {hostile_name:?}"
    );
}

#[test]
fn an_x11_window_without_a_drawable_icon_publishes_its_own() {
    // Proton/Steam games run as `steam_app_default`: no `.exe` suffix, no desktop
    // entry, and the resolver hands back the class name as an "icon" no theme can
    // draw. The window's `_NET_WM_ICON` is then the only truthful icon - gating the
    // extraction on a class suffix kept the generic window glyph instead.
    assert!(should_extract_window_icon("steam_app_default"));
    // The generic Wine glyph is not an icon either, and neither is an empty name.
    assert!(should_extract_window_icon("wine"));
    assert!(should_extract_window_icon("WINE"));
    assert!(should_extract_window_icon(""));
    assert!(should_extract_window_icon("   "));
    // Any name the icon theme cannot draw: the resolver guessed.
    assert!(should_extract_window_icon("astral-unresolvable-icon-probe"));
    // A resolved icon file is already drawable: never re-read the window for it.
    assert!(!should_extract_window_icon(
        "/mnt/data/cache/astral-plasma/window-icons/cloudmusic.exe.png"
    ));
    assert!(!should_extract_window_icon("file:///tmp/icon.png"));
}

#[test]
fn only_an_icon_the_theme_can_draw_counts_as_an_icon() {
    let root = std::env::temp_dir().join(format!("astral-icon-probe-{}", std::process::id()));
    let apps = root.join("hicolor/48x48/apps");
    std::fs::create_dir_all(&apps).expect("probe icon dir");
    std::fs::write(apps.join("real-app.png"), b"png").expect("probe icon");
    std::fs::write(apps.join("symbolic-app-symbolic.svg"), b"svg").expect("probe icon");
    std::fs::write(apps.join("notes.txt"), b"not an icon").expect("probe file");
    let roots = vec![root.clone()];

    assert!(
        theme_icon_exists_in(&roots, "real-app"),
        "a themed png is drawable"
    );
    assert!(
        theme_icon_exists_in(&roots, "symbolic-app"),
        "a symbolic variant belongs to the icon it names"
    );
    assert!(
        !theme_icon_exists_in(&roots, "missing-app"),
        "an absent name is not an icon"
    );
    assert!(
        !theme_icon_exists_in(&roots, "notes"),
        "a non-image file must not count as an icon"
    );
    assert!(!theme_icon_exists_in(&roots, ""));
    assert!(
        !theme_icon_exists_in(&roots, "../../etc/passwd"),
        "no path traversal"
    );

    std::fs::remove_dir_all(&root).ok();
}

#[test]
fn locates_icon_files_across_theme_roots_and_cache() {
    let root = std::env::temp_dir().join(format!("astral-icon-loc-{}", std::process::id()));
    let apps = root.join("WhiteSur/apps/scalable");
    std::fs::create_dir_all(&apps).expect("probe icon dir");
    let target_icon = apps.join("antigravity.svg");
    std::fs::write(&target_icon, b"<svg></svg>").expect("probe svg icon");
    let roots = vec![root.clone()];

    let found =
        astral_plasma::infrastructure::window_icons::find_theme_icon_in(&roots, "antigravity");
    assert_eq!(found, Some(target_icon));

    std::fs::remove_dir_all(&root).ok();
}

#[test]
fn resolves_window_icon_for_appimage_or_wine_cache() {
    let resolved = astral_plasma::infrastructure::window_icons::resolve_window_icon(
        "antigravity",
        "antigravity",
    );
    if let Some(path) = resolved {
        assert!(
            path.is_file(),
            "resolved icon path must point to a real file: {:?}",
            path
        );
        assert!(path.to_string_lossy().contains("antigravity"));
    }
}

#[test]
fn prefers_full_color_app_icons_over_symbolic_variants() {
    let root = std::env::temp_dir().join(format!("astral-icon-priority-{}", std::process::id()));
    let sym_dir = root.join("WhiteSur/apps/symbolic");
    let scale_dir = root.join("WhiteSur/apps/scalable");
    std::fs::create_dir_all(&sym_dir).expect("sym dir");
    std::fs::create_dir_all(&scale_dir).expect("scale dir");

    let sym_icon = sym_dir.join("testapp-symbolic.svg");
    let full_icon = scale_dir.join("testapp.svg");
    std::fs::write(&sym_icon, b"<svg id='symbolic'></svg>").expect("sym icon");
    std::fs::write(&full_icon, b"<svg id='full-color'></svg>").expect("full icon");

    let roots = vec![root.clone()];
    let found = astral_plasma::infrastructure::window_icons::find_theme_icon_in(&roots, "testapp");
    assert_eq!(
        found,
        Some(full_icon),
        "scalable full-color app icon must be preferred over symbolic"
    );

    // If query specifically requests symbolic, the symbolic variant is preferred
    let sym_found =
        astral_plasma::infrastructure::window_icons::find_theme_icon_in(&roots, "testapp-symbolic");
    assert_eq!(
        sym_found,
        Some(sym_icon),
        "explicit symbolic query must return symbolic icon"
    );

    std::fs::remove_dir_all(&root).ok();
}

#[test]
fn resolves_microsoft_edge_to_full_color_icon() {
    let p = astral_plasma::infrastructure::window_icons::find_icon_path("microsoft-edge");
    assert!(p.is_some(), "microsoft-edge must be found on the system");
    let path = p.unwrap();
    let s = path.to_string_lossy().to_ascii_lowercase();
    assert!(
        !s.contains("-symbolic") && !s.contains(".symbolic") && !s.contains("/symbolic/"),
        "resolved edge icon must be full-color, not symbolic: {:?}",
        path
    );
}

#[test]
fn discovers_appimage_desktop_entry_and_caches_icon_durably() {
    use astral_plasma::infrastructure::window_icons::{
        appdir_root_from_exe, icon_cache_dir, resolve_appdir_identity_from_roots,
    };

    let base = std::env::temp_dir().join(format!("astral-appdir-test-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&base);
    let mount = base.join(".mount_widgetapp");
    let icon_dir = mount.join("usr/share/icons/hicolor/512x512/apps");
    std::fs::create_dir_all(&icon_dir).expect("create fake appimage icon dir");
    std::fs::write(mount.join("AppRun"), b"#!/bin/sh\n").expect("write AppRun");
    std::fs::write(mount.join("widget-bin"), b"elf").expect("write exe");
    std::fs::write(icon_dir.join("widget-app.png"), b"PNGDATA").expect("write icon");
    std::fs::write(
        mount.join("widget-app.desktop"),
        "[Desktop Entry]\n\
         Name=Widget\n\
         Exec=AppRun %U\n\
         Type=Application\n\
         Icon=widget-app\n\
         StartupWMClass=widget-app\n\
         Categories=Development;IDE;\n",
    )
    .expect("write desktop entry");

    // Walking up from the running binary finds the mounted AppImage root.
    assert_eq!(
        appdir_root_from_exe(&mount.join("widget-bin")),
        Some(mount.clone())
    );

    // Exact match via scan (trust_root = false) returns real metadata + durable cached icon.
    let (entry, cached) =
        resolve_appdir_identity_from_roots(&[mount.clone()], "widget-app", "widget-app", false)
            .expect("matching mounted AppImage must resolve");
    let entry = entry.expect("desktop entry must be parsed");
    assert_eq!(entry.name, "Widget");
    assert_eq!(entry.material_icon, "code");
    assert!(
        cached.starts_with(icon_cache_dir()),
        "icon must be copied into durable cache, not left in ephemeral mount: {}",
        cached.display()
    );
    assert_eq!(std::fs::read(&cached).unwrap(), b"PNGDATA");

    // Unrelated app must NOT steal another AppImage's icon when scanning.
    assert!(
        resolve_appdir_identity_from_roots(&[mount.clone()], "other-app", "other-app", false)
            .is_none(),
        "scan fallback must require an exact identity match"
    );

    // Direct PID root (trust_root = true) still resolves when class differs from StartupWMClass.
    let (trusted_entry, trusted_icon) =
        resolve_appdir_identity_from_roots(&[mount.clone()], "unexpected-cls", "", true)
            .expect("trusted AppImage root from /proc/<pid>/exe must resolve");
    assert_eq!(trusted_entry.unwrap().name, "Widget");
    assert!(trusted_icon.is_file());

    // `.DirIcon` fallback works when no themed icon or matching root icon exists.
    let dir_icon_mount = base.join(".mount_bareapp");
    std::fs::create_dir_all(&dir_icon_mount).expect("create bare appdir");
    std::fs::write(dir_icon_mount.join("AppRun"), b"#!/bin/sh\n").expect("write AppRun");
    std::fs::write(dir_icon_mount.join(".DirIcon"), b"DIRICON").expect("write .DirIcon");
    let (_, bare_cached) = resolve_appdir_identity_from_roots(
        &[dir_icon_mount.clone()],
        "bare-unique-app",
        "",
        true,
    )
    .expect("bare AppImage with .DirIcon must resolve");
    assert_eq!(std::fs::read(&bare_cached).unwrap(), b"DIRICON");

    std::fs::remove_dir_all(&base).ok();
}

#[test]
fn icon_index_detects_newly_installed_icons_without_restart() {
    let root = std::env::temp_dir().join(format!("astral-icon-live-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&root);
    let apps = root.join("hicolor/256x256/apps");
    std::fs::create_dir_all(&apps).expect("create apps dir");
    let roots = vec![root.clone()];

    assert!(!theme_icon_exists_in(&roots, "fresh-installed-app"));

    // Install a new icon into the already-indexed root.
    std::fs::write(apps.join("fresh-installed-app.svg"), b"<svg/>").expect("write icon");
    assert!(
        theme_icon_exists_in(&roots, "fresh-installed-app"),
        "newly installed icon must be discovered without restarting the daemon"
    );

    std::fs::remove_dir_all(&root).ok();
}
