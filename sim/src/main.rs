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

    // App-Menü mit N8-Icons
    for (name, sel) in [("menue", 1usize), ("menue-einstellungen", 6)] {
        let mut f = Frame::new();
        let mut a = app::App::base();
        a.menu_index = sel;
        ui::render_menu(&mut f, &mut a);
        f.save(&out.join(format!("{name}.png")), scale);
    }

    // Einstellungsliste (Beispielwerte, gezeichnet mit dem Listen-Code der Firmware)
    struct Rows(&'static [(&'static str, &'static str)]);
    impl ui::list::ListSource for Rows {
        fn row_count(&mut self) -> usize { self.0.len() }
        fn label(&mut self, i: usize, w: &mut dyn core::fmt::Write) { let _ = w.write_str(self.0[i].0); }
        fn value(&mut self, i: usize, w: &mut dyn core::fmt::Write) -> bool { let _ = w.write_str(self.0[i].1); true }
    }
    let mut f = Frame::new();
    let mut rows = Rows(&[
        ("SQL", "3"), ("STEP", "12.5K"), ("TOT", "60S"), ("TDR", "OFF"),
        ("SAVE", "ON"), ("BCL", "OFF"), ("TXINH", "ON"), ("W/N", "NAR"),
    ]);
    ui::render_list(&mut f, "RADIO", &mut rows, 6, true);
    f.save(&out.join("einstellungen-radio.png"), scale);

    // Bereitschaftsanzeige in verschiedenen Lagen
    for (name, scene) in app::scenes() {
        let mut f = Frame::new();
        ui::render_standby(&mut f, &scene);
        f.save(&out.join(format!("{name}.png")), scale);
    }
}
