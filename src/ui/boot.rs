//! N8-Absturzprotokoll (wie beim N8-GD-88). Den Startbildschirm gibt es seit 0.12.0 nicht mehr.
use super::{n8icons, TextBuf, SCREEN_H, SCREEN_W};
use core::fmt::Write as _;
use embedded_graphics::draw_target::DrawTarget;
use embedded_graphics::mono_font::{
    ascii::{FONT_6X10, FONT_9X18_BOLD},
    MonoFont, MonoTextStyle,
};
use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;
use embedded_graphics::primitives::{PrimitiveStyle, Rectangle};
use embedded_graphics::text::Text;

const BG: Rgb565 = n8icons::N8_BG;
const FG: Rgb565 = Rgb565::WHITE;
const ALERT: Rgb565 = Rgb565::new(31, 8, 4);
const AMBER: Rgb565 = Rgb565::new(31, 53, 1);
const DIM: Rgb565 = n8icons::N8_MUTED;

#[cfg(feature = "nrf")]
const BOARD: &str = "NRF ";
#[cfg(not(feature = "nrf"))]
const BOARD: &str = "YP07 ";

pub fn clear<D>(lcd: &mut D)
where
    D: DrawTarget<Color = Rgb565>,
{
    Rectangle::new(Point::zero(), Size::new(SCREEN_W as u32, SCREEN_H as u32))
        .into_styled(PrimitiveStyle::with_fill(BG))
        .draw(lcd)
        .ok();
}

fn line<D>(lcd: &mut D, s: &str, font: &MonoFont, y: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    Text::new(s, Point::new(6, y), MonoTextStyle::new(font, color)).draw(lcd).ok();
}

/// Nach einem Neustart durch einen Fehler einmal zeigen, was passiert ist – zum Abfotografieren.
#[inline(never)]
pub fn draw_crash<D>(lcd: &mut D, kind: u32, addr: u32, count: u32, chip_id: u16)
where
    D: DrawTarget<Color = Rgb565>,
{
    clear(lcd);
    n8icons::draw_mark(lcd, 4, 3);
    line(lcd, "NEUSTART NACH FEHLER", &FONT_6X10, 26, AMBER);
    n8icons::gradient(lcd, 0, 30, SCREEN_W, 1);
    let what = match kind {
        crate::hal::crash::KIND_FAULT => "HARDFAULT",
        crate::hal::crash::KIND_PANIC => "PANIK",
        _ => "APP",
    };
    line(lcd, what, &FONT_9X18_BOLD, 52, ALERT);
    let mut v: TextBuf<24> = TextBuf::new();
    if kind != crate::hal::crash::KIND_APP {
        v.write_str("ADRESSE ").ok();
        crate::ui::num(&mut v, addr, 8, b'0', 16);
    } else {
        v.write_str("ZEILE ").ok();
        crate::ui::dec(&mut v, addr, 0);
    }
    line(lcd, v.as_str(), &FONT_6X10, 72, FG);
    let mut v: TextBuf<24> = TextBuf::new();
    v.write_str("VERSION ").ok();
    v.write_str(crate::app::FIRMWARE_VERSION).ok();
    line(lcd, v.as_str(), &FONT_6X10, 88, n8icons::N8_SKY);
    let mut v: TextBuf<24> = TextBuf::new();
    v.write_str("FEHLER NR. ").ok();
    crate::ui::dec(&mut v, count, 0);
    line(lcd, v.as_str(), &FONT_6X10, 104, AMBER);
    let mut v: TextBuf<24> = TextBuf::new();
    v.write_str(BOARD).ok();
    crate::ui::num(&mut v, chip_id as u32, 4, b'0', 16);
    line(lcd, v.as_str(), &FONT_6X10, 120, DIM);
}
