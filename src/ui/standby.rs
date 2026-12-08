//! Bereitschaftsanzeige wie die Hauptanzeige des N8-GD-88 (seit 0.14.0 genau nach Daniels
//! Vorlage, aber analog): Statuszeile, großer Kanal mit Name, Frequenz, Leistung und einer
//! Analogzeile (Ton, Ablage), S-Meter-Feld mit Rauschpegel in Graustufen, darunter schlank der
//! zweite Kanal mit eigenem S-Meter und die Tastenzeile. Gezeichnet wird nur, was sich ändert.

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

// Farben genau aus Daniels Vorlage (Hauptanzeige des N8-GD-88), seit 0.14.0
/// Hintergrund: das blasse Dunkelblau #172943 der Vorlage (Daniels Wunsch)
const BG: Rgb565 = Rgb565::new(2, 10, 8);
const FG: Rgb565 = Rgb565::WHITE;
/// Himmelblau #5AC9FF: Statuszeile, Kanalnummer, S-Plakette, Linien
const SKY: Rgb565 = Rgb565::new(11, 50, 31);
const STATUS_BG: Rgb565 = SKY;
const STATUS_FG: Rgb565 = Rgb565::BLACK;
/// DUAL in der Statuszeile #722C00
const BROWN: Rgb565 = Rgb565::new(14, 11, 0);
/// Bernstein #FFB100 (über S9, S-Wert)
const AMBER: Rgb565 = Rgb565::new(31, 44, 0);
const ALERT: Rgb565 = Rgb565::new(31, 8, 4);
/// Grün #34C962 (Empfang, Segmente bis S9)
const GREEN: Rgb565 = Rgb565::new(6, 50, 12);
/// Grau #9BA8BC (MHz, Skala, Nebentext)
const DIM: Rgb565 = Rgb565::new(19, 42, 23);
/// leere Segmente #254653
const HAIR: Rgb565 = Rgb565::new(4, 17, 10);
/// S-Meter-Feld und Tastenzeile eine Stufe heller (#1F3A5C), damit sie sich abheben
const SOFT_BG: Rgb565 = Rgb565::new(3, 14, 11);

const RIGHT_MARGIN: i32 = 2;
const STATUS_HEIGHT: i32 = 12;
const TINY_W: i32 = FONT_5X8.character_size.width as i32;
const SMALL_W: i32 = FONT_6X10.character_size.width as i32;
const BIG_W: i32 = FONT_9X18_BOLD.character_size.width as i32;

// großer Kanal (der gewählte)
const BIG_TOP: i32 = 15;
const LABEL_X: i32 = 16;
const BIG_FREQ_TOP: i32 = BIG_TOP + 13;
/// Frequenz groß, links bündig wie beim N8-GD-88 (dahinter „MHz“, rechts die Leistung)
const FREQ_X: i32 = 14;
/// Analogzeile (Ton, Ablage, dBm) – beim GD-88 stehen hier ID und TG
const INFO_TOP: i32 = BIG_FREQ_TOP + 19;
/// S-Meter-Feld: Skala, Segmente und rechts groß der S-Wert
const PANEL_TOP: i32 = INFO_TOP + 13;
const PANEL_H: i32 = 20;
const SCALE_BASE: i32 = PANEL_TOP + 7;
const BAR_TOP: i32 = PANEL_TOP + 10;
const BAR_H: i32 = 8;
const BIG_BOTTOM: i32 = PANEL_TOP + PANEL_H;
// schlanker Kanal (der andere): Name und Frequenz, Analogzeile, S-Meter
const SMALL_TOP: i32 = BIG_BOTTOM + 3;
const SMALL_INFO_TOP: i32 = SMALL_TOP + 11;
const SMALL_BAR_TOP: i32 = SMALL_INFO_TOP + 12;
const SMALL_BAR_H: i32 = 6;
const SOFT_TOP: i32 = SCREEN_H - 11;

// S-Meter: 13 Segmente S1…S9, +10…+40 dB
const SEGS: u8 = 13;
const BAR_X: i32 = 15;
const PITCH: i32 = 7;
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
    /// false = noch kein Messwert auf diesem Kanal
    valid: bool,
    /// true = Signal jetzt (Rauschsperre offen)
    live: bool,
    /// true = Rauschpegel bei geschlossener Sperre (Graustufen)
    noise: bool,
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

pub(super) struct Cache {
    structural: Option<Snapshot>,
    battery: Option<(u8, u16)>,
    tx_elapsed: Option<u32>,
    badge: [Option<Badge>; 2],
    meter: [Option<Meter>; 2],
    /// geglätteter Rauschpegel je Seite (dBm)
    noise: [Option<i16>; 2],
}

impl Cache {
    pub fn new() -> Self {
        Cache {
            structural: None,
            battery: None,
            tx_elapsed: None,
            badge: [None; 2],
            meter: [None; 2],
            noise: [None; 2],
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
    // S-Meter-Feld des großen Kanals wie beim N8-GD-88, mit Linie darüber
    fill(lcd, 2, PANEL_TOP - 2, SCREEN_W - 4, 1, SKY);
    fill(lcd, 0, PANEL_TOP, SCREEN_W, PANEL_H, SOFT_BG);
    fill(lcd, 2, BIG_BOTTOM + 1, SCREEN_W - 4, 1, SKY);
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
        // Eingaben, Senden und Empfang ändern Farben und Zeilen des großen Kanals
        let inputs_changed = (prev.channel_input_len, prev.freq_input_len, prev.is_transmitting, prev.receiving)
            != (snap.channel_input_len, snap.freq_input_len, snap.is_transmitting, snap.receiving)
            || (prev.dtmf_dial_active, prev.dtmf_dial_len) != (snap.dtmf_dial_active, snap.dtmf_dial_len);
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
        let m = meter_of(app, i, &mut cache.noise);
        if cache.meter[i] != Some(m) {
            draw_meter(lcd, i == app.master_index(), m, cache.meter[i]);
            cache.meter[i] = Some(m);
        }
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

/// Kennung A/B links: N8-Blau (gewählt), umrandet (anderer Kanal), grün beim Empfang, rot beim
/// Senden; beim großen Kanal rechts dazu die Plakette RX/TX wie beim N8-GD-88
fn draw_badge<D>(lcd: &mut D, app: &app::App, i: usize, b: Badge)
where
    D: DrawTarget<Color = Rgb565>,
{
    let big = is_big(app, i);
    let top = if big { BIG_TOP } else { SMALL_TOP };
    let (bg, fg) = match b {
        2 => (ALERT, FG),
        1 => (GREEN, STATUS_FG),
        _ if big => (SKY, STATUS_FG),
        _ => (BG, DIM),
    };
    fill(lcd, 1, top, 11, 11, bg);
    if !big && b == 0 {
        Rectangle::new(Point::new(1, top), Size::new(11, 11))
            .into_styled(PrimitiveStyle::with_stroke(DIM, 1))
            .draw(lcd)
            .ok();
    }
    text(lcd, if i == 0 { "A" } else { "B" }, &FONT_6X10, 4, top + 9, fg);
    if big {
        let x = SCREEN_W - RIGHT_MARGIN - 2 * SMALL_W - 4;
        let (label, bg) = match b {
            2 => ("TX", ALERT),
            1 => ("RX", GREEN),
            _ => ("", BG),
        };
        fill(lcd, x, top, SCREEN_W - x, 11, bg);
        text(lcd, label, &FONT_6X10, x + 2, top + 9, if b == 2 { FG } else { STATUS_FG });
    }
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

/// Kanalnummer (ohne führende Nullen) oder VFO, wie „3 COUNTY“ beim N8-GD-88
fn channel_label(app: &app::App, i: usize) -> TextBuf<8> {
    let mut label: TextBuf<8> = TextBuf::new();
    if app.side_is_channel_mode(i) {
        crate::ui::dec(&mut label, app.side_channel_num(i) as u32 + 1, 0);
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

fn power_chip(app: &app::App, i: usize) -> &'static str {
    match app.fixed_power_label() {
        Some(w) => w,
        None => match app.side_power(i) {
            Power::Low => "LOW",
            Power::Mid => "MID",
            Power::High => "HIGH",
        },
    }
}

/// Ablage kurz: +600k, -7.6M
fn offset_text(app: &app::App, i: usize, o: &mut TextBuf<8>) {
    let off = app.side_offset_hz(i);
    if off == 0 || app.side_freq_dir(i) == 0 {
        return;
    }
    o.write_str(if app.side_freq_dir(i) == 1 { "+" } else { "-" }).ok();
    if off < 1_000_000 {
        crate::ui::dec(o, off / 1000, 0);
        o.write_str("k").ok();
    } else {
        crate::ui::dec(o, off / 1_000_000, 0);
        o.write_str(".").ok();
        crate::ui::dec(o, off / 100_000 % 10, 0);
        o.write_str("M").ok();
    }
}

/// Ton als Klartext: „CTCSS 88.5“, „DCS 023N“ (Empfangston, sonst Sendeton), „Ton 88.5“ nur beim Senden
fn tone_text(app: &app::App, i: usize, t: &mut TextBuf<16>) {
    let (rx, tx) = (app.side_subaudio_rx(i), app.side_subaudio_tx(i));
    let (sa, prefix) = match (rx, tx) {
        (SubAudio::None, SubAudio::None) => return,
        (SubAudio::None, tx) => (tx, "Ton "),
        (rx, _) => (rx, ""),
    };
    t.write_str(prefix).ok();
    match sa {
        SubAudio::Ctcss(f) => {
            if prefix.is_empty() {
                t.write_str("CTCSS ").ok();
            }
            crate::ui::dec(t, f as u32 / 10, 0);
            t.write_str(".").ok();
            crate::ui::dec(t, f as u32 % 10, 0);
        }
        SubAudio::Dcs { code, inverted } => {
            t.write_str("DCS ").ok();
            crate::ui::num(t, code as u32, 3, b'0', 8);
            t.write_str(if inverted { "I" } else { "N" }).ok();
        }
        SubAudio::None => {}
    }
}

/// Analogzeile: Ton, Ablage und Umkehr (R) – ohne Ablage „Simplex“
fn draw_info<D>(lcd: &mut D, app: &app::App, i: usize, x: i32, baseline: i32, fg: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let mut t: TextBuf<16> = TextBuf::new();
    tone_text(app, i, &mut t);
    let mut x = x;
    if !t.as_str().is_empty() {
        text(lcd, t.as_str(), &FONT_6X10, x, baseline, fg);
        x += (t.as_str().len() as i32 + 1) * SMALL_W;
    }
    let mut o: TextBuf<8> = TextBuf::new();
    offset_text(app, i, &mut o);
    if o.as_str().is_empty() {
        // „Simplex“ nur, wenn sonst nichts dasteht (passt dann neben Betriebsart und Leistung)
        if t.as_str().is_empty() {
            text(lcd, "Simplex", &FONT_6X10, x, baseline, DIM);
            x += 8 * SMALL_W;
        }
    } else {
        text(lcd, o.as_str(), &FONT_6X10, x, baseline, fg);
        x += (o.as_str().len() as i32 + 1) * SMALL_W;
    }
    if app.side_reversed(i) {
        text(lcd, "R", &FONT_6X10, x, baseline, fg);
    }
}

/// Frequenz mit drei Nachkommastellen; die letzten zwei klein nur, wenn sie nicht 00 sind
fn freq_parts(f: u32) -> (TextBuf<8>, TextBuf<4>) {
    let mut head: TextBuf<8> = TextBuf::new();
    crate::ui::num(&mut head, f / 1_000_000, 3, b' ', 10);
    head.write_str(".").ok();
    crate::ui::dec(&mut head, (f % 1_000_000) / 1000, 3);
    let mut tail: TextBuf<4> = TextBuf::new();
    let t = (f % 1000) / 10;
    if t != 0 {
        crate::ui::dec(&mut tail, t, 2);
    }
    (head, tail)
}

fn draw_big<D>(lcd: &mut D, app: &app::App, i: usize)
where
    D: DrawTarget<Color = Rgb565>,
{
    // Kopfzeile ohne die RX/TX-Plakette rechts (gehört zur Kennung)
    let badge_x = SCREEN_W - RIGHT_MARGIN - 2 * SMALL_W - 4;
    fill(lcd, 13, BIG_TOP, badge_x - 13, 11, BG);
    fill(lcd, 13, BIG_TOP + 11, SCREEN_W - 13, PANEL_TOP - 2 - BIG_TOP - 11, BG);
    let tx = app.is_transmitting();
    let rx = !tx && i == app.watching_index() && (app.is_monitor() || app.rssi_open());
    let baseline = BIG_TOP + 9;
    if app.channel_input_len() > 0 {
        draw_channel_number_input(lcd, app, baseline);
    } else {
        let label = channel_label(app, i);
        text(lcd, label.as_str(), &FONT_6X10, LABEL_X, baseline, SKY);
        let name = app.side_name_str(i);
        if app.side_is_channel_mode(i) && !name.is_empty() {
            let x = LABEL_X + (label.as_str().len() as i32 + 1) * SMALL_W;
            text(lcd, head(name, 16), &FONT_6X10, x, baseline, if rx { GREEN } else { FG });
        }
    }

    // Frequenz groß und fett (grün beim Empfang, rot beim Senden), dahinter MHz, rechts die Leistung
    let base = BIG_FREQ_TOP + FONT_9X18_BOLD.baseline as i32;
    let fg = if tx { ALERT } else if rx { GREEN } else { FG };
    let mut x = FREQ_X + 7 * BIG_W;
    if app.freq_input_len() > 0 {
        draw_freq_input(lcd, app, base);
    } else {
        let (h, t) = freq_parts(shown_freq(app, i));
        text(lcd, h.as_str(), &FONT_9X18_BOLD, FREQ_X, base, fg);
        if !t.as_str().is_empty() {
            text(lcd, t.as_str(), &FONT_6X10, x, base - FONT_9X18_BOLD.baseline as i32 + FONT_6X10.baseline as i32, fg);
            x += 2 * SMALL_W;
        }
    }
    text(lcd, "MHz", &FONT_5X8, x + 2, base, DIM);
    text_right(lcd, power_chip(app, i), &FONT_6X10, SCREEN_W - RIGHT_MARGIN, base, FG);

    // Analogzeile (beim GD-88 ID und TG) oder die DTMF-Wahl
    let ib = INFO_TOP + 9;
    if app.dtmf_dial_active() {
        draw_dtmf_dial_input(lcd, app, ib);
    } else {
        draw_info(lcd, app, i, FREQ_X, ib, if tx { ALERT } else if rx { GREEN } else { FG });
    }
}

fn draw_small<D>(lcd: &mut D, app: &app::App, i: usize)
where
    D: DrawTarget<Color = Rgb565>,
{
    fill(lcd, 13, SMALL_TOP, SCREEN_W - 13, 11, BG);
    fill(lcd, 0, SMALL_INFO_TOP, SCREEN_W, 11, BG);
    let baseline = SMALL_TOP + 9;
    let label = channel_label(app, i);
    text(lcd, label.as_str(), &FONT_6X10, 15, baseline, SKY);
    let (h, t) = freq_parts(shown_freq(app, i));
    let mut line: TextBuf<16> = TextBuf::new();
    line.write_str(h.as_str()).ok();
    line.write_str(t.as_str()).ok();
    line.write_str(" MHz").ok();
    text_right(lcd, line.as_str(), &FONT_6X10, SCREEN_W - RIGHT_MARGIN, baseline, DIM);
    let name = app.side_name_str(i);
    if app.side_is_channel_mode(i) && !name.is_empty() {
        // Name nur so lang, wie er vor die Frequenz passt
        let x = 15 + (label.as_str().len() as i32 + 1) * SMALL_W;
        let room = (SCREEN_W - RIGHT_MARGIN - line.as_str().len() as i32 * SMALL_W - SMALL_W - x) / SMALL_W;
        text(lcd, head(name, room.max(0) as usize), &FONT_6X10, x, baseline, FG);
    }
    // zweite Zeile wie beim GD-88 (dort TG und TS/CC): Ton und Ablage, rechts Betriebsart und Leistung
    let ib = SMALL_INFO_TOP + 9;
    draw_info(lcd, app, i, 15, ib, FG);
    let mut r: TextBuf<12> = TextBuf::new();
    r.write_str(mode_label(app, i)).ok();
    r.write_str(" ").ok();
    r.write_str(power_chip(app, i)).ok();
    text_right(lcd, r.as_str(), &FONT_6X10, SCREEN_W - RIGHT_MARGIN, ib, DIM);
}

// S-Meter

/// S-Meter je Kanal: Bei offener Rauschsperre misst es das Signal (farbig). Ist die Sperre zu,
/// zeigt der große Kanal (A) den Rauschpegel in Graustufen (beim Doppelempfang der zuletzt
/// gemessene); der schlanke Kanal zeigt dann `--`.
fn meter_of(app: &app::App, i: usize, noise: &mut [Option<i16>; 2]) -> Meter {
    if app.is_transmitting() && i == app.master_index() {
        let level = ((app.mic_level() as u16 * SEGS as u16 + 127) / 255).min(SEGS as u16) as u8;
        return Meter { tx: true, valid: true, live: true, noise: false, level, dbm: 0 };
    }
    let watched = i == app.watching_index() && !app.is_transmitting();
    let dbm = app.rssi_dbm().clamp(-160, 0) as i16;
    if watched && (app.rssi_open() || app.is_monitor()) {
        return Meter { tx: false, valid: true, live: true, noise: false, level: s_scale(dbm as i32).2, dbm };
    }
    // Rauschpegel nur beim großen Kanal (A), wie Daniel es möchte
    let big = i == app.master_index();
    if watched && big {
        // geglättet (ein Viertel je Messung), damit die Graustufen nicht flackern
        let n = noise[i].map_or(dbm, |p| ((3 * p as i32 + dbm as i32) / 4) as i16);
        noise[i] = Some(n);
    }
    match noise[i] {
        Some(n) if big => {
            Meter { tx: false, valid: true, live: false, noise: true, level: s_scale(n as i32).2, dbm: n }
        }
        _ => Meter { tx: false, valid: false, live: false, noise: false, level: 0, dbm: 0 },
    }
}

/// Graustufe des Rauschpegels: von dunkel (S1) nach hell
fn noise_grey(k: u8) -> Rgb565 {
    let v = 7 + 2 * k;
    Rgb565::new(v, 2 * v, v)
}

fn seg_color(k: u8) -> Rgb565 {
    if k < 9 {
        GREEN
    } else {
        AMBER
    }
}

/// Skala über dem großen S-Meter: 1 3 5 7 9 +40
fn draw_scale<D>(lcd: &mut D)
where
    D: DrawTarget<Color = Rgb565>,
{
    for (k, l) in [(0, "1"), (2, "3"), (4, "5"), (6, "7"), (8, "9"), (12, "+40")] {
        let cx = BAR_X + k * PITCH + 3;
        let w = l.len() as i32 * TINY_W;
        text(lcd, l, &FONT_5X8, cx - w / 2, SCALE_BASE, DIM);
    }
}

fn draw_meter<D>(lcd: &mut D, big: bool, m: Meter, prev: Option<Meter>)
where
    D: DrawTarget<Color = Rgb565>,
{
    let (top, h, pitch, back) = if big {
        (BAR_TOP, BAR_H, PITCH, SOFT_BG)
    } else {
        (SMALL_BAR_TOP, SMALL_BAR_H, SMALL_PITCH, BG)
    };
    // Kennung links: S (Empfang) oder M (Mikrofon beim Senden)
    if prev.map_or(true, |p| p.tx != m.tx) {
        let (bg, fg) = if m.tx { (ALERT, FG) } else { (SKY, STATUS_FG) };
        let (x, w) = if big { (3, 11) } else { (1, 11) };
        fill(lcd, x, top, w, h, bg);
        text(lcd, if m.tx { "M" } else { "S" }, &FONT_5X8, x + 3, top + h - 1, fg);
    }
    // nur die Segmente, die sich ändern
    let kind = |p: &Meter| (p.tx, p.live, p.noise);
    let old = prev.filter(|p| kind(p) == kind(&m)).map_or(u8::MAX, |p| p.level);
    for k in 0..SEGS {
        let on = k < m.level;
        if old != u8::MAX && on == (k < old) {
            continue;
        }
        let c = if !on {
            HAIR
        } else if m.tx {
            ALERT
        } else if m.live {
            seg_color(k)
        } else if m.noise {
            noise_grey(k)
        } else {
            DIM
        };
        fill(lcd, BAR_X + 3 + k as i32 * pitch, top, pitch - 1, h, c);
    }
    // Wert rechts: S0…S9, S9+22, beim Senden TX, ohne Messwert --
    let mut v: TextBuf<16> = TextBuf::new();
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
    }
    let color = if m.tx {
        ALERT
    } else if !m.valid || !m.live {
        DIM
    } else if m.level > 9 {
        AMBER
    } else {
        GREEN
    };
    let x = BAR_X + 3 + SEGS as i32 * pitch + 1;
    if big {
        // groß wie beim N8-GD-88 über Skala und Balken, der dBm-Wert rechts in der Analogzeile
        fill(lcd, x, PANEL_TOP, SCREEN_W - x, PANEL_H, back);
        if m.noise {
            // Rauschpegel als S-Wert: grau, mit Hinweis darüber
            text_right(lcd, "Rausch", &FONT_5X8, SCREEN_W - RIGHT_MARGIN, SCALE_BASE, DIM);
        }
        text_right(lcd, v.as_str(), &FONT_9X18_BOLD, SCREEN_W - RIGHT_MARGIN, top + h, color);
        let mut d: TextBuf<8> = TextBuf::new();
        if m.valid && !m.tx {
            crate::ui::sdec(&mut d, m.dbm as i32);
            d.write_str("dBm").ok();
        }
        let dx = SCREEN_W - RIGHT_MARGIN - 7 * TINY_W;
        fill(lcd, dx, INFO_TOP + 1, SCREEN_W - dx, 9, BG);
        text_right(lcd, d.as_str(), &FONT_5X8, SCREEN_W - RIGHT_MARGIN, INFO_TOP + 9, color);
    } else {
        if m.valid && !m.tx {
            v.write_str(" ").ok();
            crate::ui::sdec(&mut v, m.dbm as i32);
            v.write_str("dBm").ok();
        }
        fill(lcd, x, top - 2, SCREEN_W - x, h + 2, back);
        text_right(lcd, v.as_str(), &FONT_5X8, SCREEN_W - RIGHT_MARGIN, top + h, color);
    }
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
    text(
        lcd,
        buf.as_str(),
        &FONT_9X18_BOLD,
        FREQ_X,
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
    // wo beim N8-GD-88 „DMR AFU“ steht: Bandbreite und Funkdienst des aktiven Kanals
    let m = app.master_index();
    let band = band_tag(shown_freq(app, m));
    for (on, label) in [
        (true, mode_label(app, m)),
        (!band.is_empty(), band),
        (app.dual_standby_enabled(), "DUAL"),
        (app.vox_enabled(), "VOX"),
        (app.power_save_active(), "PS"),
    ] {
        let w = label.len() as i32 * SMALL_W;
        if on && x + w <= FLAGS_W {
            text(lcd, label, &FONT_6X10, x, baseline, if label == "DUAL" { BROWN } else { STATUS_FG });
            x += w + SMALL_W;
        }
    }
    if app.is_key_locked() && x + 8 <= FLAGS_W {
        icons::draw_padlock(lcd, x, 2, STATUS_FG);
    }
}

/// Funkdienst der Frequenz für die Statuszeile (wie „AFU“ beim N8-GD-88)
fn band_tag(f: u32) -> &'static str {
    match f / 1000 {
        144_000..=145_999 | 430_000..=439_999 => "AFU",
        446_000..=446_200 => "PMR",
        149_000..=149_120 => "FN",
        _ => "",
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

