//! Ersatz für `src/app/mod.rs`: dieselben Abfragen, die `ui/standby.rs`
//! benutzt, aber mit festen Beispielwerten je Szene.

use crate::device::radio::{Modulation, Power, SubAudio};

pub const FIRMWARE_VERSION: &str = match option_env!("N8_VERSION") {
    Some(v) => v,
    None => "dev",
};

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum ChannelDisplayMode {
    Frequency,
    Name,
    NameFreq,
}

/// Wie `s_meter_level_of` in der Firmware.
pub fn s_meter_level_of(dbm: i32) -> u8 {
    let pos = (-dbm).clamp(53, 141);
    if pos >= 93 {
        map(pos, 141, 93, 1, 9).clamp(1, 9) as u8
    } else {
        (9 + map(pos, 93, 53, 0, 4).clamp(0, 4)) as u8
    }
}

fn s_number_of(dbm: i32) -> u8 {
    map((-dbm).clamp(53, 141), 141, 93, 1, 9).clamp(1, 9) as u8
}

fn map(x: i32, in_min: i32, in_max: i32, out_min: i32, out_max: i32) -> i32 {
    (x - in_min) * (out_max - out_min) / (in_max - in_min) + out_min
}

#[derive(Clone, Copy)]
pub struct Side {
    pub freq_hz: u32,
    pub tx_freq_hz: u32,
    pub channel: Option<u16>,
    pub name: &'static str,
    pub modulation: Modulation,
    pub power: Power,
    pub tx_tone: SubAudio,
    pub rx_tone: SubAudio,
    pub offset_hz: u32,
    pub dir: u8,
    pub wide: bool,
}

impl Side {
    const fn vfo(freq_hz: u32) -> Self {
        Side {
            freq_hz,
            tx_freq_hz: freq_hz,
            channel: None,
            name: "",
            modulation: Modulation::Fm,
            power: Power::High,
            tx_tone: SubAudio::None,
            rx_tone: SubAudio::None,
            offset_hz: 0,
            dir: 0,
            wide: false,
        }
    }
    const fn chan(n: u16, name: &'static str, freq_hz: u32) -> Self {
        let mut s = Side::vfo(freq_hz);
        s.channel = Some(n - 1); // n = angezeigte Kanalnummer (ab 1), gespeichert wird der Platz
        s.name = name;
        s
    }
}

/// Wie `app::overlay::take_load_err` – im Simulator gibt es keine Ladefehler.
pub mod overlay {
    pub fn take_load_err() -> u8 {
        0
    }
}

/// Die Apps im Menü (Reihenfolge wie `tools/install_all.py`).
pub const MENU: [&str; 8] = [
    "FM", "CHANMGR", "SATELLITE", "SCANQT", "SEARCH", "SETTINGS", "SPECTRUM", "EMPTY",
];

pub struct App<'a> {
    pub menu_index: usize,
    pub no_apps: bool,
    pub _p: core::marker::PhantomData<&'a ()>,
    pub sides: [Side; 2],
    pub master: usize,
    pub watching: usize,
    pub display: ChannelDisplayMode,
    pub tx: bool,
    pub tx_secs: u32,
    pub mic: u8,
    pub rx_dbm: Option<i32>,
    pub dual: bool,
    pub vox: bool,
    pub locked: bool,
    pub power_save: bool,
    pub tx_inhibit: bool,
    pub bars: u8,
    pub volt_cv: u16,
    /// feste Sendeleistung (N8), `None` = Kanal L/M/H
    pub fixed_power: Option<&'static str>,
    /// letztes Signal (Seite, dBm) und Ausblendstufe 0…16
    pub last_peak: Option<(usize, i32)>,
    pub fade: u8,
}

impl<'a> App<'a> {
    pub fn launcher_index(&self) -> usize { self.menu_index }
    pub fn launcher_no_apps(&self) -> bool { self.no_apps }
    pub fn launcher_item_count(&self) -> usize { MENU.len() }
    pub fn launcher_label_at(&mut self, index: usize, w: &mut dyn core::fmt::Write) {
        let _ = w.write_str(if self.no_apps { "EMPTY" } else { MENU[index] });
    }
    pub fn launcher_available_at(&mut self, index: usize) -> bool { !self.no_apps && MENU[index] != "EMPTY" }

    pub fn base() -> Self {
        App {
            menu_index: 0,
            no_apps: false,
            _p: core::marker::PhantomData,
            sides: [Side::vfo(145_500_000), Side::vfo(433_500_000)],
            master: 0,
            watching: 0,
            display: ChannelDisplayMode::Frequency,
            tx: false,
            tx_secs: 0,
            mic: 0,
            rx_dbm: None,
            dual: false,
            vox: false,
            locked: false,
            power_save: false,
            tx_inhibit: false,
            bars: 4,
            volt_cv: 812,
            fixed_power: None,
            last_peak: None,
            fade: 0,
        }
    }

    pub fn audio_open(&self) -> bool { self.rx_dbm.is_some() && !self.tx }
    pub fn battery_bars(&self) -> u8 { self.bars }
    pub fn battery_voltage_cv(&self) -> u16 { self.volt_cv }
    pub fn channel_display_mode(&self) -> ChannelDisplayMode { self.display }
    pub fn channel_input_len(&self) -> usize { 0 }
    pub fn dtmf_dial_active(&self) -> bool { false }
    pub fn dtmf_dial_capacity(&self) -> usize { 16 }
    pub fn dtmf_dial_digit(&self, _idx: usize) -> u8 { 0 }
    pub fn dtmf_dial_len(&self) -> usize { 0 }
    pub fn dual_standby_enabled(&self) -> bool { self.dual }
    pub fn fixed_power_label(&self) -> Option<&'static str> { self.fixed_power }
    pub fn freq_input_digit(&self, _idx: usize) -> u8 { 0 }
    pub fn freq_input_len(&self) -> usize { 0 }
    pub fn is_key_locked(&self) -> bool { self.locked }
    pub fn is_monitor(&self) -> bool { false }
    pub fn is_transmitting(&self) -> bool { self.tx }

    pub fn last_signal_side(&self) -> Option<usize> { None }
    pub fn last_signal_fade(&self) -> u8 { self.fade }
    pub fn master_index(&self) -> usize { self.master }
    pub fn mic_level(&self) -> u8 { self.mic }
    pub fn no_channels_notice(&self) -> bool { false }
    pub fn power_save_active(&self) -> bool { self.power_save }
    /// ohne Signal: Grundrauschen wie am Gerät (etwa S3)
    pub fn rssi_dbm(&self) -> i32 { self.rx_dbm.unwrap_or(-122) }
    pub fn rssi_open(&self) -> bool { self.rx_dbm.is_some() }
    pub fn rx_blink_on(&self) -> bool { true }
    pub fn s_meter_level(&self) -> u8 { s_meter_level_of(self.rssi_dbm()) }
    pub fn s_meter_over_s9_dbm(&self) -> i32 { (93 - (-self.rssi_dbm()).clamp(53, 141)).max(0) }
    pub fn s_meter_s_number(&self) -> u8 { s_number_of(self.rssi_dbm()) }
    pub fn side_channel_num(&self, i: usize) -> u16 { self.sides[i].channel.unwrap_or(0) }
    pub fn side_freq_dir(&self, i: usize) -> u8 { self.sides[i].dir }
    pub fn side_freq_hz(&self, i: usize) -> u32 { self.sides[i].freq_hz }
    pub fn side_is_channel_mode(&self, i: usize) -> bool { self.sides[i].channel.is_some() }
    pub fn side_modulation(&self, i: usize) -> Modulation { self.sides[i].modulation }
    pub fn side_name_str(&self, i: usize) -> &str { self.sides[i].name }
    pub fn side_offset_hz(&self, i: usize) -> u32 { self.sides[i].offset_hz }
    pub fn side_power(&self, i: usize) -> Power { self.sides[i].power }
    pub fn side_reversed(&self, _i: usize) -> bool { false }
    pub fn side_subaudio_rx(&self, i: usize) -> SubAudio { self.sides[i].rx_tone }
    pub fn side_subaudio_tx(&self, i: usize) -> SubAudio { self.sides[i].tx_tone }
    pub fn side_tx_freq_hz(&self, i: usize) -> u32 { self.sides[i].tx_freq_hz }
    pub fn side_wide_band(&self, i: usize) -> bool { self.sides[i].wide }
    pub fn tx_elapsed_seconds(&self) -> u32 { self.tx_secs }
    pub fn tx_prohibited(&self) -> bool { self.tx_inhibit }
    pub fn vox_enabled(&self) -> bool { self.vox }
    pub fn watching_index(&self) -> usize { self.watching }
}

/// Alle Szenen für Handbuch und Anleitung: (Dateiname, Zustand).
pub fn scenes() -> Vec<(&'static str, App<'static>)> {
    let mut v = Vec::new();

    // VFO-Betrieb: 2 m oben, 70 cm unten
    v.push(("bereit-vfo", App::base()));

    // Kanalbetrieb mit Namen und Relais-Ablage
    let mut a = App::base();
    let mut rel = Side::chan(1, "DB0XYZ", 439_075_000);
    rel.tx_freq_hz = 431_475_000;
    rel.offset_hz = 7_600_000;
    rel.dir = 2;
    rel.tx_tone = SubAudio::Ctcss(670);
    rel.power = Power::Mid;
    a.sides = [rel, Side::chan(12, "PMR446 K1", 446_006_250)];
    a.sides[1].power = Power::Low;
    a.display = ChannelDisplayMode::NameFreq;
    v.push(("bereit-kanal", a));

    // Empfang mit S-Meter
    let mut a = App::base();
    a.sides = [Side::chan(3, "S20 2M", 145_500_000), Side::chan(4, "S20 70CM", 433_500_000)];
    a.display = ChannelDisplayMode::NameFreq;
    a.rx_dbm = Some(-81);
    v.push(("empfang", a));

    // Senden mit Mikrofonpegel und Laufzeit
    let mut a = App::base();
    a.sides = [Side::chan(3, "S20 2M", 145_500_000), Side::chan(4, "S20 70CM", 433_500_000)];
    a.display = ChannelDisplayMode::NameFreq;
    a.tx = true;
    a.tx_secs = 12;
    a.mic = 170;
    v.push(("senden", a));

    // Zweikanal-Überwachung (DW), Empfang auf der unteren Seite, feste 0,5 W
    let mut a = App::base();
    a.dual = true;
    a.fixed_power = Some("0.5W");
    a.watching = 1;
    a.rx_dbm = Some(-97);
    a.sides[1].tx_tone = SubAudio::Dcs { code: 0o023, inverted: false };
    a.sides[1].rx_tone = SubAudio::Dcs { code: 0o023, inverted: false };
    v.push(("zweikanal", a));

    // Flugfunk (AM) und 1,25 m
    let mut a = App::base();
    a.sides = [Side::vfo(118_700_000), Side::vfo(223_500_000)];
    a.sides[0].modulation = Modulation::Am;
    a.sides[0].wide = true;
    v.push(("flugfunk-am", a));

    // Sendesperre aktiv (Auslieferungszustand) + Tastensperre
    let mut a = App::base();
    a.tx_inhibit = true;
    a.locked = true;
    a.bars = 2;
    a.volt_cv = 742;
    v.push(("sendesperre", a));

    // Ruhe auf einem Relaiskanal: Rauschpegel als Graustufen und S-Wert
    let mut a = App::base();
    a.sides = [Side::chan(7, "DB0ABC", 145_725_000), Side::vfo(433_500_000)];
    a.sides[0].offset_hz = 600_000;
    a.sides[0].dir = 2;
    a.sides[0].rx_tone = SubAudio::Ctcss(885);
    a.sides[0].tx_tone = SubAudio::Ctcss(885);
    v.push(("rauschpegel", a));

    v
}
