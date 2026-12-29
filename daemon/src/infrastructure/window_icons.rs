//! Window icons for applications that ship no desktop entry.
//!
//! Wine applications (and other X11 clients without an installed entry) publish
//! their own icon through `_NET_WM_ICON`, which is the only truthful source for
//! their identity: identity resolution is data-driven, and a generic Wine glyph
//! is not the application's icon.

use crate::domain::app_identity::{parse_desktop_entry, AppIdentityIndex, DesktopApp};
use crate::domain::branding;
use std::fs;
use std::path::{Path, PathBuf};

/// Directory the extracted icons are cached in.
pub fn icon_cache_dir() -> PathBuf {
    branding::cache_dir().join("window-icons")
}

/// Cache path for a window class, e.g. `cloudmusic.exe` -> `<cache>/window-icons/cloudmusic_exe.png`.
///
/// The name is sanitized so a hostile class cannot escape the directory.
pub fn icon_cache_path(class: &str) -> PathBuf {
    let mut safe: String = class
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' || c == '.' {
                c.to_ascii_lowercase()
            } else {
                '_'
            }
        })
        .collect();
    while safe.starts_with('.') {
        safe.remove(0);
    }
    // `..` cannot traverse once separators are gone, but strip it anyway so the
    // name can never be mistaken for a relative path.
    while safe.contains("..") {
        safe = safe.replace("..", "_");
    }
    if safe.is_empty() {
        safe.push_str("window");
    }
    icon_cache_dir().join(format!("{safe}.png"))
}

/// Should the window's own icon be extracted for this identity?
///
/// The gate is the *truthfulness of the resolved icon*, never the shape of the
/// window class: any identity that resolved to no drawable icon (an empty name,
/// the generic `wine` glyph, or the class name the resolver falls back to when
/// it knows nothing better - `steam_app_default` for Proton/Steam games)
/// publishes its only real icon on the window itself. A class-suffix heuristic
/// (`*.exe`) looks like a Wine test but silently drops every other X11 client.
///
/// A desktop-entry icon always wins: it is the application's own declared
/// identity, and re-reading the window would be redundant work.
pub fn should_extract_window_icon(icon_name: &str) -> bool {
    let icon = icon_name.trim();
    if icon.is_empty() || icon.eq_ignore_ascii_case("wine") {
        return true;
    }
    // Already a file (an extracted icon, or a path the resolver produced).
    if icon.starts_with('/') || icon.starts_with("file:") {
        return false;
    }
    // A name the icon theme cannot draw is not an icon. The resolver hands back
    // the window class when it knows nothing better, and the shell would render
    // its generic material glyph for it.
    !theme_icon_exists(icon)
}

/// Decode a `_NET_WM_ICON` property into RGBA.
///
/// The property is a sequence of images, each `[width, height, width*height
/// ARGB pixels]`, from which the largest is used. Returns `None` for empty,
/// degenerate or truncated data - a broken icon property must never take the
/// shell down or produce a garbage texture.
pub fn decode_net_wm_icon(data: &[u32]) -> Option<(u32, u32, Vec<u8>)> {
    let mut best: Option<(u32, u32, Vec<u8>)> = None;
    let mut offset = 0usize;

    while offset + 2 <= data.len() {
        let width = data[offset];
        let height = data[offset + 1];
        offset += 2;

        if width == 0 || height == 0 {
            return best;
        }
        let pixels = (width as usize).checked_mul(height as usize)?;
        if offset + pixels > data.len() {
            // Truncated image: keep whatever was decoded so far.
            return best;
        }

        let mut rgba = Vec::with_capacity(pixels * 4);
        for argb in &data[offset..offset + pixels] {
            rgba.push(((argb >> 16) & 0xFF) as u8); // R
            rgba.push(((argb >> 8) & 0xFF) as u8); // G
            rgba.push((argb & 0xFF) as u8); // B
            rgba.push(((argb >> 24) & 0xFF) as u8); // A
        }
        offset += pixels;

        let replace = match &best {
            None => true,
            Some((w, h, _)) => width as u64 * height as u64 > *w as u64 * *h as u64,
        };
        if replace {
            best = Some((width, height, rgba));
        }
    }

    best
}

/// Extract (and cache) the icon an X11 window publishes for itself.
///
/// Returns the cached PNG path. The first call for a class reads the X11
/// property and writes the file; later calls hit the cache.
pub fn ensure_window_icon(class: &str) -> Option<PathBuf> {
    let path = icon_cache_path(class);
    if path.is_file() {
        return Some(path);
    }

    let data = crate::infrastructure::x11_input::read_net_wm_icon(class)?;
    let (width, height, rgba) = decode_net_wm_icon(&data)?;
    let image = image::RgbaImage::from_raw(width, height, rgba)?;

    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).ok()?;
    }
    // Write through a temporary file so a crash cannot leave a half-written PNG
    // in the cache (the UI would then fail to decode it forever).
    let tmp = path.with_extension("png.tmp");
    image.save_with_format(&tmp, image::ImageFormat::Png).ok()?;
    fs::rename(&tmp, &path).ok()?;
    Some(path)
}

/// Roots an icon-theme lookup searches, in load order.
pub fn default_icon_roots() -> Vec<PathBuf> {
    let mut roots = Vec::new();
    if let Ok(home) = std::env::var("HOME") {
        roots.push(PathBuf::from(&home).join(".local/share/icons"));
        roots.push(PathBuf::from(&home).join(".icons"));
    }
    let data_dirs = std::env::var("XDG_DATA_DIRS")
        .unwrap_or_else(|_| "/usr/local/share:/usr/share".to_string());
    for dir in data_dirs.split(':').filter(|d| !d.trim().is_empty()) {
        roots.push(PathBuf::from(dir).join("icons"));
    }
    roots.push(PathBuf::from("/usr/share/pixmaps"));
    roots
}

/// Can the icon theme draw `name`?
///
/// Memoized against the current icon-root directory stamp: the answer updates
/// immediately when a new application or icon is installed while the shell runs.
pub fn theme_icon_exists(name: &str) -> bool {
    struct ThemeExistsCache {
        stamp: u64,
        entries: std::collections::HashMap<String, bool>,
    }
    static CACHE: std::sync::OnceLock<std::sync::Mutex<ThemeExistsCache>> =
        std::sync::OnceLock::new();
    let roots = default_icon_roots();
    let stamp = roots_stamp(&roots);
    let cache = CACHE.get_or_init(|| {
        std::sync::Mutex::new(ThemeExistsCache {
            stamp,
            entries: std::collections::HashMap::new(),
        })
    });
    let key = name.trim().to_ascii_lowercase();
    if let Ok(mut guard) = cache.lock() {
        if guard.stamp != stamp {
            guard.stamp = stamp;
            guard.entries.clear();
        } else if let Some(hit) = guard.entries.get(&key) {
            return *hit;
        }
    }
    let found = theme_icon_exists_in(&roots, &key);
    if let Ok(mut guard) = cache.lock() {
        if guard.stamp == stamp {
            guard.entries.insert(key, found);
        }
    }
    found
}

/// Determine whether a candidate file path represents a symbolic/monochrome icon.
fn is_symbolic_path(path: &Path) -> bool {
    let s = path.to_string_lossy().to_ascii_lowercase();
    s.ends_with("-symbolic.svg")
        || s.ends_with("-symbolic.png")
        || s.ends_with(".symbolic.svg")
        || s.ends_with(".symbolic.png")
        || s.contains("/symbolic/")
        || s.contains("-symbolic")
        || s.contains(".symbolic")
}

/// Calculate a quality score for an icon path for a given query key.
/// Full-color application icons have high scores (>= 10,000), while symbolic fallbacks
/// have low scores (~500-3,500) unless the query explicitly requests a symbolic icon.
pub fn score_icon_path(key: &str, path: &Path) -> u32 {
    let key_wants_symbolic = key.ends_with("-symbolic") || key.ends_with(".symbolic");
    let is_sym = is_symbolic_path(path);

    let base = if key_wants_symbolic {
        if is_sym {
            10_000
        } else {
            1_000
        }
    } else {
        if !is_sym {
            10_000
        } else {
            500
        }
    };

    let s = path.to_string_lossy().to_ascii_lowercase();
    let cat_bonus = if s.contains("/apps/") || s.contains("/applications/") {
        3_000
    } else if s.contains("/pixmaps/") {
        2_500
    } else if s.contains("/categories/") || s.contains("/places/") || s.contains("/devices/") {
        1_000
    } else if s.contains("/actions/") || s.contains("/status/") || s.contains("/panel/") {
        100
    } else {
        500
    };

    let res_bonus = if s.contains("/scalable/") {
        1_500
    } else if s.contains("/512x512/") || s.contains("/512/") {
        1_400
    } else if s.contains("/256x256/") || s.contains("/256/") {
        1_300
    } else if s.contains("/128x128/") || s.contains("/128/") {
        1_200
    } else if s.contains("/64x64/") || s.contains("/64/") {
        1_000
    } else if s.contains("/48x48/") || s.contains("/48/") {
        900
    } else if s.contains("/32x32/") || s.contains("/32/") {
        600
    } else if s.contains("/24x24/") || s.contains("/24/") {
        400
    } else if s.contains("/22x22/") || s.contains("/22/") {
        200
    } else if s.contains("/16x16/") || s.contains("/16/") {
        100
    } else {
        500
    };

    let ext_bonus = if s.ends_with(".svg") || s.ends_with(".svgz") {
        50
    } else if s.ends_with(".png") {
        30
    } else {
        10
    };

    base + cat_bonus + res_bonus + ext_bonus
}

fn insert_or_upgrade_icon(
    key: String,
    path: PathBuf,
    map: &mut std::collections::HashMap<String, PathBuf>,
) {
    match map.get(&key) {
        Some(existing) => {
            let current_score = score_icon_path(&key, existing);
            let new_score = score_icon_path(&key, &path);
            if new_score > current_score {
                map.insert(key, path);
            }
        }
        None => {
            map.insert(key, path);
        }
    }
}

/// Locate a themed icon file against an explicit set of roots (pure, testable).
pub fn find_theme_icon_in(roots: &[PathBuf], name: &str) -> Option<PathBuf> {
    let name = name.trim().to_ascii_lowercase();
    if name.is_empty() || name.contains('/') || name.starts_with("file:") {
        return None;
    }
    let mut best: Option<(u32, PathBuf)> = None;
    for root in roots {
        if let Some(path) = icon_map_under(root).get(&name) {
            let score = score_icon_path(&name, path);
            if score >= 10_000 {
                return Some(path.clone());
            }
            if best.as_ref().map_or(true, |(b_score, _)| score > *b_score) {
                best = Some((score, path.clone()));
            }
        }
    }
    best.map(|(_, p)| p)
}

/// `theme_icon_exists` against an explicit set of roots (pure, testable).
pub fn theme_icon_exists_in(roots: &[PathBuf], name: &str) -> bool {
    find_theme_icon_in(roots, name).is_some()
}

/// Image extensions an icon may carry. A name that only exists as some other
/// kind of file is not an icon the theme can draw.
const ICON_EXTENSIONS: [&str; 4] = ["png", "svg", "svgz", "xpm"];

/// Lightweight change stamp for an icon directory tree (max mtime XOR entry count).
///
/// Combining mtime and entry count detects newly installed icons even when they
/// land inside the same filesystem timestamp tick.
fn dir_tree_stamp(dir: &Path, depth: usize, max_mtime: &mut u64, count: &mut u64) {
    let Ok(meta) = fs::metadata(dir) else {
        return;
    };
    if let Ok(time) = meta.modified() {
        if let Ok(dur) = time.duration_since(std::time::UNIX_EPOCH) {
            let ns = dur.as_nanos() as u64;
            if ns > *max_mtime {
                *max_mtime = ns;
            }
        }
    }
    if depth == 0 {
        return;
    }
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        *count = count.wrapping_add(1);
        let path = entry.path();
        if path.is_dir() {
            dir_tree_stamp(&path, depth - 1, max_mtime, count);
        }
    }
}

fn root_stamp(root: &Path) -> u64 {
    let mut max_mtime = 0u64;
    let mut count = 0u64;
    dir_tree_stamp(root, 3, &mut max_mtime, &mut count);
    max_mtime ^ count.rotate_left(17)
}

fn roots_stamp(roots: &[PathBuf]) -> u64 {
    let mut acc = 0u64;
    for (i, r) in roots.iter().enumerate() {
        acc ^= root_stamp(r).rotate_left(((i * 7) % 64) as u32);
    }
    acc
}

/// Map of icon names to file paths under a root, rebuilt automatically when
/// the root directory changes (e.g. a new app or icon package is installed).
fn icon_map_under(root: &Path) -> std::sync::Arc<std::collections::HashMap<String, PathBuf>> {
    type CachedMap = (u64, std::sync::Arc<std::collections::HashMap<String, PathBuf>>);
    static INDEX: std::sync::OnceLock<
        std::sync::Mutex<std::collections::HashMap<PathBuf, CachedMap>>,
    > = std::sync::OnceLock::new();
    let stamp = root_stamp(root);
    let index = INDEX.get_or_init(|| std::sync::Mutex::new(std::collections::HashMap::new()));
    if let Ok(guard) = index.lock() {
        if let Some((cached_stamp, hit)) = guard.get(root) {
            if *cached_stamp == stamp {
                return std::sync::Arc::clone(hit);
            }
        }
    }
    let mut map = std::collections::HashMap::new();
    collect_icon_map(root, 4, &mut map);
    let map = std::sync::Arc::new(map);
    if let Ok(mut guard) = index.lock() {
        guard.insert(root.to_path_buf(), (stamp, std::sync::Arc::clone(&map)));
    }
    map
}

fn collect_icon_map(
    dir: &Path,
    depth: usize,
    map: &mut std::collections::HashMap<String, PathBuf>,
) {
    if depth == 0 {
        return;
    }
    let entries = match fs::read_dir(dir) {
        Ok(entries) => entries,
        Err(_) => return,
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_icon_map(&path, depth - 1, map);
            continue;
        }
        let extension = path
            .extension()
            .map(|e| e.to_string_lossy().to_ascii_lowercase())
            .unwrap_or_default();
        if !ICON_EXTENSIONS.contains(&extension.as_str()) {
            continue;
        }
        let Some(stem) = path.file_stem() else {
            continue;
        };
        let stem = stem.to_string_lossy().to_ascii_lowercase();
        if let Some(base) = stem
            .strip_suffix("-symbolic")
            .or_else(|| stem.strip_suffix(".symbolic"))
        {
            insert_or_upgrade_icon(base.to_string(), path.clone(), map);
        }
        insert_or_upgrade_icon(stem, path, map);
    }
}

/// Look up an already-cached icon file for `class`, honoring any supported
/// image extension (`.png`, `.svg`, `.svgz`, `.xpm`).
fn find_cached_icon(class: &str) -> Option<PathBuf> {
    let raw = class.trim();
    if raw.is_empty() {
        return None;
    }
    let cache_dir = icon_cache_dir();
    let sanitized = icon_cache_path(raw);
    let base_stem = sanitized.file_stem()?.to_string_lossy().to_string();
    let mut stems = vec![base_stem.clone()];
    if let Some(stripped) = base_stem.strip_suffix(".exe") {
        if !stripped.is_empty() {
            stems.push(stripped.to_string());
        }
    } else {
        stems.push(format!("{base_stem}.exe"));
    }
    for stem in stems {
        for ext in ICON_EXTENSIONS {
            let p = cache_dir.join(format!("{stem}.{ext}"));
            if p.is_file() {
                return Some(p);
            }
        }
    }
    None
}

/// Durably copy an icon (e.g. from an ephemeral `/tmp/.mount_*` AppImage) into
/// `icon_cache_dir()`, preserving its file extension. Written atomically via a
/// sibling temp file so a crash can never leave a corrupt cache entry.
pub fn cache_icon_file(class: &str, source: &Path) -> Option<PathBuf> {
    if !source.is_file() {
        return None;
    }
    let ext = source
        .extension()
        .map(|e| e.to_string_lossy().to_ascii_lowercase())
        .filter(|e| ICON_EXTENSIONS.contains(&e.as_str()))
        .unwrap_or_else(|| "png".to_string());
    let base = icon_cache_path(class);
    let dest = base.with_extension(&ext);
    if dest.is_file() {
        return Some(dest);
    }
    if let Some(parent) = dest.parent() {
        fs::create_dir_all(parent).ok()?;
    }
    let tmp = dest.with_extension(format!("{ext}.tmp"));
    fs::copy(source, &tmp).ok()?;
    fs::rename(&tmp, &dest).ok()?;
    Some(dest)
}

/// Walk up from an executable path (e.g. `/proc/<pid>/exe`) to its mounted
/// AppImage / AppDir root, if it lives inside one.
pub fn appdir_root_from_exe(exe_path: &Path) -> Option<PathBuf> {
    let mut cur = exe_path.parent()?;
    loop {
        let name = cur
            .file_name()
            .map(|n| n.to_string_lossy())
            .unwrap_or_default();
        if name.starts_with(".mount_") || is_appdir(cur) {
            return Some(cur.to_path_buf());
        }
        cur = cur.parent()?;
    }
}

fn is_appdir(dir: &Path) -> bool {
    if !dir.is_dir() {
        return false;
    }
    if dir.join("AppRun").is_file() {
        return true;
    }
    if let Ok(entries) = fs::read_dir(dir) {
        return entries
            .flatten()
            .any(|e| e.path().extension().and_then(|x| x.to_str()) == Some("desktop"));
    }
    false
}

/// Readable mounted AppImage directories under `/tmp/.mount_*`.
pub fn mounted_appdir_roots() -> Vec<PathBuf> {
    let Ok(entries) = fs::read_dir("/tmp") else {
        return Vec::new();
    };
    let mut roots = Vec::new();
    for entry in entries.flatten() {
        let name = entry.file_name();
        if !name.to_string_lossy().starts_with(".mount_") {
            continue;
        }
        let path = entry.path();
        if path.is_dir() && fs::read_dir(&path).is_ok() {
            roots.push(path);
        }
    }
    roots
}

/// Locate the icon file shipped inside an AppDir following standard AppImage /
/// freedesktop layout (`usr/share/icons`, `usr/share/pixmaps`, root icon, `.DirIcon`).
fn find_icon_in_appdir(appdir: &Path, candidates: &[&str]) -> Option<PathBuf> {
    let icon_roots = [
        appdir.join("usr/share/icons"),
        appdir.join("usr/share/pixmaps"),
    ];
    for candidate in candidates {
        let c = candidate.trim();
        if c.is_empty() {
            continue;
        }
        if let Some(p) = find_theme_icon_in(&icon_roots, c) {
            return Some(p);
        }
        let lower = c.to_ascii_lowercase();
        for ext in ICON_EXTENSIONS {
            for name in [c, lower.as_str()] {
                let p = appdir.join(format!("{name}.{ext}"));
                if p.is_file() {
                    return Some(p);
                }
            }
        }
    }
    let dir_icon = appdir.join(".DirIcon");
    if dir_icon.is_file() {
        return Some(dir_icon);
    }
    None
}

/// Read all top-level `*.desktop` files from an AppDir using the shared parser.
fn read_appdir_desktop_entries(appdir: &Path) -> Vec<DesktopApp> {
    let Ok(entries) = fs::read_dir(appdir) else {
        return Vec::new();
    };
    let mut apps = Vec::new();
    for entry in entries.flatten() {
        let path = entry.path();
        if path.extension().and_then(|e| e.to_str()) != Some("desktop") {
            continue;
        }
        let Some(stem) = path.file_stem().and_then(|s| s.to_str()) else {
            continue;
        };
        let Ok(content) = fs::read_to_string(&path) else {
            continue;
        };
        if let Some(app) = parse_desktop_entry(&content, stem) {
            apps.push(app);
        }
    }
    apps
}

/// Resolve an unregistered AppImage / AppDir's desktop identity and cache its
/// icon durably.
///
/// When `trust_root` is `true` (because the root came directly from the window's
/// own `/proc/<pid>/exe`), the single `.desktop` entry inside that bundle is
/// accepted even if `StartupWMClass` differs from the class KWin reported. When
/// `trust_root` is `false` (scanning `/tmp/.mount_*`), an exact match against
/// `StartupWMClass`, desktop id, alias, or `Exec=` binary is required so one
/// AppImage never steals another app's icon.
pub fn resolve_appdir_identity_from_roots(
    roots: &[PathBuf],
    cls: &str,
    app: &str,
    trust_root: bool,
) -> Option<(Option<DesktopApp>, PathBuf)> {
    let cache_key = if !app.trim().is_empty() { app } else { cls };
    for root in roots {
        let entries = read_appdir_desktop_entries(root);
        let matched = if !entries.is_empty() {
            let idx = AppIdentityIndex::from_entries(entries.clone());
            idx.resolve(cls, app).cloned().or_else(|| {
                if trust_root && entries.len() == 1 {
                    Some(entries[0].clone())
                } else {
                    None
                }
            })
        } else {
            None
        };

        if matched.is_none() && !trust_root {
            continue;
        }

        let mut candidates: Vec<&str> = Vec::new();
        if let Some(ref entry) = matched {
            candidates.push(&entry.icon);
            candidates.push(&entry.desktop_id);
        }
        candidates.push(app);
        candidates.push(cls);

        if let Some(icon_src) = find_icon_in_appdir(root, &candidates) {
            let cached = cache_icon_file(cache_key, &icon_src).unwrap_or(icon_src);
            return Some((matched, cached));
        }
    }
    None
}

/// Resolve identity and durable cached icon from the window's own AppImage /
/// AppDir (via `/proc/<pid>/exe` first, then mounted `/tmp/.mount_*` roots).
pub fn resolve_appdir_identity(
    cls: &str,
    app: &str,
    pid: Option<u32>,
) -> Option<(Option<DesktopApp>, PathBuf)> {
    if let Some(p) = pid.filter(|&v| v > 0) {
        let exe_link = PathBuf::from(format!("/proc/{p}/exe"));
        if let Ok(exe_path) = fs::read_link(&exe_link) {
            if let Some(root) = appdir_root_from_exe(&exe_path) {
                if let Some(found) = resolve_appdir_identity_from_roots(&[root], cls, app, true) {
                    return Some(found);
                }
            }
        }
    }
    let mounted = mounted_appdir_roots();
    if !mounted.is_empty() {
        return resolve_appdir_identity_from_roots(&mounted, cls, app, false);
    }
    None
}

/// Find an existing icon file for `name` on disk.
/// Searches window-icons cache, bundled assets, loose user icons, pixmaps, and theme roots.
pub fn find_icon_path(name: &str) -> Option<PathBuf> {
    let clean = name.trim();
    if clean.is_empty() {
        return None;
    }
    if clean.starts_with('/') || clean.starts_with("file:") {
        let p = PathBuf::from(clean.trim_start_matches("file://"));
        if p.is_file() {
            return Some(p);
        }
    }

    let safe_stem = clean.to_ascii_lowercase();

    // 1. Check window-icons cache directly
    if let Some(p) = find_cached_icon(clean) {
        return Some(p);
    }

    // 2. Check bundled Astral Plasma icons: theme/assets/icons/<name>.svg
    for candidate in [&safe_stem, &safe_stem.replace(".desktop", "")] {
        let bundled = PathBuf::from("theme/assets/icons").join(format!("{candidate}.svg"));
        if bundled.is_file() {
            if let Ok(abs) = std::fs::canonicalize(&bundled) {
                return Some(abs);
            }
            return Some(bundled);
        }
        if let Ok(exe) = std::env::current_exe() {
            if let Some(parent) = exe.parent() {
                let p = parent
                    .join("../theme/assets/icons")
                    .join(format!("{candidate}.svg"));
                if p.is_file() {
                    if let Ok(abs) = std::fs::canonicalize(&p) {
                        return Some(abs);
                    }
                    return Some(p);
                }
            }
        }
    }

    // 3. Check loose user icons (~/.local/share/icons, ~/.icons, /usr/share/pixmaps)
    let roots = default_icon_roots();
    let exts = [".svg", ".png", ".desktop.png", ".xpm"];
    for r in &roots {
        for ext in &exts {
            let candidate = r.join(format!("{safe_stem}{ext}"));
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    // 4. Search icon themes under default_icon_roots
    if let Some(p) = find_theme_icon_in(&roots, &safe_stem) {
        return Some(p);
    }
    if let Some(stripped) = safe_stem.strip_suffix(".desktop") {
        if let Some(p) = find_theme_icon_in(&roots, stripped) {
            return Some(p);
        }
    }

    None
}

/// Icon path for a window identity, extracting the window's own icon or resolving
/// an on-disk icon file when the theme cannot draw the bare name.
pub fn resolve_window_icon(class: &str, resolved_icon: &str) -> Option<PathBuf> {
    // 1. If resolved_icon is already a valid file path, return it directly.
    let icon_clean = resolved_icon.trim();
    if icon_clean.starts_with('/') || icon_clean.starts_with("file:") {
        let p = PathBuf::from(icon_clean.trim_start_matches("file://"));
        if p.is_file() {
            return Some(p);
        }
    }

    // 2. Check window-icons cache directly (e.g. cloudmusic.exe.png, orca-ide.png)
    for candidate in [class, resolved_icon] {
        if let Some(p) = find_cached_icon(candidate) {
            return Some(p);
        }
    }

    // 3. For X11 / Wine apps publishing _NET_WM_ICON, extract it
    if should_extract_window_icon(resolved_icon) {
        if let Some(extracted) = ensure_window_icon(class) {
            return Some(extracted);
        }
    }

    // 4. Find icon file on disk for resolved_icon or class
    if let Some(path) = find_icon_path(resolved_icon).or_else(|| find_icon_path(class)) {
        return Some(path);
    }

    // 5. Fallback for unregistered Wayland AppImages / mounted bundles
    if let Some((_, path)) = resolve_appdir_identity(class, resolved_icon, None) {
        return Some(path);
    }

    None
}

/// True when the path looks like an icon file we produced.
pub fn is_extracted_icon(path: &Path) -> bool {
    path.starts_with(icon_cache_dir())
}
