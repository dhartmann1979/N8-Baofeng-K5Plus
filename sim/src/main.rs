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

fn line16(s: &str) -> [u8; 16] {
    let mut b = [0u8; 16];
    let n = s.len().min(16);
    b[..n].copy_from_slice(&s.as_bytes()[..n]);
    b
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out = Path::new(args.get(1).map(String::as_str).unwrap_or("shots"));
    let scale: usize = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(3);
    std::fs::create_dir_all(out).expect("Zielordner anlegen");

    // Startbildschirm: Standardtext und eigener Text
    let mut f = Frame::new();
    let empty = flash_map::Settings { boot_text_line1: [0; 16], boot_text_line2: [0; 16] };
    ui::boot::draw_message(&mut f, &empty, 812, 4, 0x4829);
    f.save(&out.join("start.png"), scale);

    let mut f = Frame::new();
    let own = flash_map::Settings {
        boot_text_line1: line16("DL1ABC"),
        boot_text_line2: line16("DANIEL - JO31"),
    };
    ui::boot::draw_message(&mut f, &own, 771, 3, 0x4829);
    f.save(&out.join("start-eigener-text.png"), scale);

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
            ("\x07SYSTEM", ""),
        ], 2, false),
        ("einstellungen-radio", "FUNK\x1fFeste Leistung (Schaetzw.)", &[
            ("01 SQL", "3"), ("02 STEP", "12.5K"), ("03 TOT", "60S"), ("04 SAVE", "ON"),
            ("05 BCL", "OFF"), ("06 TXINH", "OFF"), ("07 W/N", "NAR"), ("08 PWR", "HIGH"),
            ("09 PWR-W", "0.5W"), ("10 SHIFT", "OFF"), ("11 OFFSET", "0.000"),
        ], 8, true),
        ("einstellungen-dw", "DOPPELEMPFANG\x1fSenden: aktive Seite/A/B", &[
            ("18 TDR", "ON"), ("19 TDR-AB", "AKTIVE SEITE"),
        ], 1, false),
        ("einstellungen-audio", "AUDIO\x1fMikrofon lauter/leiser", &[
            ("20 BEEP", "ON"), ("21 VOX", "OFF"), ("22 VOXLV", "3"), ("23 VOXDLY", "1.0S"),
            ("24 RTONE", "1750HZ"), ("25 STE", "ON"), ("26 RPTRL", "0.0S"), ("27 ROGER", "OFF"),
            ("28 MICGN", "+2"),
        ], 8, true),
        ("einstellungen-tasten", "TASTEN\x1fSeitentaste 1 kurz", &[
            ("31 S1-SH", "MONITOR"), ("32 S1-LG", "FM RADIO"), ("33 S2-SH", "POWER"),
            ("34 S2-LG", "SEARCH"), ("35 BND-SH", "SCAN"), ("36 BND-LG", "LIGHT"),
        ], 0, false),
        ("einstellungen-system", "SYSTEM\x1fSendebereich (CE HAM)", &[
            ("39 FLOCK", "CE HAM"), ("40 LAT", "52.52"), ("41 LON", "13.40"), ("42 BATCAL", "0"),
            ("43 BOOTSCR", "MSG"), ("44 BOOTSND", "ON"), ("45 VER", "N8-K5PLUS"), ("46 CHIPID", "0x4829"),
            ("47 RESET", ""),
        ], 0, false),
    ];
    for (name, title, rows, sel, arrows) in shots {
        let mut f = Frame::new();
        ui::render_list(&mut f, title, &mut Rows(rows), sel, arrows);
        f.save(&out.join(format!("{name}.png")), scale);
    }

    // Bereitschaftsanzeige in verschiedenen Lagen
    for (name, scene) in app::scenes() {
        let mut f = Frame::new();
        ui::render_standby(&mut f, &scene);
        f.save(&out.join(format!("{name}.png")), scale);
    }
}
