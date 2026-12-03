//! Echte Zeichen-Module der Firmware plus die Helfer aus `src/ui/mod.rs`.
use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;
use embedded_graphics::primitives::{PrimitiveStyle, Rectangle};

#[path = "../../../src/ui/textnum.rs"]
mod textnum;
pub use textnum::{dec, num, sdec};
#[path = "../../../src/ui/boot.rs"]
pub mod boot;
#[path = "../../../src/ui/icons.rs"]
mod icons;
#[path = "../../../src/ui/launcher.rs"]
mod launcher;
#[path = "../../../src/ui/list.rs"]
pub mod list;
#[path = "../../../src/ui/n8icons.rs"]
pub mod n8icons;
#[path = "../../../src/ui/standby.rs"]
pub mod standby;

/// Zeichnet die Bereitschaftsanzeige einmal komplett (leerer Zwischenspeicher).
pub fn render_standby<D>(lcd: &mut D, app: &crate::app::App)
where
    D: DrawTarget<Color = Rgb565>,
{
    let mut cache = standby::Cache::new();
    standby::draw_standby(lcd, app, &mut cache);
}

/// Zeichnet das App-Menü (Launcher) einmal komplett.
pub fn render_menu<D>(lcd: &mut D, app: &mut crate::app::App)
where
    D: DrawTarget<Color = Rgb565>,
{
    let mut cache = list::Cache::new();
    launcher::draw_app_menu(lcd, app, &mut cache);
}

/// Zeichnet eine beliebige Liste mit dem Listen-Code der Firmware.
pub fn render_list<D>(lcd: &mut D, title: &str, src: &mut dyn list::ListSource, sel: usize, arrows: bool)
where
    D: DrawTarget<Color = Rgb565>,
{
    let mut cache = list::Cache::new();
    list::draw_list(lcd, title, src, sel, arrows, &mut cache);
}

pub(crate) const SCREEN_W: i32 = crate::drivers::st7735::WIDTH as i32;
pub(crate) const SCREEN_H: i32 = crate::drivers::st7735::HEIGHT as i32;

pub(crate) fn clear_strip<D>(lcd: &mut D, y: i32, h: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    Rectangle::new(Point::new(0, y), Size::new(SCREEN_W as u32, h as u32))
        .into_styled(PrimitiveStyle::with_fill(Rgb565::BLACK))
        .draw(lcd)
        .ok();
}

/// Wie `TextBuf` in `src/ui/mod.rs`.
#[derive(Clone, Copy, PartialEq)]
pub struct TextBuf<const N: usize> {
    buf: [u8; N],
    len: usize,
}

impl<const N: usize> TextBuf<N> {
    pub fn new() -> Self {
        TextBuf { buf: [0; N], len: 0 }
    }
    pub fn as_str(&self) -> &str {
        core::str::from_utf8(&self.buf[..self.len]).unwrap_or("")
    }
}

impl<const N: usize> core::fmt::Write for TextBuf<N> {
    fn write_str(&mut self, s: &str) -> core::fmt::Result {
        let bytes = s.as_bytes();
        let n = bytes.len().min(N - self.len);
        self.buf[self.len..self.len + n].copy_from_slice(&bytes[..n]);
        self.len += n;
        Ok(())
    }
}
