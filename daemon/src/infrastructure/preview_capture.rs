use crate::domain::branding;
use image::codecs::png::{CompressionType, FilterType, PngEncoder};
use std::collections::HashMap;
use std::fs;
use std::io::Read;
use std::os::fd::FromRawFd;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use zbus::zvariant::{OwnedFd, Value};
use zbus::Connection;

/// Ceiling for thumbnail height. Captures fit INSIDE
/// (`target_width` x `MAX_THUMB_HEIGHT`) with the aspect ratio preserved; it
/// bounds file size and grid footprint, it never stretches content.
pub const MAX_THUMB_HEIGHT: u32 = 260;

pub fn generate_desktop_entry(exe_path: &Path) -> String {
    format!(
        "[Desktop Entry]\nVersion=1.5\nType=Application\nNoDisplay=true\nName={}\nExec={}\nX-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2,org.kde.kwin.Screenshot\nX-KDE-Wayland-Interfaces=org_kde_plasma_window_management,zkde_screencast_unstable_v1\n",
        branding::APP_NAME,
        exe_path.display()
    )
}

pub fn get_default_applications_dir() -> PathBuf {
    branding::applications_dir()
}

pub fn install_desktop_entry_with_notification(
    custom_dir: Option<&Path>,
    custom_exe: Option<&Path>,
) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
    let app_dir = custom_dir
        .map(Path::to_path_buf)
        .unwrap_or_else(get_default_applications_dir);

    let exe_path = match custom_exe {
        Some(p) => p.to_path_buf(),
        None => std::env::current_exe().unwrap_or_else(|_| PathBuf::from("astral-plasma")),
    };

    let canonical_exe = exe_path.canonicalize().unwrap_or(exe_path);
    let desktop_path = app_dir.join(format!("{}.desktop", branding::APP_ID));
    let expected_content = generate_desktop_entry(&canonical_exe);

    if desktop_path.exists() {
        if let Ok(existing) = fs::read_to_string(&desktop_path) {
            if existing == expected_content {
                return Ok(false);
            }
        }
    }

    fs::create_dir_all(&app_dir)?;
    fs::write(&desktop_path, &expected_content)?;

    eprintln!(
        "[{}] Notice: Registered KWin screenshot authorization entry: {}",
        branding::APP_NAME,
        desktop_path.display()
    );

    // Notify user via desktop notification (only for KWin where authorization is required)
    if custom_dir.is_none()
        && !branding::test_mode()
        && crate::infrastructure::desktop_factory::detect_compositor()
            == crate::infrastructure::desktop_factory::CompositorKind::KWin
    {
        let _ = std::process::Command::new("notify-send")
            .args(&[
                "-a",
                "Astral Plasma",
                "-i",
                "security-high",
                "Astral Plasma Authorization",
                "Registered KWin screenshot authorization for live window previews. It will be removed automatically when Astral Plasma stops.",
            ])
            .spawn();

        let _ = std::process::Command::new("kbuildsycoca6").output();
    }

    Ok(true)
}

pub fn remove_desktop_entry(
    custom_dir: Option<&Path>,
) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
    let app_dir = custom_dir
        .map(Path::to_path_buf)
        .unwrap_or_else(get_default_applications_dir);

    let target_astral = app_dir.join(format!("{}.desktop", branding::APP_ID));

    let mut removed = false;

    if target_astral.exists() {
        if fs::remove_file(&target_astral).is_ok() {
            eprintln!(
                "[{}] Notice: Removed KWin screenshot authorization entry: {}",
                branding::APP_NAME,
                target_astral.display()
            );
            removed = true;
        }
    }

    if removed
        && custom_dir.is_none()
        && !branding::test_mode()
        && crate::infrastructure::desktop_factory::detect_compositor()
            == crate::infrastructure::desktop_factory::CompositorKind::KWin
    {
        let _ = std::process::Command::new("kbuildsycoca6").output();
    }

    Ok(removed)
}

pub fn get_target_path(win_uuid: &str, slot: &str) -> String {
    let clean_uuid = win_uuid.trim_matches(|c| c == '{' || c == '}');
    branding::tmp_file(&format!("preview_{}_{}.png", clean_uuid, slot))
        .to_string_lossy()
        .to_string()
}

pub fn get_next_slot(win_uuid: &str) -> &'static str {
    let p0 = get_target_path(win_uuid, "0");
    let p1 = get_target_path(win_uuid, "1");

    let m0 = fs::metadata(&p0).ok().and_then(|m| m.modified().ok());
    let m1 = fs::metadata(&p1).ok().and_then(|m| m.modified().ok());

    match (m0, m1) {
        (None, _) => "0",
        (Some(_), None) => "1",
        (Some(t0), Some(t1)) => {
            if t0 <= t1 {
                "0"
            } else {
                "1"
            }
        }
    }
}

pub fn get_existing_preview(win_uuid: &str) -> Option<String> {
    let clean_uuid = win_uuid.trim_matches(|c| c == '{' || c == '}');
    let p0 = get_target_path(clean_uuid, "0");
    let p1 = get_target_path(clean_uuid, "1");

    let m0 = fs::metadata(&p0).ok().and_then(|m| m.modified().ok());
    let m1 = fs::metadata(&p1).ok().and_then(|m| m.modified().ok());

    match (m0, m1) {
        (None, None) => None,
        (Some(_), None) => Some(p0),
        (None, Some(_)) => Some(p1),
        (Some(t0), Some(t1)) => {
            if t0 >= t1 {
                Some(p0)
            } else {
                Some(p1)
            }
        }
    }
}

/// Pixel layouts produced by KWin's `org.kde.KWin.ScreenShot2` `CaptureWindow`
/// (`QImage::Format` enum values in the `format` reply key).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PixelFormat {
    Bgrx,
    Bgra,
    BgraPremultiplied,
    Rgb24,
    Rgbx,
    Rgba,
    RgbaPremultiplied,
    Bgr24,
}

impl PixelFormat {
    /// Maps a Qt `QImage::Format` integer from `ScreenShot2` metadata to a `PixelFormat`.
    pub fn from_qimage_format(fmt: u32) -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        match fmt {
            4 => Ok(Self::Bgrx),              // QImage::Format_RGB32
            5 => Ok(Self::Bgra),              // QImage::Format_ARGB32
            6 => Ok(Self::BgraPremultiplied), // QImage::Format_ARGB32_Premultiplied
            13 => Ok(Self::Rgb24),            // QImage::Format_RGB888
            16 => Ok(Self::Rgbx),             // QImage::Format_RGBX8888
            17 => Ok(Self::Rgba),             // QImage::Format_RGBA8888
            18 => Ok(Self::RgbaPremultiplied), // QImage::Format_RGBA8888_Premultiplied
            29 => Ok(Self::Bgr24),            // QImage::Format_BGR888
            _ => Err(format!("Unsupported KWin ScreenShot2 QImage::Format: {}", fmt).into()),
        }
    }

    pub const fn bytes_per_pixel(self) -> usize {
        match self {
            Self::Rgb24 | Self::Bgr24 => 3,
            Self::Bgrx
            | Self::Bgra
            | Self::BgraPremultiplied
            | Self::Rgbx
            | Self::Rgba
            | Self::RgbaPremultiplied => 4,
        }
    }

    fn decode_rgba(self, px: &[u8]) -> [u8; 4] {
        match self {
            // Qt's *32 formats are host-endian 0xAARRGGBB words.
            Self::Bgrx | Self::Bgra | Self::BgraPremultiplied => {
                let word = u32::from_ne_bytes([px[0], px[1], px[2], px[3]]);
                let r = ((word >> 16) & 0xff) as u8;
                let g = ((word >> 8) & 0xff) as u8;
                let b = (word & 0xff) as u8;
                let a = if self == Self::Bgrx {
                    255
                } else {
                    ((word >> 24) & 0xff) as u8
                };
                if self == Self::BgraPremultiplied {
                    [
                        unpremultiply(r, a),
                        unpremultiply(g, a),
                        unpremultiply(b, a),
                        a,
                    ]
                } else {
                    [r, g, b, a]
                }
            }
            // Qt's *8888 formats are byte-ordered [R, G, B, A] regardless of endianness.
            Self::Rgbx => [px[0], px[1], px[2], 255],
            Self::Rgba => [px[0], px[1], px[2], px[3]],
            Self::RgbaPremultiplied => {
                let a = px[3];
                [
                    unpremultiply(px[0], a),
                    unpremultiply(px[1], a),
                    unpremultiply(px[2], a),
                    a,
                ]
            }
            Self::Rgb24 => [px[0], px[1], px[2], 255],
            Self::Bgr24 => [px[2], px[1], px[0], 255],
        }
    }
}

fn unpremultiply(c: u8, a: u8) -> u8 {
    if a == 0 {
        0
    } else if a == 255 {
        c
    } else {
        (((c as u16) * 255 + (a as u16) / 2) / (a as u16)).min(255) as u8
    }
}

fn extract_u32(reply: &HashMap<String, zbus::zvariant::OwnedValue>, key: &str) -> Option<u32> {
    use std::ops::Deref;
    reply.get(key).and_then(|v| match v.deref() {
        Value::I32(i) => u32::try_from(*i).ok(),
        Value::U32(u) => Some(*u),
        _ => None,
    })
}

/// Scales and encodes a raw KWin pixel buffer in `format` into a straight-RGBA PNG.
pub fn process_raw_to_png(
    raw: &[u8],
    width: u32,
    height: u32,
    stride: u32,
    format: PixelFormat,
    target_width: u32,
) -> Result<Vec<u8>, Box<dyn std::error::Error + Send + Sync>> {
    if width == 0 || height == 0 || target_width == 0 {
        return Err("Invalid image dimensions".into());
    }

    // Fit INSIDE (target_width x MAX_THUMB_HEIGHT), aspect preserved. The box
    // is a ceiling, never a mould: locking the width and clamping the height
    // squashed portrait/square/strip windows into the box and baked a wrong
    // aspect ratio into the file, which the overview grid then displayed as
    // distorted content. When height binds, the WIDTH shrinks instead.
    let scale_w = target_width as f64 / width as f64;
    let scale_h = MAX_THUMB_HEIGHT as f64 / height as f64;
    let scale = scale_w.min(scale_h);
    let tw = (((width as f64) * scale).round() as u32).clamp(1, target_width);
    let th = (((height as f64) * scale).round() as u32).max(1);
    let bpp = format.bytes_per_pixel();
    let mut rgba_img = image::RgbaImage::new(tw, th);

    for y in 0..th {
        let src_y = ((y as u64 * height as u64) / th as u64).min((height - 1) as u64) as u32;
        let row_offset = (src_y * stride) as usize;
        for x in 0..tw {
            let src_x = ((x as u64 * width as u64) / tw as u64).min((width - 1) as u64) as u32;
            let px_offset = row_offset + (src_x as usize) * bpp;
            if px_offset + bpp <= raw.len() {
                rgba_img.put_pixel(x, y, image::Rgba(format.decode_rgba(&raw[px_offset..px_offset + bpp])));
            }
        }
    }

    let mut png_bytes = Vec::new();
    let encoder =
        PngEncoder::new_with_quality(&mut png_bytes, CompressionType::Fast, FilterType::NoFilter);
    rgba_img.write_with_encoder(encoder)?;
    Ok(png_bytes)
}

pub fn process_bgra_to_png(
    raw: &[u8],
    width: u32,
    height: u32,
    stride: u32,
    target_width: u32,
) -> Result<Vec<u8>, Box<dyn std::error::Error + Send + Sync>> {
    process_raw_to_png(raw, width, height, stride, PixelFormat::Bgra, target_width)
}

async fn do_capture(
    proxy: &zbus::Proxy<'_>,
    clean_uuid: &str,
    options: &HashMap<String, Value<'_>>,
) -> Result<
    (HashMap<String, zbus::zvariant::OwnedValue>, Vec<u8>),
    Box<dyn std::error::Error + Send + Sync>,
> {
    let mut fds = [0i32; 2];
    unsafe {
        if libc::pipe(fds.as_mut_ptr()) != 0 {
            return Err("Failed to create pipe for screenshot".into());
        }
    }
    let mut read_file = unsafe { fs::File::from_raw_fd(fds[0]) };
    let write_owned = unsafe { std::os::fd::OwnedFd::from_raw_fd(fds[1]) };
    let zbus_fd = OwnedFd::from(write_owned);

    let reply: HashMap<String, zbus::zvariant::OwnedValue> = proxy
        .call("CaptureWindow", &(clean_uuid, options, zbus_fd))
        .await?;

    let mut raw_data = Vec::new();
    read_file.read_to_end(&mut raw_data)?;
    Ok((reply, raw_data))
}

pub async fn capture_window_with_proxy(
    proxy: &zbus::Proxy<'_>,
    win_uuid: &str,
    target_width: u32,
    slot: Option<&str>,
) -> Result<String, Box<dyn std::error::Error + Send + Sync>> {
    let clean_uuid = win_uuid.trim_matches(|c| c == '{' || c == '}');
    let effective_slot = match slot {
        Some(s) if !s.is_empty() => s,
        _ => get_next_slot(clean_uuid),
    };

    let options: HashMap<String, Value> = HashMap::new();

    let (reply, raw_data) = match do_capture(proxy, clean_uuid, &options).await {
        Ok(res) => res,
        Err(e) => {
            let err_str = e.to_string();
            if err_str.contains("NoAuthorized") || err_str.contains("not authorized") {
                // Re-register desktop entry and retry once
                let _ = install_desktop_entry_with_notification(None, None);
                if !branding::test_mode() {
                    let _ = std::process::Command::new("kbuildsycoca6").output();
                }
                do_capture(proxy, clean_uuid, &options).await?
            } else {
                return Err(e);
            }
        }
    };

    if raw_data.is_empty() {
        return Err("No pixel data received from KWin".into());
    }

    let width = extract_u32(&reply, "width").unwrap_or(0);
    let height = extract_u32(&reply, "height").unwrap_or(0);
    let format = extract_u32(&reply, "format")
        .map(PixelFormat::from_qimage_format)
        .transpose()?
        .unwrap_or(PixelFormat::BgraPremultiplied);
    let stride = extract_u32(&reply, "stride").unwrap_or(width * format.bytes_per_pixel() as u32);

    let png_bytes = process_raw_to_png(&raw_data, width, height, stride, format, target_width)?;
    let out_path = get_target_path(clean_uuid, effective_slot);
    let tmp_path = format!("{}.tmp.{}", out_path, std::process::id());
    fs::write(&tmp_path, png_bytes)?;
    fs::rename(&tmp_path, &out_path)?;

    Ok(out_path)
}

pub async fn capture_window(
    win_uuid: &str,
    target_width: u32,
    slot: Option<&str>,
) -> Result<String, Box<dyn std::error::Error + Send + Sync>> {
    if crate::infrastructure::desktop_factory::detect_compositor()
        != crate::infrastructure::desktop_factory::CompositorKind::KWin
    {
        return Err("Live window capture via ScreenShot2 is only supported under KWin compositor (Hyprland uses internal ScreencopyView)".into());
    }

    // Preemptively ensure desktop entry is registered
    let _ = install_desktop_entry_with_notification(None, None);

    let connection = Connection::session().await?;

    let proxy = zbus::Proxy::new(
        &connection,
        "org.kde.KWin",
        "/org/kde/KWin/ScreenShot2",
        "org.kde.KWin.ScreenShot2",
    )
    .await?;

    capture_window_with_proxy(&proxy, win_uuid, target_width, slot).await
}

pub async fn capture_windows_batch(
    window_ids: &[String],
    target_width: u32,
) -> Result<Vec<(String, String)>, Box<dyn std::error::Error + Send + Sync>> {
    if crate::infrastructure::desktop_factory::detect_compositor()
        != crate::infrastructure::desktop_factory::CompositorKind::KWin
    {
        return Err("Batch window capture via ScreenShot2 is only supported under KWin compositor (Hyprland uses internal ScreencopyView)".into());
    }

    let _ = install_desktop_entry_with_notification(None, None);

    let connection = Connection::session().await?;
    let proxy = Arc::new(
        zbus::Proxy::new(
            &connection,
            "org.kde.KWin",
            "/org/kde/KWin/ScreenShot2",
            "org.kde.KWin.ScreenShot2",
        )
        .await?,
    );

    let semaphore = Arc::new(tokio::sync::Semaphore::new(6));
    let mut tasks = Vec::new();

    for wid in window_ids {
        let clean_wid = wid.trim_matches(|c| c == '{' || c == '}').to_string();
        if clean_wid.is_empty() {
            continue;
        }
        let proxy = Arc::clone(&proxy);
        let sem = Arc::clone(&semaphore);

        tasks.push(tokio::spawn(async move {
            let _permit = match sem.acquire().await {
                Ok(p) => p,
                Err(_) => return None,
            };
            match capture_window_with_proxy(&proxy, &clean_wid, target_width, None).await {
                Ok(path) => {
                    println!("ready:{}:{}", clean_wid, path);
                    use std::io::Write;
                    let _ = std::io::stdout().flush();
                    Some((clean_wid, path))
                }
                Err(e) => {
                    eprintln!("[preview-batch] capture failed for {}: {}", clean_wid, e);
                    None
                }
            }
        }));
    }

    let mut results = Vec::new();
    for task in tasks {
        if let Ok(Some(pair)) = task.await {
            results.push(pair);
        }
    }

    Ok(results)
}
