//! Bereitschaftsanzeige im Stil des N8-GD-88 (seit 0.12.0): oben groß der gewählte Kanal
//! (Kennung, Kanal und Name, Frequenz, FM/NFM, Leistung, S-Meter mit Skala S1–S9+40),
//! darunter schlank der zweite Kanal mit eigenem S-Meter, unten das letzte Signal und die
//! Tastenzeile. Gezeichnet wird nur, was sich ändert.

use super::{icons, n8icons, TextBuf, SCREEN_H, SCREEN_W};
use crate::app;
use crate::device::radio::{Modulation, Power, SubAudio};
use core::fmt::Write as _;
use embedded_graphics::mono_font::{
    ascii::{FONT_5X8, FONT_6X10, FONT_9X18_BOLD},
    MonoFont, MonoTextStyle,
};
use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;
use embedded_graphics::primitives::{PrimitiveStyle, Rectangle};
use embedded_graphics::text::Text;

const BG: Rgb565 = n8icons::N8_BG;
const FG: Rgb565 = Rgb565::WHITE;
/// N8schicht-Blau #0A84FF.
const ACCENT: Rgb565 = Rgb565::new(1, 33, 31);
const SKY: Rgb565 = n8icons::N8_SKY;
/// Statuszeile wie beim N8-GD-88: N8-Himmelblau mit schwarzer Schrift
const STATUS_BG: Rgb565 = n8icons::N8_SKY;
const STATUS_FG: Rgb565 = Rgb565::BLACK;
const AMBER: Rgb565 = Rgb565::new(31, 50, 0);
const ALERT: Rgb565 = Rgb565::new(31, 8, 4);
const GREEN: Rgb565 = Rgb565::new(0, 55, 6);
const DIM: Rgb565 = n8icons::N8_MUTED;
const HAIR: Rgb565 = n8icons::N8_RIM;
const CHIP_BG: Rgb565 = n8icons::N8_RIM;
const SOFT_BG: Rgb565 = n8icons::N8_NAVY;

const RIGHT_MARGIN: i32 = 2;
const STATUS_HEIGHT: i32 = 12;
const TINY_W: i32 = FONT_5X8.character_size.width as i32;
const SMALL_W: i32 = FONT_6X10.character_size.width as i32;
const BIG_W: i32 = FONT_9X18_BOLD.character_size.width as i32;

// großer Kanal (der gewählte)
const BIG_TOP: i32 = 15;
const LABEL_X: i32 = 16;
const BIG_FREQ_TOP: i32 = BIG_TOP + 13;
/// Frequenz groß, links bündig wie beim N8-GD-88 (dahinter „MHz“ und die Ablage)
const FREQ_X: i32 = 14;
const FREQ_RIGHT: i32 = FREQ_X + 7 * BIG_W + 2 * SMALL_W;
const CHIP_TOP: i32 = BIG_FREQ_TOP + 19;
const SCALE_BASE: i32 = CHIP_TOP + 19;
const BAR_TOP: i32 = SCALE_BASE + 2;
const BAR_H: i32 = 8;
/// dBm-Wert rechts in der Skalenzeile
const DBM_X: i32 = 108;
const BIG_BOTTOM: i32 = BAR_TOP + BAR_H + 1;
// schlanker Kanal (der andere)
const SMALL_TOP: i32 = BIG_BOTTOM + 2;
const SMALL_BAR_TOP: i32 = SMALL_TOP + 13;
const SMALL_BAR_H: i32 = 6;
const SMALL_BOTTOM: i32 = SMALL_BAR_TOP + SMALL_BAR_H + 1;
// unten: letztes Signal und Tastenzeile
const LAST_TOP: i32 = SMALL_BOTTOM + 2;
const SOFT_TOP: i32 = SCREEN_H - 11;

// S-Meter: 13 Segmente S1…S9, +10…+40 dB
const SEGS: u8 = 13;
const BAR_X: i32 = 14;
const PITCH: i32 = 8;
const SMALL_PITCH: i32 = 5;

#[derive(Clone, Copy, PartialEq)]
pub(super) struct Snapshot {
    is_transmitting: bool,
    receiving: bool,
    power_save: bool,
    dual_standby: bool,
    vox: bool,
    key_locked: bool,
    master_index: usize,
    dtmf_dial_active: bool,
    dtmf_dial_len: usize,
    channel_input_len: usize,
    freq_input_len: usize,
    tx_prohibited: bool,
    no_channels_notice: bool,
    sides: [SideSnapshot; 2],
}

#[derive(Clone, Copy, PartialEq)]
struct SideSnapshot {
    freq_hz: u32,
    is_channel_mode: bool,
    channel_num: u16,
    modulation: Modulation,
    power: Power,
    subaudio_tx: SubAudio,
    subaudio_rx: SubAudio,
    offset_hz: u32,
    freq_dir: u8,
    wide_band: bool,
    reversed: bool,
}

/// Was ein S-Meter zeigt
#[derive(Clone, Copy, PartialEq)]
struct Meter {
    tx: bool,
    /// false = noch kein Signal auf diesem Kanal
    valid: bool,
    /// true = Signal jetzt (Rauschsperre offen), false = gehaltener Spitzenwert (grau)
    live: bool,
    /// leuchtende Segmente (beim Senden: Mikrofonpegel)
    level: u8,
    dbm: i16,
}

/// S-Stufe wie am Original-Meter: S0 (≤ -141 dBm) … S9 (-93 dBm), 6 dB je Stufe,
/// darüber dB über S9. Liefert (S-Zahl, dB über S9, Segmente).
fn s_scale(dbm: i32) -> (u8, i32, u8) {
    let pos = (-dbm).clamp(53, 141);
    let s = if pos >= 141 { 0 } else { (1 + (141 - pos) / 6).min(9) as u8 };
    let over = (93 - pos).max(0);
    let level = if over >= 10 { 9 + (over / 10).min(4) as u8 } else { s };
    (s, over, level)
}

/// Zustand der Kennung (A/B): 0 Ruhe, 1 Empfang, 2 Senden
type Badge = u8;

#[derive(Clone, Copy, PartialEq)]
struct Last {
    tx: bool,
    live: bool,
    side: u8,
    dbm: i32,
    fade: u8,
    dial: usize,
}

pub(super) struct Cache {
    structural: Option<Snapshot>,
    battery: Option<(u8, u16)>,
    tx_elapsed: Option<u32>,
    badge: [Option<Badge>; 2],
    meter: [Option<Meter>; 2],
    /// Spitzenwert des letzten Durchgangs je Seite (grau gehalten)
    held: [Option<Meter>; 2],
    last: Option<Last>,
}

impl Cache {
    pub fn new() -> Self {
        Cache {
            structural: None,
            battery: None,
            tx_elapsed: None,
            badge: [None; 2],
            meter: [None; 2],
            held: [None; 2],
            last: None,
        }
    }
}

impl Snapshot {
    fn overlay_active(&self) -> bool {
        self.tx_prohibited || self.no_channels_notice
    }

    fn flags(&self) -> (bool, bool, bool, bool, bool, bool) {
        (
            self.is_transmitting,
            self.receiving,
            self.power_save,
            self.dual_standby,
            self.vox,
            self.key_locked,
        )
    }

    fn capture(app: &app::App) -> Self {
        let is_transmitting = app.is_transmitting();
        let master_index = app.master_index();
        let side = |i: usize| -> SideSnapshot {
            let freq_hz = if is_transmitting && i == master_index {
                app.side_tx_freq_hz(i)
            } else {
                app.side_freq_hz(i)
            };
            SideSnapshot {
                freq_hz,
                is_channel_mode: app.side_is_channel_mode(i),
                channel_num: app.side_channel_num(i),
                modulation: app.side_modulation(i),
                power: app.side_power(i),
                subaudio_tx: app.side_subaudio_tx(i),
                subaudio_rx: app.side_subaudio_rx(i),
                offset_hz: app.side_offset_hz(i),
                freq_dir: app.side_freq_dir(i),
                wide_band: app.side_wide_band(i),
                reversed: app.side_reversed(i),
            }
        };
        Snapshot {
            is_transmitting,
            receiving: app.is_monitor() || app.rssi_open(),
            power_save: app.power_save_active(),
            dual_standby: app.dual_standby_enabled(),
            vox: app.vox_enabled(),
            key_locked: app.is_key_locked(),
            master_index,
            dtmf_dial_active: app.dtmf_dial_active(),
            dtmf_dial_len: app.dtmf_dial_len(),
            channel_input_len: app.channel_input_len(),
            freq_input_len: app.freq_input_len(),
            tx_prohibited: app.tx_prohibited(),
            no_channels_notice: app.no_channels_notice(),
            sides: [side(0), side(1)],
        }
    }
}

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

fn text<D>(lcd: &mut D, s: &str, font: &MonoFont, x: i32, baseline: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    Text::new(s, Point::new(x, baseline), MonoTextStyle::new(font, color))
        .draw(lcd)
        .ok();
}

fn text_right<D>(lcd: &mut D, s: &str, font: &MonoFont, right: i32, baseline: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let w = s.len() as i32 * font.character_size.width as i32;
    text(lcd, s, font, right - w, baseline, color);
}

/// Oberkante des großen bzw. schlanken Bereichs
fn is_big(app: &app::App, i: usize) -> bool {
    i == app.master_index()
}

fn full_redraw<D>(lcd: &mut D, app: &app::App)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 0, 0, SCREEN_W, SCREEN_H, BG);
    fill(lcd, 0, 0, SCREEN_W, STATUS_HEIGHT, STATUS_BG);
    n8icons::gradient(lcd, 0, STATUS_HEIGHT, SCREEN_W, 1);
    fill(lcd, 2, BIG_BOTTOM + 1, SCREEN_W - 4, 1, HAIR);
    fill(lcd, 2, SMALL_BOTTOM + 1, SCREEN_W - 4, 1, HAIR);
    // Tastenzeile wie beim N8-GD-88
    fill(lcd, 0, SOFT_TOP, SCREEN_W, SCREEN_H - SOFT_TOP, SOFT_BG);
    text(lcd, "MENU Menue", &FONT_5X8, 3, SOFT_TOP + 8, DIM);
    text_right(lcd, "A/B Wechsel", &FONT_5X8, SCREEN_W - 3, SOFT_TOP + 8, DIM);
    draw_scale(lcd);

    draw_flags(lcd, app);
    for i in 0..2 {
        draw_side(lcd, app, i);
    }

}

pub fn draw_standby<D>(lcd: &mut D, app: &app::App, cache: &mut Cache)
where
    D: DrawTarget<Color = Rgb565>,
{
    let snap = Snapshot::capture(app);

    let overlay_active = snap.overlay_active();
    let prev_overlay_active = cache.structural.as_ref().is_some_and(|p| p.overlay_active());
    let overlay_content_changed = cache.structural.as_ref().map_or(true, |p| {
        p.tx_prohibited != snap.tx_prohibited || p.no_channels_notice != snap.no_channels_notice
    });
    let first_frame = cache.structural.is_none();
    let master_changed = cache.structural.as_ref().is_some_and(|p| p.master_index != snap.master_index);

    let did_full_redraw = if overlay_active {
        first_frame || !prev_overlay_active || overlay_content_changed
    } else {
        first_frame || prev_overlay_active || master_changed
    };

    if did_full_redraw {
        full_redraw(lcd, app);
        cache.badge = [None; 2];
        cache.meter = [None; 2];
        cache.last = None;
    } else if !overlay_active {
        let prev = cache.structural.as_ref().unwrap(); // Some, since !first_frame here
        if prev.flags() != snap.flags() {
            draw_flags(lcd, app);
        }
        if snap.is_transmitting {
            let secs = app.tx_elapsed_seconds();
            if cache.tx_elapsed != Some(secs) {
                cache.tx_elapsed = Some(secs);
                draw_flags(lcd, app);
            }
        } else {
            cache.tx_elapsed = None;
        }
        let inputs_changed = (prev.channel_input_len, prev.freq_input_len, prev.is_transmitting)
            != (snap.channel_input_len, snap.freq_input_len, snap.is_transmitting);
        // Bandbreite und Leistung des aktiven Kanals stehen in der Statuszeile
        if prev.sides[snap.master_index] != snap.sides[snap.master_index] {
            draw_flags(lcd, app);
        }
        for i in 0..2usize {
            if prev.sides[i] != snap.sides[i] || (is_big(app, i) && inputs_changed) {
                draw_side(lcd, app, i);
                cache.badge[i] = None;
            }
        }
    }
    cache.structural = Some(snap);
    if overlay_active && !did_full_redraw {
        return;
    }

    draw_battery(lcd, app, &mut cache.battery, did_full_redraw);
    for i in 0..2usize {
        let b = badge_state(app, i);
        if cache.badge[i] != Some(b) {
            cache.badge[i] = Some(b);
            draw_badge(lcd, app, i, b);
        }
        let m = meter_of(app, i, &mut cache.held);
        if cache.meter[i] != Some(m) {
            draw_meter(lcd, i == app.master_index(), m, cache.meter[i]);
            cache.meter[i] = Some(m);
        }
    }
    let l = last_of(app);
    if cache.last != Some(l) {
        cache.last = Some(l);
        draw_last(lcd, app, l);
    }
    // Hinweiskarte zuletzt, damit sie über der fertigen Anzeige liegt
    if overlay_active {
        if app.tx_prohibited() {
            draw_overlay(lcd, "SENDEN GESPERRT", ALERT);
        } else {
            draw_overlay(lcd, "KEINE KANAELE", AMBER);
        }
    }
}

// Kanalbereiche

fn badge_state(app: &app::App, i: usize) -> Badge {
    if app.is_transmitting() && i == app.master_index() {
        2
    } else if i == app.watching_index() && (app.is_monitor() || app.rssi_open()) {
        1
    } else {
        0
    }
}

/// Kennung A/B links: N8-Blau (gewählt), grün beim Empfang, rot beim Senden
fn draw_badge<D>(lcd: &mut D, app: &app::App, i: usize, b: Badge)
where
    D: DrawTarget<Color = Rgb565>,
{
    let big = is_big(app, i);
    let (bg, fg) = match b {
        2 => (ALERT, FG),
        1 => (GREEN, STATUS_FG),
        _ if big => (SKY, STATUS_FG),
        _ => (CHIP_BG, FG),
    };
    let top = if big { BIG_TOP } else { SMALL_TOP };
    fill(lcd, 1, top, 11, 11, bg);
    text(lcd, if i == 0 { "A" } else { "B" }, &FONT_6X10, 4, top + 9, fg);
}

/// Anfang eines Namens, ohne ein Mehrbyte-Zeichen zu zerschneiden (sonst Panik → Neustart)
fn head(s: &str, max: usize) -> &str {
    let mut n = s.len().min(max);
    while !s.is_char_boundary(n) {
        n -= 1;
    }
    &s[..n]
}

fn draw_side<D>(lcd: &mut D, app: &app::App, i: usize)
where
    D: DrawTarget<Color = Rgb565>,
{
    if is_big(app, i) {
        draw_big(lcd, app, i);
    } else {
        draw_small(lcd, app, i);
    }
}

fn channel_label(app: &app::App, i: usize) -> TextBuf<8> {
    let mut label: TextBuf<8> = TextBuf::new();
    if app.side_is_channel_mode(i) {
        label.write_str("M").ok();
        crate::ui::dec(&mut label, app.side_channel_num(i) as u32, 3);
    } else {
        label.write_str("VFO").ok();
    }
    label
}

fn shown_freq(app: &app::App, i: usize) -> u32 {
    if app.is_transmitting() && i == app.master_index() {
        app.side_tx_freq_hz(i)
    } else {
        app.side_freq_hz(i)
    }
}

/// Bandbreite wie gewünscht als FM/NFM (AM/USB bleiben)
fn mode_label(app: &app::App, i: usize) -> &'static str {
    match app.side_modulation(i) {
        Modulation::Fm if app.side_wide_band(i) => "FM",
        Modulation::Fm => "NFM",
        Modulation::Am => "AM",
        Modulation::Usb => "USB",
        _ => "CW",
    }
}

fn power_chip(app: &app::App, i: usize) -> (&'static str, Rgb565) {
    match app.fixed_power_label() {
        Some(w) => (w, ACCENT),
        None => match app.side_power(i) {
            Power::Low => ("LOW", GREEN),
            Power::Mid => ("MID", AMBER),
            Power::High => ("HIGH", ALERT),
        },
    }
}

/// Chip wie beim N8-GD-88 (Ton, Umkehr, Leistung); liefert das nächste x
fn chip<D>(lcd: &mut D, label: &str, x: i32, bg: Rgb565, fg: Rgb565) -> i32
where
    D: DrawTarget<Color = Rgb565>,
{
    if label.is_empty() {
        return x;
    }
    let w = label.len() as i32 * SMALL_W + 4;
    fill(lcd, x, CHIP_TOP, w, 11, bg);
    text(lcd, label, &FONT_6X10, x + 2, CHIP_TOP + 9, fg);
    x + w + 3
}

fn draw_big<D>(lcd: &mut D, app: &app::App, i: usize)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 13, BIG_TOP, SCREEN_W - 13, CHIP_TOP + 11 - BIG_TOP, BG);
    let baseline = BIG_TOP + 9;
    if app.channel_input_len() > 0 {
        draw_channel_number_input(lcd, app, baseline);
    } else {
        text(lcd, channel_label(app, i).as_str(), &FONT_6X10, LABEL_X, baseline, SKY);
        let name = app.side_name_str(i);
        if app.side_is_channel_mode(i) && !name.is_empty() {
            text(lcd, head(name, 18), &FONT_6X10, LABEL_X + 5 * SMALL_W, baseline, FG);
        }
    }

    // Frequenz groß und fett, dahinter MHz und die Ablage (+600k)
    let base = BIG_FREQ_TOP + FONT_9X18_BOLD.baseline as i32;
    let fg = if app.is_transmitting() { ALERT } else { FG };
    if app.freq_input_len() > 0 {
        draw_freq_input(lcd, app, base);
    } else {
        draw_frequency_at(lcd, shown_freq(app, i), FREQ_RIGHT, base, fg);
        text(lcd, "MHz", &FONT_5X8, FREQ_RIGHT + 3, base, DIM);
    }
    let off = app.side_offset_hz(i);
    if off != 0 && app.side_freq_dir(i) != 0 {
        let mut o: TextBuf<8> = TextBuf::new();
        o.write_str(if app.side_freq_dir(i) == 1 { "+" } else { "-" }).ok();
        if off < 1_000_000 {
            crate::ui::dec(&mut o, off / 1000, 0);
            o.write_str("k").ok();
        } else {
            crate::ui::dec(&mut o, off / 1_000_000, 0);
            o.write_str(".").ok();
            crate::ui::dec(&mut o, off / 100_000 % 10, 0);
            o.write_str("M").ok();
        }
        text_right(lcd, o.as_str(), &FONT_6X10, SCREEN_W - RIGHT_MARGIN, base, AMBER);
    }

    // Chips: Ton, Umkehr, Bandbreite, Leistung des Kanals
    let mut x = FREQ_X;
    x = chip(lcd, tone_mode_label(app.side_subaudio_tx(i), app.side_subaudio_rx(i)), x, CHIP_BG, SKY);
    if app.side_reversed(i) {
        x = chip(lcd, "R", x, AMBER, BG);
    }
    x = chip(lcd, mode_label(app, i), x, CHIP_BG, FG);
    let (p, bg) = power_chip(app, i);
    chip(lcd, p, x, bg, BG);
}

fn draw_small<D>(lcd: &mut D, app: &app::App, i: usize)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 13, SMALL_TOP, SCREEN_W - 13, 12, BG);
    let baseline = SMALL_TOP + 9;
    text(lcd, channel_label(app, i).as_str(), &FONT_6X10, 15, baseline, DIM);
    let name = app.side_name_str(i);
    if app.side_is_channel_mode(i) && !name.is_empty() {
        text(lcd, head(name, 8), &FONT_6X10, 42, baseline, FG);
    }
    let f = shown_freq(app, i);
    let mut line: TextBuf<12> = TextBuf::new();
    crate::ui::num(&mut line, f / 1_000_000, 3, b' ', 10);
    line.write_str(".").ok();
    crate::ui::dec(&mut line, (f % 1_000_000) / 10, 5);
    text_right(lcd, line.as_str(), &FONT_6X10, SCREEN_W - RIGHT_MARGIN, baseline, FG);
}

// S-Meter

/// S-Meter je Kanal wie beim N8-GD-88: Es misst nur, solange auf diesem Kanal ein Signal da ist
/// (Rauschsperre offen) – sonst würde es dauernd das Grundrauschen zeigen. Danach bleibt der
/// Spitzenwert des letzten Durchgangs grau stehen, bis wieder ein Signal kommt.
fn meter_of(app: &app::App, i: usize, held: &mut [Option<Meter>; 2]) -> Meter {
    if app.is_transmitting() && i == app.master_index() {
        let level = ((app.mic_level() as u16 * SEGS as u16 + 127) / 255).min(SEGS as u16) as u8;
        return Meter { tx: true, valid: true, live: true, level, dbm: 0 };
    }
    let open = app.rssi_open() || app.is_monitor();
    if i == app.watching_index() && !app.is_transmitting() && open {
        let dbm = app.rssi_dbm().clamp(-160, 0) as i16;
        let m = Meter { tx: false, valid: true, live: true, level: s_scale(dbm as i32).2, dbm };
        // Spitzenwert dieses Durchgangs merken (ein neuer Durchgang beginnt frisch)
        held[i] = match held[i] {
            Some(h) if h.live && h.dbm >= dbm => Some(h),
            _ => Some(m),
        };
        return m;
    }
    match held[i] {
        Some(h) => {
            let h = Meter { live: false, ..h };
            held[i] = Some(h);
            h
        }
        // nach Menü oder App: letztes Signal aus dem Kern übernehmen
        None => match app.last_signal_peak() {
            Some((side, dbm)) if side == i => {
                let dbm = dbm.clamp(-160, 0);
                let h = Meter { tx: false, valid: true, live: false, level: s_scale(dbm).2, dbm: dbm as i16 };
                held[i] = Some(h);
                h
            }
            _ => Meter { tx: false, valid: false, live: false, level: 0, dbm: 0 },
        },
    }
}

fn seg_color(k: u8) -> Rgb565 {
    if k < 9 {
        GREEN
    } else if k < 11 {
        AMBER
    } else {
        ALERT
    }
}

/// Skala über dem großen S-Meter: 1 3 5 7 9 +20 (rechts daneben der dBm-Wert)
fn draw_scale<D>(lcd: &mut D)
where
    D: DrawTarget<Color = Rgb565>,
{
    for (k, l) in [(0, "1"), (2, "3"), (4, "5"), (6, "7"), (8, "9"), (10, "+20")] {
        let cx = BAR_X + k * PITCH + 3;
        let w = l.len() as i32 * TINY_W;
        text(lcd, l, &FONT_5X8, cx - w / 2, SCALE_BASE, if k < 9 { DIM } else { ALERT });
    }
}

fn draw_meter<D>(lcd: &mut D, big: bool, m: Meter, prev: Option<Meter>)
where
    D: DrawTarget<Color = Rgb565>,
{
    let (top, h, pitch, font) = if big {
        (BAR_TOP, BAR_H, PITCH, &FONT_6X10)
    } else {
        (SMALL_BAR_TOP, SMALL_BAR_H, SMALL_PITCH, &FONT_5X8)
    };
    // Kennung links: S (Empfang) oder M (Mikrofon beim Senden)
    if prev.map_or(true, |p| p.tx != m.tx) {
        let (bg, fg) = if m.tx { (ALERT, FG) } else if big { (SKY, STATUS_FG) } else { (CHIP_BG, FG) };
        fill(lcd, 1, top, 11, h, bg);
        text(lcd, if m.tx { "M" } else { "S" }, &FONT_5X8, 4, top + h - 1, fg);
    }
    // nur die Segmente, die sich ändern
    let old = prev.filter(|p| p.tx == m.tx && p.live == m.live).map_or(u8::MAX, |p| p.level);
    for k in 0..SEGS {
        let on = k < m.level;
        if old != u8::MAX && on == (k < old) {
            continue;
        }
        let c = if !on { HAIR } else if m.tx { ALERT } else if !m.live { DIM } else { seg_color(k) };
        fill(lcd, BAR_X + k as i32 * pitch, top, pitch - 1, h, c);
    }
    // Wert rechts: S0…S9, S9+22 und dBm, beim Senden TX, ohne Messwert --
    let mut v: TextBuf<16> = TextBuf::new();
    let mut d: TextBuf<8> = TextBuf::new();
    if m.tx {
        v.write_str("TX").ok();
    } else if !m.valid {
        v.write_str("--").ok();
    } else {
        let (sn, over, _) = s_scale(m.dbm as i32);
        v.write_str("S").ok();
        crate::ui::dec(&mut v, sn as u32, 0);
        if over > 0 {
            v.write_str("+").ok();
            crate::ui::dec(&mut v, over as u32, 0);
        }
        crate::ui::sdec(&mut d, m.dbm as i32);
        d.write_str("dBm").ok();
    }
    let color = if m.tx { ALERT } else if !m.valid || !m.live { DIM } else { FG };
    let x = BAR_X + SEGS as i32 * pitch + 1;
    if big {
        fill(lcd, x, top - 2, SCREEN_W - x, h + 2, BG);
        text_right(lcd, v.as_str(), font, SCREEN_W - RIGHT_MARGIN, top + h - 1, color);
        // dBm in der Skalenzeile rechts
        fill(lcd, DBM_X, SCALE_BASE - 7, SCREEN_W - DBM_X, 8, BG);
        text_right(lcd, d.as_str(), &FONT_5X8, SCREEN_W - RIGHT_MARGIN, SCALE_BASE, ACCENT);
    } else {
        if !d.as_str().is_empty() {
            v.write_str(" ").ok();
            v.write_str(d.as_str()).ok();
        }
        fill(lcd, x, top - 2, SCREEN_W - x, h + 2, BG);
        text_right(lcd, v.as_str(), font, SCREEN_W - RIGHT_MARGIN, top + h, color);
    }
}

// letztes Signal

fn last_of(app: &app::App) -> Last {
    let dial = if app.dtmf_dial_active() { app.dtmf_dial_len() + 1 } else { 0 };
    let tx = app.is_transmitting();
    let live = !tx && app.audio_open();
    let (side, dbm) = if live {
        (app.watching_index() as u8, app.rssi_dbm())
    } else {
        app.last_signal_peak().map_or((u8::MAX, 0), |(s, d)| (s as u8, d))
    };
    Last { tx, live, side: if tx { app.master_index() as u8 } else { side }, dbm, fade: app.last_signal_fade(), dial }
}

fn draw_last<D>(lcd: &mut D, app: &app::App, l: Last)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 0, LAST_TOP, SCREEN_W, SOFT_TOP - LAST_TOP, BG);
    let base = LAST_TOP + 12;
    if l.dial > 0 {
        draw_dtmf_dial_input(lcd, app, base);
        return;
    }
    let ab = if l.side == 0 { "A" } else { "B" };
    let mut line: TextBuf<24> = TextBuf::new();
    let color = if l.tx {
        line.write_str("Senden auf ").ok();
        line.write_str(ab).ok();
        ALERT
    } else if l.side == u8::MAX {
        line.write_str("Noch kein Signal").ok();
        DIM
    } else {
        line.write_str(if l.live { "Empfang auf " } else { "Zuletzt " }).ok();
        line.write_str(ab).ok();
        line.write_str("  ").ok();
        crate::ui::sdec(&mut line, l.dbm);
        line.write_str("dBm").ok();
        if l.live {
            GREEN
        } else {
            // N8: verblasst über 60 s von Weiß zu Grau
            let k = l.fade.min(16) as i32;
            let mix = |a: u8, b: u8| (a as i32 + (b as i32 - a as i32) * k / 16) as u8;
            Rgb565::new(mix(FG.r(), DIM.r()), mix(FG.g(), DIM.g()), mix(FG.b(), DIM.b()))
        }
    };
    text(lcd, line.as_str(), &FONT_6X10, 3, base, color);
}

pub(crate) fn draw_frequency<D>(lcd: &mut D, freq_hz: u32, baseline_y: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    draw_frequency_at(lcd, freq_hz, SCREEN_W - 6, baseline_y, color);
}

/// Frequenz groß (MHz und kHz) mit den letzten zwei Stellen klein, rechtsbündig an `right`
pub(crate) fn draw_frequency_at<D>(lcd: &mut D, freq_hz: u32, right: i32, baseline_y: i32, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let mhz = freq_hz / 1_000_000;
    let frac = (freq_hz % 1_000_000) / 10; // 5 fractional digits (kHz + 2 extra)

    let mut head: TextBuf<8> = TextBuf::new();
    crate::ui::num(&mut head, mhz, 3, b' ', 10);
    head.write_str(".").ok();
    crate::ui::dec(&mut head, frac / 100, 3);
    let mut tail: TextBuf<4> = TextBuf::new();
    crate::ui::dec(&mut tail, frac % 100, 2);

    let head_w = head.as_str().len() as i32 * BIG_W;
    let tail_w = tail.as_str().len() as i32 * SMALL_W;
    let x = right - tail_w - head_w;

    text(lcd, head.as_str(), &FONT_9X18_BOLD, x, baseline_y, color);
    text(
        lcd,
        tail.as_str(),
        &FONT_6X10,
        x + head_w,
        baseline_y - FONT_9X18_BOLD.baseline as i32 + FONT_6X10.baseline as i32,
        color,
    );
}

/// Mid-entry VFO frequency: `"xxx.x--"`
fn draw_freq_input<D>(lcd: &mut D, app: &app::App, baseline_y: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    let len = app.freq_input_len();
    let mut buf: TextBuf<8> = TextBuf::new();
    for pos in 0..6usize {
        if pos == 3 {
            buf.write_str(".").ok();
        }
        if pos < len {
            crate::ui::dec(&mut buf, app.freq_input_digit(pos) as u32, 0);
        } else {
            buf.write_str("-").ok();
        }
    }
    let w = buf.as_str().len() as i32 * BIG_W;
    text(
        lcd,
        buf.as_str(),
        &FONT_9X18_BOLD,
        FREQ_RIGHT - w,
        baseline_y,
        AMBER,
    );
}

fn draw_channel_number_input<D>(lcd: &mut D, app: &app::App, baseline_y: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    let len = app.channel_input_len();
    let mut buf: TextBuf<8> = TextBuf::new();
    buf.write_str("M").ok();
    for pos in 0..3usize {
        if pos + len < 3 {
            buf.write_str("-").ok();
        } else {
            crate::ui::dec(&mut buf, app.freq_input_digit(pos + len - 3) as u32, 0);
        }
    }
    text(lcd, buf.as_str(), &FONT_6X10, LABEL_X, baseline_y, AMBER);
}

fn draw_dtmf_dial_input<D>(lcd: &mut D, app: &app::App, baseline_y: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    let len = app.dtmf_dial_len();
    let cap = app.dtmf_dial_capacity();
    let mut buf: TextBuf<17> = TextBuf::new();
    buf.write_str(">").ok();
    for pos in 0..cap {
        if pos < len {
            buf.write_char(dtmf_char(app.dtmf_dial_digit(pos))).ok();
        } else {
            buf.write_str("-").ok();
        }
    }
    text(lcd, buf.as_str(), &FONT_6X10, 3, baseline_y, AMBER);
}

fn tone_mode_label(tx: SubAudio, rx: SubAudio) -> &'static str {
    match (tx, rx) {
        (SubAudio::None, SubAudio::None) => "",
        (SubAudio::Ctcss(_), SubAudio::None) => "Tone",
        (SubAudio::Ctcss(t), SubAudio::Ctcss(r)) if t == r => "TSQL",
        (
            SubAudio::Dcs {
                code: tc,
                inverted: ti,
            },
            SubAudio::Dcs {
                code: rc,
                inverted: ri,
            },
        ) if tc == rc && ti == ri => "DTCS",
        (SubAudio::None, SubAudio::Dcs { .. }) => "DTCS-R",
        (SubAudio::None, SubAudio::Ctcss(_)) => "TSQL-R",
        _ => "Cross",
    }
}

fn dtmf_char(v: u8) -> char {
    match v {
        0..=9 => (b'0' + v) as char,
        10..=13 => (b'A' + (v - 10)) as char,
        14 => '*',
        15 => '#',
        _ => '?',
    }
}

fn draw_overlay<D>(lcd: &mut D, label: &str, color: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let width = label.len() as i32 * SMALL_W + 16;
    let x = (SCREEN_W - width) / 2;
    let y = SCREEN_H / 2 - 11;
    // N8: gefüllte Warnkarte mit dunklem Rand
    fill(lcd, x - 1, y - 1, width + 2, 24, BG);
    fill(lcd, x, y, width, 22, color);
    text(
        lcd,
        label,
        &FONT_6X10,
        x + 8,
        y + FONT_6X10.baseline as i32 + 6,
        BG,
    );
}

// status bar

const FLAGS_W: i32 = SCREEN_W - RIGHT_MARGIN - icons::BATTERY_W - 2;

fn draw_flags<D>(lcd: &mut D, app: &app::App)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 0, 0, FLAGS_W, STATUS_HEIGHT, STATUS_BG);
    let baseline = FONT_6X10.baseline as i32 + 2;

    // Zustand links als Plakette wie beim N8-GD-88: RUHE, RX (grün), Sendezeit (rot)
    let mut x = 5 * SMALL_W + 6;
    if app.is_transmitting() {
        fill(lcd, 0, 0, x - 2, STATUS_HEIGHT, ALERT);
        render_tx_timer(lcd, app);
    } else {
        let rx = app.is_monitor() || app.rssi_open();
        let (label, bg, fg) = if rx { ("RX", GREEN, STATUS_FG) } else { ("RUHE", STATUS_FG, STATUS_BG) };
        fill(lcd, 0, 0, x - 2, STATUS_HEIGHT, bg);
        text(lcd, label, &FONT_6X10, 3, baseline, fg);
    }
    // wo beim N8-GD-88 „DMR“ steht: Bandbreite und Leistung des aktiven Kanals
    let m = app.master_index();
    let (p, _) = power_chip(app, m);
    for (on, label) in [
        (true, mode_label(app, m)),
        (true, p),
        (app.dual_standby_enabled(), "DUAL"),
        (app.vox_enabled(), "VOX"),
        (app.power_save_active(), "PS"),
    ] {
        let w = label.len() as i32 * SMALL_W;
        if on && x + w <= FLAGS_W {
            text(lcd, label, &FONT_6X10, x, baseline, STATUS_FG);
            x += w + SMALL_W;
        }
    }
    if app.is_key_locked() && x + 8 <= FLAGS_W {
        icons::draw_padlock(lcd, x, 2, STATUS_FG);
    }
}

fn render_tx_timer<D>(lcd: &mut D, app: &app::App)
where
    D: DrawTarget<Color = Rgb565>,
{
    let secs = app.tx_elapsed_seconds();
    let mut buf: TextBuf<8> = TextBuf::new();
    crate::ui::dec(&mut buf, secs / 60, 2);
    buf.write_str(":").ok();
    crate::ui::dec(&mut buf, secs % 60, 2);
    text(
        lcd,
        buf.as_str(),
        &FONT_6X10,
        3,
        FONT_6X10.baseline as i32 + 2,
        FG,
    );
}

fn draw_battery<D>(
    lcd: &mut D,
    app: &app::App,
    last: &mut Option<(u8, u16)>,
    force: bool,
) where
    D: DrawTarget<Color = Rgb565>,
{
    let state = (app.battery_bars(), app.battery_voltage_cv());
    if !force && *last == Some(state) {
        return;
    }
    *last = Some(state);
    let (bars, cv) = state;

    let _ = cv;
    let icon_x = SCREEN_W - RIGHT_MARGIN - icons::BATTERY_W;
    fill(lcd, FLAGS_W, 0, SCREEN_W - FLAGS_W, STATUS_HEIGHT, STATUS_BG);
    let charge = match bars {
        0 | 1 => ALERT,
        2 => AMBER,
        _ => GREEN,
    };
    icons::draw_battery(lcd, icon_x, 1, bars, STATUS_FG, charge);
}

