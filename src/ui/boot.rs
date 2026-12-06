use super::{n8icons, TextBuf, SCREEN_H, SCREEN_W};
use crate::flash_map::{self, Settings};
use core::fmt::Write as _;
use embedded_graphics::draw_target::DrawTarget;
use embedded_graphics::mono_font::{
    ascii::{FONT_6X10, FONT_9X18},
    MonoTextStyle,
};
use embedded_graphics::pixelcolor::{raw::RawU16, Rgb565};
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
const GAUGE_WARN: Rgb565 = Rgb565::new(31, 50, 0);
const GAUGE_LOW: Rgb565 = Rgb565::new(31, 8, 4);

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

fn ascii_line(raw: &[u8; 16]) -> &str {
    let end = raw
        .iter()
        .position(|&b| b == 0x00 || b == 0xFF)
        .unwrap_or(raw.len());
    core::str::from_utf8(&raw[..end]).unwrap_or("")
}

fn text_lines(settings: &Settings) -> (&str, &str) {
    let l1 = ascii_line(&settings.boot_text_line1);
    let l2 = ascii_line(&settings.boot_text_line2);
    if l1.is_empty() && l2.is_empty() {
        ("DIE N8SCHICHT", "73 - N8-K5PLUS")
    } else {
        (l1, l2)
    }
}

/// N8-Funkdisplay: Kopfzeile, „Display“ mit Modell, Akku und Version, Fußzeile.
/// Der Aufbau folgt dem Funkdisplay des N8 Clients (Feldname klein links, Wert groß rechts).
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

fn draw_battery<D>(lcd: &mut D, voltage_cv: u16, bars: u8)
where
    D: DrawTarget<Color = Rgb565>,
{
    let mut line: TextBuf<8> = TextBuf::new();
    crate::ui::dec(&mut line, voltage_cv as u32 / 100, 0);
    line.write_str(".").ok();
    crate::ui::dec(&mut line, voltage_cv as u32 % 100, 2);
    line.write_str("V").ok();
    let bars = bars.min(4) as i32;
    let color = match bars {
        0 | 1 => GAUGE_LOW,
        2 => GAUGE_WARN,
        _ => GAUGE_OK,
    };
    draw_row(lcd, 1, "AKKU", line.as_str(), color);

    // kleines Akku-Symbol zwischen Feldname und Wert
    let x = PANEL_X + 6 + 5 * SMALL_W;
    let y = PANEL_Y + ROW_H + 10;
    fill(lcd, x, y, 22, 10, LABEL);
    fill(lcd, x + 1, y + 1, 20, 8, PANEL_BG);
    fill(lcd, x + 22, y + 3, 2, 4, LABEL);
    for i in 0..bars {
        fill(lcd, x + 2 + i * 5, y + 2, 4, 6, color);
    }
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

#[inline(never)]
pub fn draw_message<D>(
    lcd: &mut D,
    settings: &Settings,
    voltage_cv: u16,
    bars: u8,
    chip_id: u16,
) where
    D: DrawTarget<Color = Rgb565>,
{
    let (l1, l2) = text_lines(settings);
    clear(lcd);
    draw_header(lcd, l1);
    draw_panel(lcd);
    draw_row(lcd, 0, "MODELL", "K5PLUS", FG);
    draw_battery(lcd, voltage_cv, bars);
    let ver = crate::app::FIRMWARE_VERSION;
    let ver = &ver[ver.len().saturating_sub(9)..];
    draw_row(lcd, 2, "VERSION", ver, ACCENT);
    draw_footer(lcd, l2, chip_id);
}

pub const LOGO_CHUNK_ROWS: u16 = 4;
pub const LOGO_CHUNK_BYTES: usize =
    flash_map::BOOT_LOGO_WIDTH as usize * LOGO_CHUNK_ROWS as usize * 2;

pub fn draw_logo_chunk<D>(lcd: &mut D, y0: u16, chunk: &[u8])
where
    D: DrawTarget<Color = Rgb565>,
{
    let area = Rectangle::new(
        Point::new(0, y0 as i32),
        Size::new(flash_map::BOOT_LOGO_WIDTH as u32, LOGO_CHUNK_ROWS as u32),
    );
    let pixels = chunk
        .chunks_exact(2)
        .map(|b| Rgb565::from(RawU16::new(u16::from_le_bytes([b[0], b[1]]))));
    lcd.fill_contiguous(&area, pixels).ok();
}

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
