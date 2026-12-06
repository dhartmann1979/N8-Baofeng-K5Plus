use super::{n8icons, TextBuf, SCREEN_H, SCREEN_W};
use core::fmt::Write as _;
use embedded_graphics::draw_target::DrawTarget;
use embedded_graphics::mono_font::{
    ascii::{FONT_6X10, FONT_9X18},
    MonoTextStyle,
};
use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;
use embedded_graphics::primitives::{PrimitiveStyle, Rectangle};
use embedded_graphics::text::Text;

const BG: Rgb565 = n8icons::N8_BG;
const FG: Rgb565 = Rgb565::WHITE;
/// Header band + "N8" wordmark – N8schicht-Blau #0A84FF.
const ACCENT: Rgb565 = Rgb565::new(1, 33, 31);
const HEADER_BG: Rgb565 = n8icons::N8_NAVY;
/// Second custom line – N8schicht-Gelb #FFD60A.
const AMBER: Rgb565 = Rgb565::new(31, 53, 1);
/// Footer text.
const DIM: Rgb565 = n8icons::N8_MUTED;
/// Hairlines flanking the footer and the second custom line.
const HAIR: Rgb565 = n8icons::N8_RIM;
const GAUGE_OK: Rgb565 = Rgb565::new(0, 55, 6);
const GAUGE_LOW: Rgb565 = Rgb565::new(31, 8, 4);
const PANEL_BG: Rgb565 = Rgb565::new(2, 6, 8);
const LABEL: Rgb565 = n8icons::N8_MUTED;
const PANEL_X: i32 = 4;
const PANEL_Y: i32 = 20;
const PANEL_W: i32 = SCREEN_W - 8;
const PANEL_H: i32 = 86;
const ROW_H: i32 = 28;
const VALUE_R: i32 = PANEL_X + PANEL_W - 6;
#[cfg(feature = "nrf")]
const BOARD: &str = "NRF";
#[cfg(not(feature = "nrf"))]
const BOARD: &str = "YP07";

const BIG_W: i32 = FONT_9X18.character_size.width as i32;
const SMALL_W: i32 = FONT_6X10.character_size.width as i32;

fn fill<D>(lcd: &mut D, x: i32, y: i32, w: i32, h: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    if w <= 0 || h <= 0 {
        return;
    }
    Rectangle::new(Point::new(x, y), Size::new(w as u32, h as u32))
        .into_styled(PrimitiveStyle::with_fill(color))
        .draw(lcd)
        .ok();
}

pub fn clear<D>(lcd: &mut D)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 0, 0, SCREEN_W, SCREEN_H, BG);
}

fn text_big<D>(lcd: &mut D, s: &str, x: i32, baseline: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    Text::new(
        s,
        Point::new(x, baseline),
        MonoTextStyle::new(&FONT_9X18, color),
    )
    .draw(lcd)
    .ok();
}

fn text_small<D>(lcd: &mut D, s: &str, x: i32, baseline: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    Text::new(
        s,
        Point::new(x, baseline),
        MonoTextStyle::new(&FONT_6X10, color),
    )
    .draw(lcd)
    .ok();
}

fn draw_header<D>(lcd: &mut D, line1: &str)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 0, 0, SCREEN_W, 16, HEADER_BG);
    n8icons::gradient(lcd, 0, 16, SCREEN_W, 1);
    // CI-Wortmarke: „N“ weiß, „8“ Mond-Gelb
    text_small(lcd, "N", 6, 11, FG);
    text_small(lcd, "8", 6 + SMALL_W, 11, AMBER);
    text_small(lcd, line1, 6 + 3 * SMALL_W, 11, FG);
    // „Betriebsbereit“-Lampe rechts oben
    fill(lcd, SCREEN_W - 12, 5, 6, 6, GAUGE_OK);
}

fn draw_panel<D>(lcd: &mut D)
where
    D: DrawTarget<Color = Rgb565>,
{
    n8icons::gradient(lcd, PANEL_X, PANEL_Y, PANEL_W, PANEL_H);
    fill(lcd, PANEL_X + 1, PANEL_Y + 1, PANEL_W - 2, PANEL_H - 2, PANEL_BG);
    // abgerundete Ecken
    for (x, y) in [
        (PANEL_X, PANEL_Y),
        (PANEL_X + PANEL_W - 1, PANEL_Y),
        (PANEL_X, PANEL_Y + PANEL_H - 1),
        (PANEL_X + PANEL_W - 1, PANEL_Y + PANEL_H - 1),
    ] {
        fill(lcd, x, y, 1, 1, BG);
    }
    for i in 1..3 {
        fill(lcd, PANEL_X + 6, PANEL_Y + i * ROW_H + 1, PANEL_W - 12, 1, HAIR);
    }
}

/// Eine Zeile im Display: Feldname klein links, Wert groß rechtsbündig.
fn draw_row<D>(lcd: &mut D, row: i32, label: &str, value: &str, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let base = PANEL_Y + row * ROW_H + 20;
    text_small(lcd, label, PANEL_X + 6, base - 2, LABEL);
    text_big(lcd, value, VALUE_R - value.len() as i32 * BIG_W, base, color);
}

fn draw_footer<D>(lcd: &mut D, line2: &str, chip_id: u16)
where
    D: DrawTarget<Color = Rgb565>,
{
    let mut chip: TextBuf<12> = TextBuf::new();
    chip.write_str(BOARD).ok();
    chip.write_str(" ").ok();
    crate::ui::num(&mut chip, chip_id as u32, 4, b'0', 16);
    let chip = chip.as_str();
    // eigener Text darf die Platinen-Angabe nicht überdecken
    let max = ((SCREEN_W - 18) / SMALL_W) as usize - chip.len();
    let line2 = line2.get(..max.min(line2.len())).unwrap_or(line2);
    text_small(lcd, line2, 6, FOOTER_BASELINE, AMBER);
    text_small(lcd, chip, SCREEN_W - 6 - chip.len() as i32 * SMALL_W, FOOTER_BASELINE, DIM);
}

const FOOTER_BASELINE: i32 = 121;

/// N8-Absturzprotokoll (wie beim N8-GD-88): nach einem Neustart durch einen Fehler einmal
/// zeigen, was passiert ist – zum Abfotografieren für eine Rückmeldung.
#[inline(never)]
pub fn draw_crash<D>(lcd: &mut D, kind: u32, addr: u32, count: u32, chip_id: u16)
where
    D: DrawTarget<Color = Rgb565>,
{
    clear(lcd);
    draw_header(lcd, "NEUSTART NACH FEHLER");
    draw_panel(lcd);
    let (what, at) = match kind {
        crate::hal::crash::KIND_FAULT => ("HARDFAULT", "ADRESSE"),
        crate::hal::crash::KIND_PANIC => ("PANIK", "ADRESSE"),
        _ => ("APP", "ZEILE"),
    };
    draw_row(lcd, 0, "FEHLER", what, GAUGE_LOW);
    let mut v: TextBuf<10> = TextBuf::new();
    if kind != crate::hal::crash::KIND_APP {
        crate::ui::num(&mut v, addr, 8, b'0', 16);
    } else {
        crate::ui::dec(&mut v, addr, 0);
    }
    draw_row(lcd, 1, at, v.as_str(), FG);
    let ver = crate::app::FIRMWARE_VERSION;
    draw_row(lcd, 2, "VERSION", &ver[ver.len().saturating_sub(9)..], ACCENT);
    let mut n: TextBuf<16> = TextBuf::new();
    n.write_str("FEHLER NR. ").ok();
    crate::ui::dec(&mut n, count, 0);
    draw_footer(lcd, n.as_str(), chip_id);
}
