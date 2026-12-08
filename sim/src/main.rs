//! N8-K5Plus Simulator
//!
//! Bindet die Zeichen-Module der Firmware unverändert ein (per `#[path]`)
//! und ersetzt nur das, was auf dem Funkgerät an der Hardware hängt:
//! `app::App` liefert feste Beispielwerte statt echter Funkdaten.
//! Jede Szene wird 160×128 gerendert und vergrößert als PNG gespeichert.
//!
//! Aufruf: `n8sim <zielordner> [faktor]`

#![allow(dead_code)]

use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;
use std::path::Path;

/// Nachbildung der benötigten Teile von `src/flash_map.rs`.
mod flash_map {
    pub const BOOT_LOGO_WIDTH: u16 = 160;
    pub struct Settings {
        pub boot_text_line1: [u8; 16],
        pub boot_text_line2: [u8; 16],
    }
}

mod drivers {
    pub mod st7735 {
        pub const WIDTH: u16 = 160;
        pub const HEIGHT: u16 = 128;
    }
}

/// Nachbildung der Typen aus `src/drivers/fd6818b.rs`.
mod device {
    pub mod radio {
        #[derive(Clone, Copy, PartialEq, Eq)]
        pub enum Power {
            Low,
            Mid,
            High,
        }
        #[derive(Clone, Copy, PartialEq, Eq)]
        pub enum Modulation {
            Fm,
            Am,
            Usb,
            Cw,
            Cwf,
        }
        #[derive(Clone, Copy, PartialEq, Eq)]
        pub enum SubAudio {
            None,
            Ctcss(u16),
            Dcs { code: u16, inverted: bool },
        }
    }
}

/// Nachbildung von `src/hal/crash.rs` (nur die Fehlerarten).
mod hal {
    pub mod crash {
        pub const KIND_FAULT: u32 = 1;
        pub const KIND_PANIC: u32 = 2;
        pub const KIND_APP: u32 = 3;
    }
}

mod app;

mod ui;

/// Die APRS-App selbst (apps/aprs), gezeichnet über eine nachgebildete App-Schnittstelle.
#[path = "../../apps/aprs/src/main.rs"]
mod aprs_app;

/// Der Spektrum-Analyzer (apps/spectrum), ebenfalls über die nachgebildete App-Schnittstelle.
#[path = "../../apps/spectrum/src/main.rs"]
mod spectrum_app;

/// Kanalverwaltung (apps/chanmgr): im Simulator mit Tastendrücken durchgespielt (Kanalliste).
#[path = "../../apps/chanmgr/src/main.rs"]
mod chanmgr_app;

mod app_host {
    use super::Frame;
    use bf5rh_abi::Api;
    use embedded_graphics::mono_font::{ascii::{FONT_5X8, FONT_6X10, FONT_9X18_BOLD}, MonoTextStyleBuilder};
    use embedded_graphics::pixelcolor::{raw::RawU16, Rgb565};
    use embedded_graphics::prelude::*;
    use embedded_graphics::primitives::{PrimitiveStyle, Rectangle};
    use embedded_graphics::text::Text;

    static mut FRAME: *mut Frame = core::ptr::null_mut();

    fn frame() -> &'static mut Frame {
        unsafe { &mut *FRAME }
    }

    /// Wie `ci_color` in src/app/overlay.rs.
    fn ci(raw: u16) -> Rgb565 {
        match raw {
            0x8410 => crate::ui::n8icons::N8_MUTED,
            0x0881 => crate::ui::n8icons::N8_NAVY,
            _ => Rgb565::from(RawU16::new(raw)),
        }
    }

    extern "C" fn fill_rect(x: i16, y: i16, w: u16, h: u16, c: u16) {
        Rectangle::new(Point::new(x as i32, y as i32), Size::new(w as u32, h as u32))
            .into_styled(PrimitiveStyle::with_fill(ci(c)))
            .draw(frame())
            .ok();
    }

    extern "C" fn draw_text(x: i16, y: i16, t: *const u8, len: u16, fg: u16, bg: u16, font: u8) -> u16 {
        let s = core::str::from_utf8(unsafe { core::slice::from_raw_parts(t, len as usize) }).unwrap_or("");
        let f = match font {
            2 => &FONT_9X18_BOLD,
            1 => &FONT_6X10,
            _ => &FONT_5X8,
        };
        let style = MonoTextStyleBuilder::new().font(f).text_color(ci(fg)).background_color(ci(bg)).build();
        Text::new(s, Point::new(x as i32, y as i32 + f.baseline as i32), style).draw(frame()).ok();
        (x as i32 + f.character_size.width as i32 * s.len() as i32) as u16
    }

    extern "C" fn blit(x: i16, y: i16, w: u16, h: u16, px: *const u16) {
        let px = unsafe { core::slice::from_raw_parts(px, w as usize * h as usize) };
        for (k, &c) in px.iter().enumerate() {
            let p = Point::new(x as i32 + (k % w as usize) as i32, y as i32 + (k / w as usize) as i32);
            Pixel(p, ci(c)).draw(frame()).ok();
        }
    }

    fn put(out: *mut u8, s: &str) -> u16 {
        unsafe { core::ptr::copy_nonoverlapping(s.as_ptr(), out, s.len()) };
        s.len() as u16
    }

    /// Wie api_fmt_u32 / api_fmt_freq in src/app/overlay.rs.
    extern "C" fn fmt_u32(v: u32, out: *mut u8) -> u16 {
        put(out, &v.to_string())
    }

    extern "C" fn fmt_freq(hz: u32, out: *mut u8) -> u16 {
        put(out, &format!("{}.{:05}", hz / 1_000_000, (hz % 1_000_000) / 10))
    }

    extern "C" fn draw_line(x0: i16, y0: i16, x1: i16, y1: i16, c: u16) {
        use embedded_graphics::primitives::Line;
        Line::new(Point::new(x0 as i32, y0 as i32), Point::new(x1 as i32, y1 as i32))
            .into_styled(PrimitiveStyle::with_stroke(ci(c), 1))
            .draw(frame())
            .ok();
    }

    extern "C" fn unused() {
        panic!("App ruft im Simulator eine Funktion ohne Nachbildung auf");
    }

    /// Api mit Zeichenfunktionen; alle übrigen Einträge zeigen auf `unused`.
    pub fn api(f: &mut Frame) -> Api {
        unsafe { FRAME = f as *mut Frame };
        const N: usize = core::mem::size_of::<Api>() / core::mem::size_of::<usize>();
        let slots = [unused as usize; N];
        let mut api: Api = unsafe { core::mem::transmute_copy(&slots) };
        api.fill_rect = fill_rect;
        api.draw_text = draw_text;
        api.blit = blit;
        api.fmt_u32 = fmt_u32;
        api.fmt_freq = fmt_freq;
        api.draw_line = draw_line;
        api.chan_read = chan_read;
        api.draw_list = draw_list;
        api
    }

    /// Kanalspeicher für die Kanalverwaltung: (Platz, 32 Byte); fehlende Plätze sind leer.
    pub static mut CHANNELS: Vec<(u16, [u8; 32])> = Vec::new();

    extern "C" fn chan_read(num: u16, out: *mut u8, len: u16) -> bool {
        let chans = unsafe { &*core::ptr::addr_of!(CHANNELS) };
        match chans.iter().find(|c| c.0 == num) {
            Some((_, b)) if len >= 32 => {
                unsafe { core::ptr::copy_nonoverlapping(b.as_ptr(), out, 32) };
                true
            }
            _ => false,
        }
    }

    /// Wie `api_draw_list` der Firmware: Zeilen ab `window_start`, gezeichnet vom Listen-Code.
    struct Buf<'a> { rows: &'a [bf5rh_abi::ListRow], start: usize, total: usize }
    impl Buf<'_> {
        fn row(&self, i: usize) -> Option<&bf5rh_abi::ListRow> {
            i.checked_sub(self.start).and_then(|k| self.rows.get(k))
        }
    }
    fn cstr(b: &[u8]) -> &str {
        let end = b.iter().position(|&c| c == 0).unwrap_or(b.len());
        core::str::from_utf8(&b[..end]).unwrap_or("")
    }
    impl crate::ui::list::ListSource for Buf<'_> {
        fn row_count(&mut self) -> usize { self.total }
        fn label(&mut self, i: usize, w: &mut dyn core::fmt::Write) {
            if let Some(r) = self.row(i) { let _ = w.write_str(cstr(&r.label)); }
        }
        fn value(&mut self, i: usize, w: &mut dyn core::fmt::Write) -> bool {
            match self.row(i) {
                Some(r) if r.has_value => { let _ = w.write_str(cstr(&r.value)); true }
                _ => false,
            }
        }
    }

    /// Zuletzt gezeichnete Liste (Fenster-Anfang, Auswahl, Anzahl, Beschriftungen) zum Prüfen.
    pub static mut LAST_LIST: (usize, usize, usize, Vec<String>) = (0, 0, 0, Vec::new());

    extern "C" fn draw_list(title: *const u8, tlen: u16, rows: *const bf5rh_abi::ListRow, n: u16,
                            start: u16, sel: u16, total: u16, arrows: bool) {
        let t = unsafe { core::slice::from_raw_parts(title, tlen as usize) };
        let rows = unsafe { core::slice::from_raw_parts(rows, n as usize) };
        let labels = rows.iter().map(|r| cstr(&r.label).to_string()).collect();
        unsafe { LAST_LIST = (start as usize, sel as usize, total as usize, labels) };
        let mut src = Buf { rows, start: start as usize, total: total as usize };
        let mut cache = crate::ui::list::Cache::new();
        crate::ui::list::draw_list(frame(), cstr(t), &mut src, sel as usize, arrows, &mut cache);
    }
}

/// Bildspeicher 160×128 wie das ST7735-Display.
struct Frame {
    px: Vec<Rgb565>,
}

impl Frame {
    const W: usize = drivers::st7735::WIDTH as usize;
    const H: usize = drivers::st7735::HEIGHT as usize;

    fn new() -> Self {
        Frame { px: vec![Rgb565::BLACK; Self::W * Self::H] }
    }

    fn save(&self, path: &Path, scale: usize) {
        let (w, h) = (Self::W * scale, Self::H * scale);
        let mut rgb = vec![0u8; w * h * 3];
        for y in 0..h {
            for x in 0..w {
                let c = self.px[(y / scale) * Self::W + x / scale];
                let i = (y * w + x) * 3;
                rgb[i] = (c.r() << 3) | (c.r() >> 2);
                rgb[i + 1] = (c.g() << 2) | (c.g() >> 4);
                rgb[i + 2] = (c.b() << 3) | (c.b() >> 2);
            }
        }
        let file = std::fs::File::create(path).expect("PNG anlegen");
        let mut enc = png::Encoder::new(std::io::BufWriter::new(file), w as u32, h as u32);
        enc.set_color(png::ColorType::Rgb);
        enc.set_depth(png::BitDepth::Eight);
        enc.write_header().unwrap().write_image_data(&rgb).unwrap();
        println!("{}", path.display());
    }
}

impl OriginDimensions for Frame {
    fn size(&self) -> Size {
        Size::new(Self::W as u32, Self::H as u32)
    }
}

impl DrawTarget for Frame {
    type Color = Rgb565;
    type Error = core::convert::Infallible;

    fn draw_iter<I>(&mut self, pixels: I) -> Result<(), Self::Error>
    where
        I: IntoIterator<Item = Pixel<Self::Color>>,
    {
        for Pixel(p, c) in pixels {
            if p.x >= 0 && p.y >= 0 && (p.x as usize) < Self::W && (p.y as usize) < Self::H {
                self.px[p.y as usize * Self::W + p.x as usize] = c;
            }
        }
        Ok(())
    }
}


fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out = Path::new(args.get(1).map(String::as_str).unwrap_or("shots"));
    let scale: usize = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(3);
    std::fs::create_dir_all(out).expect("Zielordner anlegen");

    // N8-Absturzprotokoll nach einem Neustart durch einen Fehler
    let mut f = Frame::new();
    ui::boot::draw_crash(&mut f, hal::crash::KIND_FAULT, 0x0800_4C2A, 1, 0x4829);
    f.save(&out.join("absturz.png"), scale);

    // App-Menü mit N8-Icons
    for (name, sel) in [("menue", 0usize), ("menue-einstellungen", 5)] {
        let mut f = Frame::new();
        let mut a = app::App::base();
        a.menu_index = sel;
        ui::render_menu(&mut f, &mut a);
        f.save(&out.join(format!("{name}.png")), scale);
    }
    let mut f = Frame::new();
    let mut a = app::App::base();
    a.no_apps = true;
    ui::render_menu(&mut f, &mut a);
    f.save(&out.join("menue-ohne-apps.png"), scale);

    // Einstellungen (Beispielwerte, gezeichnet mit dem Listen-Code der Firmware;
    // Kennbyte 1..=8 vorn = Gruppensymbol, "\x1f" im Titel = Hilfezeile)
    struct Rows(&'static [(&'static str, &'static str)]);
    impl ui::list::ListSource for Rows {
        fn row_count(&mut self) -> usize { self.0.len() }
        fn icon(&mut self, i: usize) -> Option<&'static ui::n8icons::Icon> {
            ui::n8icons::for_group(self.0[i].0.as_bytes()[0])
        }
        fn label(&mut self, i: usize, w: &mut dyn core::fmt::Write) {
            let l = self.0[i].0;
            let _ = w.write_str(if l.as_bytes()[0] < 9 { &l[1..] } else { l });
        }
        fn value(&mut self, i: usize, w: &mut dyn core::fmt::Write) -> bool {
            let _ = w.write_str(self.0[i].1);
            !self.0[i].1.is_empty()
        }
    }
    let shots: [(&str, &str, &'static [(&'static str, &'static str)], usize, bool); 6] = [
        ("einstellungen", "EINSTELLUNGEN\x1fZwei Frequenzen hoeren", &[
            ("\x01FUNK", ""), ("\x08TON & SUCHLAUF", ""), ("\x02DOPPELEMPFANG", ""),
            ("\x03AUDIO", ""), ("\x04ANZEIGE", ""), ("\x05TASTEN", ""), ("\x06KENNUNG (ANI)", ""),
            ("\x07SYSTEM & INFO", ""),
        ], 2, false),
        ("einstellungen-radio", "FUNK\x1fFeste Leistung (Schaetzw.)", &[
            ("01 SQL", "3"), ("02 STEP", "12.5K"), ("03 TOT", "60S"), ("04 SAVE", "ON"),
            ("05 BCL", "OFF"), ("06 TXINH", "OFF"), ("07 W/N", "NAR"), ("08 PWR", "HIGH"),
            ("09 PWR-W", "0.5W"), ("10 SHIFT", "OFF"), ("11 OFFSET", "0.000"),
        ], 8, true),
        ("einstellungen-dw", "DOPPELEMPFANG\x1fSenden: aktive Seite/A/B", &[
            ("17 TDR", "ON"), ("18 TDR-AB", "AKTIVE SEITE"),
        ], 1, false),
        ("einstellungen-audio", "AUDIO\x1fMikrofon lauter/leiser", &[
            ("19 BEEP", "ON"), ("20 VOX", "OFF"), ("21 VOXLV", "3"), ("22 VOXDLY", "1.0S"),
            ("23 RTONE", "1750HZ"), ("24 STE", "ON"), ("25 RPTRL", "0.0S"), ("26 ROGER", "OFF"),
            ("27 MICGN", "+2"),
        ], 8, true),
        ("einstellungen-tasten", "TASTEN\x1fSeitentaste 1 kurz", &[
            ("30 S1-SH", "MONITOR"), ("31 S1-LG", "FM RADIO"), ("32 S2-SH", "POWER"),
            ("33 S2-LG", "SEARCH"), ("34 BND-SH", "SCAN"), ("35 BND-LG", "LIGHT"),
        ], 0, false),
        ("einstellungen-system", "SYSTEM & INFO\x1fAkkuspannung jetzt", &[
            ("38 FLOCK", "CE HAM"), ("39 LAT", "52.52"), ("40 LON", "13.40"), ("41 BATCAL", "8.12V"),
            ("42 BOOTSND", "ON"), ("43 AKKU", "8.12V"), ("44 VER", "v0.14.1"), ("45 PLATINE", "YP07 FD6818B"),
            ("46 CHIPID", "0x4829"), ("47 RESET", ""),
        ], 5, false),
    ];
    for (name, title, rows, sel, arrows) in shots {
        let mut f = Frame::new();
        ui::render_list(&mut f, title, &mut Rows(rows), sel, arrows);
        f.save(&out.join(format!("{name}.png")), scale);
    }

    // APRS-App (Test): wartet auf Pakete / Paket dekodiert
    for (name, scene) in [("aprs-warten", 0u8), ("aprs-paket", 1), ("aprs-nf", 2)] {
        let mut f = Frame::new();
        let api = app_host::api(&mut f);
        aprs_app::sim_scene(&api, scene);
        f.save(&out.join(format!("{name}.png")), scale);
    }

    // Spektrum-Analyzer: Übersicht und Mithören
    for (name, scene) in [("spektrum", 0u8), ("spektrum-mithoeren", 1)] {
        let mut f = Frame::new();
        let api = app_host::api(&mut f);
        spectrum_app::sim_scene(&api, scene);
        f.save(&out.join(format!("{name}.png")), scale);
    }

    // Kanalliste (Kanalverwaltung): echte App, mit ▲/▼ durchgeschaltet und geprüft
    kanalliste(out, scale);

    // Bereitschaftsanzeige in verschiedenen Lagen
    for (name, scene) in app::scenes() {
        let mut f = Frame::new();
        ui::render_standby(&mut f, &scene);
        f.save(&out.join(format!("{name}.png")), scale);
    }
}

/// Spielt die Kanalverwaltung mit Tastendrücken durch: jeder belegte Kanal muss mit ▼ der Reihe
/// nach kommen (keiner übersprungen), ▲ führt zurück bis Kanal 1. Bricht sonst ab.
fn kanalliste(out: &Path, scale: usize) {
    use bf5rh_abi::AppEvent;
    const KIND_SINGLE: u8 = 2;
    const KIND_LONG: u8 = 3;
    const KIND_REPEAT: u8 = 4;
    const UP: u8 = 14;
    const DOWN: u8 = 15;
    fn chan(hz: u32, name: &str) -> [u8; 32] {
        let mut b = [0u8; 32];
        let d = hz / 10;
        let bcd = |v: u32| (((v / 10) << 4) | (v % 10)) as u8;
        let f = [bcd(d % 100), bcd(d / 100 % 100), bcd(d / 10_000 % 100), bcd(d / 1_000_000)];
        b[0..4].copy_from_slice(&f);
        b[4..8].copy_from_slice(&f);
        b[8..12].fill(0);
        b[12] = 0x1f;
        b[15] = 0x40;
        for (i, c) in name.bytes().take(12).enumerate() { b[20 + i] = c; }
        b
    }
    // Plätze mit Lücken, Platz 0 = Kanal 1 (wie im Kanal-Editor)
    let names: [(u16, u32, &str); 14] = [
        (0, 145_500_000, "S20 ANRUF"), (1, 145_600_000, "DB0BLN"), (2, 438_825_000, "DB0TVM"),
        (4, 145_225_000, "S9"), (5, 433_500_000, "U280"), (9, 446_006_250, "PMR 1"),
        (10, 446_018_750, "PMR 2"), (11, 446_031_250, "PMR 3"), (12, 446_043_750, ""),
        (13, 145_787_500, "DB0SPR"), (20, 439_200_000, "DB0ZB"), (21, 144_800_000, "APRS"),
        (500, 145_350_000, ""), (999, 145_475_000, "LETZTER"),
    ];
    unsafe {
        let c = &mut *core::ptr::addr_of_mut!(app_host::CHANNELS);
        c.clear();
        for (n, hz, name) in names { c.push((n, chan(hz, name))); }
    }
    let mut f = Frame::new();
    let api = app_host::api(&mut f);
    let entry = chanmgr_app::app_entry;
    entry(&api, AppEvent::Enter);
    let sel = |api: &bf5rh_abi::Api| {
        entry(api, AppEvent::Draw);
        let l = unsafe { &*core::ptr::addr_of!(app_host::LAST_LIST) };
        let label = l.3.get(l.1 - l.0).cloned().unwrap_or_default();
        (l.1, label)
    };
    let total = names.len();
    let (i0, l0) = sel(&api);
    assert!(i0 == 0 && l0.starts_with("001 S20"), "Start nicht auf Kanal 1: {l0}");
    f.save(&out.join("kanalliste.png"), scale);
    // ▼ kurz, lang (1 s) und im Dauerlauf: immer genau ein Eintrag weiter
    let kinds = [KIND_SINGLE, KIND_LONG, KIND_REPEAT];
    for step in 1..total {
        entry(&api, AppEvent::Key { id: DOWN, kind: kinds[step % 3] });
        let (i, l) = sel(&api);
        let want = format!("{:03}", names[step].0 + 1);
        assert!(i == step && l.starts_with(&want), "▼ Schritt {step}: {i} {l} (erwartet {want})");
    }
    f.save(&out.join("kanalliste-ende.png"), scale);
    entry(&api, AppEvent::Key { id: DOWN, kind: KIND_SINGLE });
    assert_eq!(sel(&api).1, "+ NEW");
    for step in (0..total).rev() {
        entry(&api, AppEvent::Key { id: UP, kind: KIND_REPEAT });
        let (i, l) = sel(&api);
        assert!(i == step, "▲ zurück: {i} {l}");
    }
    assert!(sel(&api).1.starts_with("001 S20"), "▲ erreicht Kanal 1 nicht");
    println!("Kanalliste: {total} Kanäle mit ▲/▼ lückenlos durchgeschaltet, Kanal 1 erreichbar");
}
