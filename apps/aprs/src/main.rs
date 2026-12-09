//! N8 APRS – Test-App, nur Empfang. Das NF-Signal liegt nicht am ADC, deshalb dekodiert das
//! FSK-Modem des FD6818 die Töne; die App sucht AX.25 im Rohdatenstrom.
//!
//! Ablauf: Das Modem wartet auf ein Sync-Wort. Eine Folge von AX.25-Flags (0x7E) ergibt nach
//! NRZI auf dem Funk immer das Muster „7 gleiche Bits, 1 anderes“ (Rohbyte 0xFE, je nach
//! Polarität 0x01). Weil das Muster die Periode 8 hat, passt das Sync-Wort FE FE FE FE an jeder
//! Stelle der Präambel. Danach liest die App 256 Rohbytes aus dem FIFO, macht NRZI rückgängig,
//! entfernt Stopfbits, sucht Flags und prüft die Prüfsumme (CRC-16/X.25).
//!
//! Was davon die Hardware wirklich kann, ist offen – deshalb zeigt die App Zähler (Sync, Daten,
//! CRC) und die Rohbytes, und Modus, Verstärkung, Polarität und Präambeltyp lassen sich umschalten.
//! Senden kann die App nicht (`set_tx_enabled` wird nie aufgerufen).
#![cfg_attr(target_os = "none", no_std)]
#![cfg_attr(target_os = "none", no_main)]

use bf5rh_abi::{Api, AppEvent, AppResult};

mod ax25;
use ax25::{HEAD_LEN, INFO_LEN};

const KIND_SINGLE: u8 = 2;
const KEY_MENU: u8 = 12;
const KEY_EXIT: u8 = 13;
const KEY_UP: u8 = 14;
const KEY_DOWN: u8 = 15;

const BLACK: u16 = 0x0000;
const WHITE: u16 = 0xFFFF;
const GRAY: u16 = 0x8410;
const SKY: u16 = 0x5E7F; // N8-Himmelblau
const YELLOW: u16 = 0xFEA1; // N8-Gelb
const GREEN: u16 = 0x3666; // N8-Grün
const ORANGE: u16 = 0xFCE1;
const TITLE_BG: u16 = 0x0881;

const F6: u8 = 1; // 6x10
const COLS: usize = 26;

// FD6818-Register (wie BK4819)
const R_INT: u8 = 0x02; // 0 schreiben, dann lesen = anstehende Interrupts
const R_STATUS: u8 = 0x0C; // bit0 = Interrupt steht an
const R_IRQ_EN: u8 = 0x3F;
const R_FSK_MODE: u8 = 0x58;
const R_FSK_CTRL: u8 = 0x59;
const R_SYNC_01: u8 = 0x5A;
const R_SYNC_23: u8 = 0x5B;
const R_FSK_5C: u8 = 0x5C;
const R_FSK_LEN: u8 = 0x5D;
const R_FIFO_THR: u8 = 0x5E;
const R_FIFO: u8 = 0x5F;
const R_BAUD: u8 = 0x72;

const IRQ_SYNC: u16 = 1 << 1;
const IRQ_FULL: u16 = 1 << 12;
const IRQ_DONE: u16 = 1 << 13;

const CTRL_BASE: u16 = 0x0028; // 4 Byte Sync, Präambellänge wie in der Firmware
const CTRL_RX_CLEAR: u16 = 0x4000;
const CTRL_RX_EN: u16 = 0x1000;
const BAUD_1200: u16 = 0x3065;
const FIFO_THR: u16 = (64 << 3) | 4; // „fast voll“ ab 4 Wörtern

const RAW_LEN: usize = 256; // Rohbytes je Empfang (= 1,7 s bei 1200 Bd)
const RAW_WORDS: usize = RAW_LEN / 2;
const CAPTURE_TIMEOUT_100US: u32 = 25_000;

/// REG_0x58: bits 15:13 TX-Art (001), 12:10 RX-Art, 9:8 Verstärkung, 7:6 Präambeltyp, 3:1 RX-Bandbreite,
/// 0 Ein. Was die RX-Arten bedeuten, ist für den FD6818 nicht dokumentiert (MDC der Firmware: RX 5, BW 1) –
/// deshalb einzeln einstellbar und mit Auto-Suche.
const BWS: [u8; 4] = [0, 1, 3, 4];
const COMBOS: usize = 64; // RX-Art 0–7 × Bandbreite 0/1/3/4 × Polarität
const AUTO_DWELL_100US: u32 = 200_000; // 20 s je Kombination
const IRQ_SQ: u16 = 1 << 3; // Rauschsperre öffnet – Beweis, dass Interrupts ankommen
const RSSI_DBM_BASE: i32 = 170;

const FREQS: [u32; 2] = [144_800_000, 145_825_000];

const HIST: usize = 4;

// NF-Messung: PA0 (ADC-Kanal 0, Mikrofon/VOX) direkt am ADC des AT32F421 abtasten, ob dort
// bei Empfang Töne ankommen. Gleicher Ablauf wie `hal::adc::read_channel` der Firmware.
const NF_N: usize = 192;
const ADC_BASE: usize = 0x4001_2400;
const ADC_STS: *mut u32 = ADC_BASE as *mut u32;
const ADC_CTRL2: *mut u32 = (ADC_BASE + 0x08) as *mut u32;
const ADC_OSQ3: *mut u32 = (ADC_BASE + 0x34) as *mut u32;
const ADC_ODT: *const u32 = (ADC_BASE + 0x4C) as *const u32;

#[derive(Clone, Copy)]
struct Pkt {
    head: [u8; HEAD_LEN],
    hl: u8,
    info: [u8; INFO_LEN],
    il: u8,
}

const EMPTY_PKT: Pkt = Pkt { head: [0; HEAD_LEN], hl: 0, info: [0; INFO_LEN], il: 0 };

struct State {
    rxm: u8,
    bw: u8,
    sync4: bool,
    auto: bool,
    combo: u8,
    combo_t0: u32,
    hits: [u8; COMBOS],
    sqs: u16,
    rssi_dirty: bool,
    gain: u8,
    pre: u8,
    invert: bool,
    freq: u8,
    wide: bool,
    syncs: u16,
    captures: u16,
    good: u16,
    timeouts: u16,
    rssi: u16,
    raw: [u8; RAW_LEN],
    raw_len: u16,
    frame: [u8; 330],
    hist: [Pkt; HIST],
    count: u8,
    sel: u8,
    full: bool,
    dirty: bool,
    tick: u8,
    probe: bool,
    nf: [u16; NF_N],
    nf_min: u16,
    nf_max: u16,
    nf_hz: u32,
    nf_rate: u32,
    nf_sq: bool,
}

static mut STATE: State = State {
    rxm: 5,
    bw: 1,
    sync4: true,
    auto: false,
    combo: 0,
    combo_t0: 0,
    hits: [0; COMBOS],
    sqs: 0,
    rssi_dirty: false,
    gain: 3,
    pre: 3,
    invert: false,
    freq: 0,
    wide: true,
    syncs: 0,
    captures: 0,
    good: 0,
    timeouts: 0,
    rssi: 0,
    raw: [0; RAW_LEN],
    raw_len: 0,
    frame: [0; 330],
    hist: [EMPTY_PKT; HIST],
    count: 0,
    sel: 0,
    full: true,
    dirty: true,
    tick: 0,
    probe: false,
    nf: [0; NF_N],
    nf_min: 0,
    nf_max: 0,
    nf_hz: 0,
    nf_rate: 0,
    nf_sq: false,
};

static mut API_PTR: *const Api = core::ptr::null();

fn state() -> &'static mut State {
    unsafe { &mut *core::ptr::addr_of_mut!(STATE) }
}

#[cfg_attr(target_os = "none", no_mangle)]
pub extern "C" fn app_entry(api: &Api, ev: AppEvent) -> AppResult {
    unsafe {
        API_PTR = api as *const Api;
    }
    match ev {
        AppEvent::Enter => enter(api),
        AppEvent::Key { id, kind } => key(api, id, kind),
        AppEvent::Tick { .. } => tick(api),
        AppEvent::Draw => draw(api),
        AppEvent::Leave => leave(api),
    }
}

fn rd(api: &Api, reg: u8) -> u16 {
    (api.rf_reg)(reg, -1)
}

fn wr(api: &Api, reg: u8, val: u16) {
    (api.rf_reg)(reg, val as i32);
}

fn enter(api: &Api) -> AppResult {
    let st = state();
    st.full = true;
    st.dirty = true;
    (api.set_backlight_hold)(true);
    tune(api, st);
    AppResult::Continue
}

fn leave(api: &Api) -> AppResult {
    modem_off(api);
    (api.set_backlight_hold)(false);
    AppResult::Continue
}

/// Empfänger auf die APRS-Frequenz, dann das Modem (enter_rx setzt den Chip neu auf).
fn tune(api: &Api, st: &mut State) {
    (api.set_modulation)(0); // FM
    (api.set_rx_freq)(FREQS[st.freq as usize]);
    (api.set_bandwidth)(st.wide);
    (api.set_subaudio_rx)(0);
    (api.set_monitor)(false);
    (api.enter_rx)(); // hält RX: die Firmware öffnet bei Signal den Lautsprecher
    modem_on(api, st);
}

fn mode_reg(st: &State) -> u16 {
    (1 << 13)
        | ((st.rxm as u16) << 10)
        | ((st.gain as u16) << 8)
        | ((st.pre as u16) << 6)
        | ((st.bw as u16) << 1)
        | 1
}

fn modem_on(api: &Api, st: &State) {
    let p = if st.invert { 0x01u16 } else { 0xFE };
    let pp = (p << 8) | p;
    wr(api, R_IRQ_EN, 0);
    wr(api, R_BAUD, BAUD_1200);
    wr(api, R_FSK_MODE, mode_reg(st));
    wr(api, R_SYNC_01, pp);
    wr(api, R_SYNC_23, pp);
    wr(api, R_FSK_5C, (p << 8) | 0x30); // CRC des Modems aus
    wr(api, R_FSK_LEN, ((RAW_LEN as u16 - 1) & 0xFF) << 8);
    wr(api, R_FIFO_THR, FIFO_THR);
    rearm(api);
    wr(api, R_IRQ_EN, IRQ_SYNC | IRQ_FULL | IRQ_DONE | IRQ_SQ);
    wr(api, R_INT, 0);
}

fn ctrl_base() -> u16 {
    if state().sync4 { CTRL_BASE } else { CTRL_BASE & !0x0008 }
}

fn rearm(api: &Api) {
    wr(api, R_FSK_CTRL, ctrl_base() | CTRL_RX_CLEAR);
    wr(api, R_FSK_CTRL, ctrl_base() | CTRL_RX_EN);
}

fn modem_off(api: &Api) {
    wr(api, R_IRQ_EN, 0);
    wr(api, R_FSK_CTRL, CTRL_BASE);
    wr(api, R_FSK_MODE, 0);
    wr(api, R_INT, 0);
}

fn pending(api: &Api) -> u16 {
    if rd(api, R_STATUS) & 1 == 0 {
        return 0;
    }
    wr(api, R_INT, 0);
    rd(api, R_INT)
}

fn key(api: &Api, id: u8, kind: u8) -> AppResult {
    if kind != KIND_SINGLE {
        return AppResult::Continue;
    }
    let st = state();
    match id {
        KEY_EXIT => return AppResult::Exit,
        1 => st.rxm = (st.rxm + 1) & 7,
        7 => {
            let i = BWS.iter().position(|&b| b == st.bw).unwrap_or(0);
            st.bw = BWS[(i + 1) % BWS.len()];
        }
        8 => st.sync4 = !st.sync4,
        9 => {
            st.auto = !st.auto;
            if st.auto {
                st.combo = 0;
                st.hits = [0; COMBOS];
                apply_combo(st);
                st.combo_t0 = (api.uptime_100us)();
            }
        }
        2 => st.gain = (st.gain + 1) & 3,
        3 => st.invert = !st.invert,
        4 => st.pre = (st.pre + 1) & 3,
        5 => st.wide = !st.wide,
        6 => {
            st.probe = !st.probe;
            st.full = true;
            st.dirty = true;
            return AppResult::Continue;
        }
        0 => st.freq = (st.freq + 1) % FREQS.len() as u8,
        KEY_MENU => {
            st.syncs = 0;
            st.captures = 0;
            st.good = 0;
            st.timeouts = 0;
            st.raw_len = 0;
            st.sqs = 0;
        }
        KEY_UP => st.sel = st.sel.saturating_sub(1),
        KEY_DOWN => {
            if st.sel + 1 < st.count {
                st.sel += 1
            }
        }
        _ => return AppResult::Continue,
    }
    if matches!(id, 0 | 5) {
        tune(api, st);
    } else if id <= 4 || id >= 7 {
        modem_on(api, st);
    }
    st.dirty = true;
    AppResult::Continue
}

fn apply_combo(st: &mut State) {
    let c = st.combo as usize;
    st.rxm = (c & 7) as u8;
    st.bw = BWS[(c >> 3) & 3];
    st.invert = c >> 5 != 0;
}

/// Beste Kombination der Auto-Suche (Index, Treffer).
fn best(st: &State) -> (usize, u8) {
    let mut b = (0usize, 0u8);
    for (i, &h) in st.hits.iter().enumerate() {
        if h > b.1 {
            b = (i, h);
        }
    }
    b
}

fn tick(api: &Api) -> AppResult {
    let st = state();
    st.tick = st.tick.wrapping_add(1);
    // Pegel jede Runde; nur die Zeile wird neu gezeichnet
    let r = (api.read_rssi)();
    if r != st.rssi {
        st.rssi = r;
        st.rssi_dirty = true;
    }
    if st.auto && (api.uptime_100us)().wrapping_sub(st.combo_t0) > AUTO_DWELL_100US {
        st.combo = (st.combo + 1) % COMBOS as u8;
        apply_combo(st);
        modem_on(api, st);
        st.combo_t0 = (api.uptime_100us)();
        st.dirty = true;
    }
    if st.probe && st.tick % 2 == 0 {
        nf_measure(api, st);
        st.dirty = true;
    }
    for _ in 0..4 {
        let m = pending(api);
        if m == 0 {
            break;
        }
        if m & IRQ_SQ != 0 {
            st.sqs = st.sqs.wrapping_add(1);
            st.dirty = true;
        }
        if m & IRQ_SYNC != 0 {
            st.syncs = st.syncs.wrapping_add(1);
            if st.auto {
                let h = &mut st.hits[st.combo as usize];
                *h = h.saturating_add(1);
            }
            capture(api, st, m);
            st.dirty = true;
        } else if m & (IRQ_FULL | IRQ_DONE) != 0 {
            // Daten ohne gemeldeten Sync: trotzdem mitnehmen
            capture(api, st, m);
            st.dirty = true;
        }
    }
    AppResult::Continue
}

/// Liest einen Rahmen aus dem FIFO (blockiert höchstens 2,5 s), dann dekodieren und neu scharf schalten.
fn capture(api: &Api, st: &mut State, first: u16) {
    let mut words = 0usize;
    let mut m = first;
    let t0 = (api.uptime_100us)();
    loop {
        if m & IRQ_FULL != 0 {
            let n = (rd(api, R_FIFO_THR) & 7) as usize;
            for _ in 0..n {
                push_word(st, &mut words, rd(api, R_FIFO));
            }
        }
        if m & IRQ_DONE != 0 {
            while words < RAW_WORDS {
                push_word(st, &mut words, rd(api, R_FIFO));
            }
            break;
        }
        if words >= RAW_WORDS {
            break;
        }
        if (api.uptime_100us)().wrapping_sub(t0) > CAPTURE_TIMEOUT_100US {
            st.timeouts = st.timeouts.wrapping_add(1);
            break;
        }
        m = pending(api);
    }
    rearm(api);
    wr(api, R_INT, 0);
    if words > 0 {
        st.captures = st.captures.wrapping_add(1);
        st.raw_len = (words * 2) as u16;
        decode(st);
    }
}

fn adc_read0() -> u16 {
    unsafe {
        let q = core::ptr::read_volatile(ADC_OSQ3);
        core::ptr::write_volatile(ADC_OSQ3, q & !0x1F); // Kanal 0 = PA0
        let c = core::ptr::read_volatile(ADC_CTRL2);
        core::ptr::write_volatile(ADC_CTRL2, c | (1 << 22)); // Wandlung starten
        let mut n = 0u32;
        while core::ptr::read_volatile(ADC_STS) & 2 == 0 && n < 10_000 {
            n += 1;
        }
        (core::ptr::read_volatile(ADC_ODT) & 0xFFFF) as u16
    }
}

/// NF_N Werte so schnell wie möglich; Rate aus der Uhr, Frequenz aus Nulldurchgängen um den Mittelwert.
fn nf_measure(api: &Api, st: &mut State) {
    st.nf_sq = (api.squelch_open)();
    let t0 = (api.uptime_100us)();
    for i in 0..NF_N {
        st.nf[i] = adc_read0();
    }
    let dt = (api.uptime_100us)().wrapping_sub(t0).max(1);
    st.nf_rate = NF_N as u32 * 10_000 / dt;
    let (mut lo, mut hi, mut sum) = (u16::MAX, 0u16, 0u32);
    for &v in st.nf.iter() {
        lo = lo.min(v);
        hi = hi.max(v);
        sum += v as u32;
    }
    st.nf_min = lo;
    st.nf_max = hi;
    let mean = (sum / NF_N as u32) as i32;
    let hyst = ((hi - lo) as i32 / 8).max(4);
    let mut above = st.nf[0] as i32 > mean;
    let mut cross = 0u32;
    for &v in st.nf.iter() {
        let v = v as i32;
        if above && v < mean - hyst {
            above = false;
            cross += 1;
        } else if !above && v > mean + hyst {
            above = true;
            cross += 1;
        }
    }
    // zwei Durchgänge je Schwingung
    st.nf_hz = cross * st.nf_rate / (2 * NF_N as u32);
}

fn draw_probe(api: &Api, st: &State) {
    let mut l = Line::new();
    l.s(b"NF an PA0 (Mikro/VOX)");
    l.show(api, 17, SKY, BLACK);
    let mut l = Line::new();
    l.s(b"Min ").u(st.nf_min as u32).s(b" Max ").u(st.nf_max as u32);
    l.show(api, 29, WHITE, BLACK);
    let mut l = Line::new();
    l.s(b"Hub ").u((st.nf_max - st.nf_min) as u32).s(b"  ca. ").u(st.nf_hz).s(b" Hz");
    l.show(api, 41, if st.nf_max - st.nf_min > 60 { GREEN } else { WHITE }, BLACK);
    let mut l = Line::new();
    l.s(b"Rate ").u(st.nf_rate).s(b"/s  ").s(if st.nf_sq { b"Signal" } else { b"Ruhe  " });
    l.show(api, 53, GRAY, BLACK);
    // Kurve: 156 Werte, auf den Messbereich gestreckt
    (api.fill_rect)(0, 65, 160, 50, BLACK);
    (api.fill_rect)(0, 65, 160, 1, TITLE_BG);
    let span = (st.nf_max - st.nf_min).max(16) as i32;
    let mut py = 0i16;
    for x in 0..156usize {
        let v = (st.nf[x] - st.nf_min) as i32;
        let y = 112 - (v * 44 / span) as i16;
        if x > 0 {
            (api.draw_line)(x as i16 + 1, py, x as i16 + 2, y, ORANGE);
        }
        py = y;
    }
    let mut l = Line::new();
    l.s(b"6 zurueck  0 Frequenz");
    l.show(api, 117, GRAY, BLACK);
}

fn push_word(st: &mut State, words: &mut usize, w: u16) {
    if *words < RAW_WORDS {
        st.raw[*words * 2] = (w >> 8) as u8;
        st.raw[*words * 2 + 1] = w as u8;
        *words += 1;
    }
}

fn decode(st: &mut State) {
    let nbits = st.raw_len as usize * 8;
    for v in 0..4u8 {
        if let Some(n) = ax25::find_frame(&st.raw, nbits, v, &mut st.frame) {
            let mut p = EMPTY_PKT;
            ax25::parse(&st.frame[..n - 2], &mut p.head, &mut p.hl, &mut p.info, &mut p.il);
            let mut i = HIST - 1;
            while i > 0 {
                st.hist[i] = st.hist[i - 1];
                i -= 1;
            }
            st.hist[0] = p;
            if (st.count as usize) < HIST {
                st.count += 1;
            }
            st.sel = 0;
            st.good = st.good.wrapping_add(1);
            return;
        }
    }
}

// ---------- Anzeige ----------

struct Line {
    b: [u8; COLS],
    n: usize,
}

impl Line {
    fn new() -> Self {
        Line { b: [b' '; COLS], n: 0 }
    }
    fn s(&mut self, s: &[u8]) -> &mut Self {
        for &c in s {
            if self.n < COLS {
                self.b[self.n] = c;
                self.n += 1;
            }
        }
        self
    }
    fn u(&mut self, v: u32) -> &mut Self {
        let mut tmp = [0u8; 10];
        let mut i = tmp.len();
        let mut v = v;
        loop {
            i -= 1;
            tmp[i] = b'0' + (v % 10) as u8;
            v /= 10;
            if v == 0 {
                break;
            }
        }
        self.s(&tmp[i..])
    }
    fn hex(&mut self, v: u8) -> &mut Self {
        const H: &[u8; 16] = b"0123456789ABCDEF";
        self.s(&[H[(v >> 4) as usize], H[(v & 15) as usize]])
    }
    fn show(&self, api: &Api, y: i16, fg: u16, bg: u16) {
        (api.draw_text)(2, y, self.b.as_ptr(), COLS as u16, fg, bg, F6);
    }
}

fn draw(api: &Api) -> AppResult {
    let st = state();
    if st.full {
        (api.fill_rect)(0, 0, 160, 128, BLACK);
        st.full = false;
        st.dirty = true;
    }
    if !st.dirty {
        // Pegel jede Runde, aber nur diese Zeile
        if st.rssi_dirty && !st.probe {
            draw_pegel(api, st);
        }
        st.rssi_dirty = false;
        return AppResult::Continue;
    }
    st.dirty = false;
    st.rssi_dirty = false;

    // Titel: APRS und Frequenz
    (api.fill_rect)(0, 0, 160, 14, TITLE_BG);
    let mut t = Line::new();
    let f = FREQS[st.freq as usize] / 1000;
    t.s(b"APRS-Test ").u(f / 1000).s(b".");
    let k = f % 1000;
    t.s(&[b'0' + (k / 100) as u8, b'0' + (k / 10 % 10) as u8, b'0' + (k % 10) as u8]);
    t.s(if st.wide { b" FM" } else { b" NFM" });
    (api.draw_text)(4, 2, t.b.as_ptr(), t.n as u16, WHITE, TITLE_BG, F6);
    if st.probe {
        draw_probe(api, st);
        return AppResult::Continue;
    }

    let mut l = Line::new();
    l.s(b"Rx").u(st.rxm as u32).s(b" Bw").u(st.bw as u32).s(b" V").u(st.gain as u32);
    l.s(b" P").u(st.pre as u32).s(if st.invert { b" 01" } else { b" FE" });
    l.s(if st.sync4 { b" Sync4" } else { b" Sync2" });
    l.show(api, 17, SKY, BLACK);

    let mut l = Line::new();
    l.s(b"Sync ").u(st.syncs as u32).s(b" Dat ").u(st.captures as u32);
    l.s(b" CRC ").u(st.good as u32).s(b" Sq ").u(st.sqs as u32);
    l.show(api, 29, if st.good > 0 { GREEN } else { WHITE }, BLACK);

    draw_pegel(api, st);

    // Rohbytes der letzten Aufnahme (zeigt, ob überhaupt Bits ankommen)
    let mut l = Line::new();
    l.s(b"Roh");
    for i in 0..7usize.min(st.raw_len as usize) {
        l.s(b" ").hex(st.raw[i]);
    }
    if st.raw_len == 0 {
        l.s(b": noch nichts");
    }
    l.show(api, 53, ORANGE, BLACK);

    (api.fill_rect)(0, 65, 160, 1, TITLE_BG);
    if st.count == 0 {
        let mut l = Line::new();
        l.s(b"Warte auf APRS ...");
        l.show(api, 68, GRAY, BLACK);
        let mut l = Line::new();
        let mut l2 = Line::new();
        if st.auto {
            l.s(b"Auto ").u(st.combo as u32 + 1).s(b"/").u(COMBOS as u32).s(b", 20 s je");
            let (i, h) = best(st);
            if h > 0 {
                l2.s(b"Beste: Rx").u((i & 7) as u32).s(b" Bw").u(BWS[(i >> 3) & 3] as u32);
                l2.s(if i >> 5 != 0 { b" 01" } else { b" FE" }).s(b" Sync ").u(h as u32);
            } else {
                l2.s(b"noch kein Sync");
            }
        } else {
            l.s(b"9 = Auto-Suche starten");
        }
        l.show(api, 80, if st.auto { YELLOW } else { GRAY }, BLACK);
        l2.show(api, 92, GREEN, BLACK);
        Line::new().show(api, 104, WHITE, BLACK);
    } else {
        let p = &st.hist[st.sel as usize];
        let mut l = Line::new();
        l.u(st.sel as u32 + 1).s(b"/").u(st.count as u32).s(b" ").s(&p.head[..p.hl as usize]);
        l.show(api, 68, YELLOW, BLACK);
        for (row, y) in [80i16, 92, 104].iter().enumerate() {
            let a = (row * COLS).min(p.il as usize);
            let b = ((row + 1) * COLS).min(p.il as usize);
            let mut l = Line::new();
            l.s(&p.info[a..b]);
            l.show(api, *y, WHITE, BLACK);
        }
    }
    let mut l = Line::new();
    l.s(b"1Rx 7Bw 8Syn 9Auto 6NF");
    l.show(api, 117, GRAY, BLACK);
    AppResult::Continue
}

/// Pegel in dBm mit Balken (-130 … -50 dBm), grün ab offener Rauschsperre-typischen -110 dBm.
fn draw_pegel(api: &Api, st: &State) {
    let dbm = st.rssi as i32 - RSSI_DBM_BASE;
    let mut l = Line::new();
    if dbm < 0 {
        l.s(b"-").u((-dbm) as u32);
    } else {
        l.u(dbm as u32);
    }
    l.s(b"dBm");
    l.n = 8;
    (api.draw_text)(2, 41, l.b.as_ptr(), 8, WHITE, BLACK, F6);
    let w = ((dbm + 130).clamp(0, 80) * 104 / 80) as u16;
    (api.fill_rect)(52, 42, w, 8, if dbm > -110 { GREEN } else { SKY });
    (api.fill_rect)(52 + w as i16, 42, 104 - w, 8, TITLE_BG);
}

#[cfg(target_os = "none")]
#[panic_handler]
fn panic(_info: &core::panic::PanicInfo) -> ! {
    unsafe {
        let ptr = API_PTR;
        if !ptr.is_null() {
            ((*ptr).app_fault)(0);
        }
    }
    loop {}
}

/// Nur für den PC-Simulator (`sim/`): Beispielzustände für die Bildschirmfotos.
/// 0 = wartet (Rohbytes kommen an, noch keine CRC), 1 = Paket dekodiert.
#[cfg(not(target_os = "none"))]
pub fn sim_scene(api: &Api, scene: u8) {
    let st = state();
    st.full = true;
    st.dirty = true;
    st.rssi = 87;
    st.raw = [0; RAW_LEN];
    st.probe = scene == 2;
    if scene == 2 {
        // Beispiel: 1200-Hz-Ton mit 12 kHz abgetastet
        let tab: [i32; 10] = [0, 59, 95, 95, 59, 0, -59, -95, -95, -59];
        for i in 0..NF_N {
            st.nf[i] = (2048 + tab[i % 10] * 3 / 2 + (i as i32 * 7 % 11) - 5) as u16;
        }
        st.nf_min = 1900;
        st.nf_max = 2196;
        st.nf_hz = 1200;
        st.nf_rate = 12000;
        st.nf_sq = true;
    } else if scene == 0 {
        st.syncs = 3;
        st.captures = 3;
        st.raw_len = RAW_LEN as u16;
        st.raw[..7].copy_from_slice(&[0xFE, 0xFE, 0xFD, 0x3A, 0xC4, 0x51, 0x9E]);
        st.count = 0;
        st.sqs = 5;
        st.rssi = 62;
        st.auto = true;
        st.combo = 13;
        apply_combo(st);
        st.hits[5] = 2;
        st.hits[13] = 1;
    } else {
        st.syncs = 14;
        st.captures = 14;
        st.good = 2;
        st.raw_len = RAW_LEN as u16;
        st.raw[..7].copy_from_slice(&[0xFE, 0xFE, 0xFE, 0x81, 0x7E, 0x2B, 0x40]);
        let mut p = EMPTY_PKT;
        let head = b"DL1ABC-9>APRS";
        p.head[..head.len()].copy_from_slice(head);
        p.hl = head.len() as u8;
        let info = b"!5130.00N/00700.00E>N8 K5Plus mobil 144.800 MHz";
        p.info[..info.len()].copy_from_slice(info);
        p.il = info.len() as u8;
        st.hist[0] = p;
        let mut q = EMPTY_PKT;
        let head = b"DB0XYZ-10>APNU19";
        q.head[..head.len()].copy_from_slice(head);
        q.hl = head.len() as u8;
        st.hist[1] = q;
        st.count = 2;
        st.sel = 0;
    }
    draw(api);
}
