use cortex_m::peripheral::SYST;

use crate::device::radio::{free_channel, BandLock, Power};

/// N8: Höchstsendezeit auf PMR446/Freenet (auch wenn TOT aus ist)
const FREE_TOT_SECONDS: u16 = 180;

use super::{
    App, Mode, DUAL_STANDBY_HOLD_TICKS, TICKS_PER_SECOND,
    VOX_HOLD_AFTER_PTT_TICKS,
};

fn resolve_ani_target(app: &mut App) -> Option<[u8; 3]> {
    if let Some(id) = app.ani_target_override {
        return Some(id);
    }
    let idx = app.sides[app.master].ani_target?;
    let contact = app.storage.read_contact(idx);
    (!contact.is_empty()).then(|| contact.id())
}

/// `false` = Leistung ließ sich nicht wie verlangt begrenzen (keine Kalibrierung) → nicht senden.
fn reload_pa_calibration(app: &mut App, tx_freq_hz: u32, power: Power, cap_cw: Option<u16>) -> bool {
    app.radio
        .apply_pa_calibration(&mut app.storage, tx_freq_hz, power);
    // N8: fixed power in watts, interpolated from this radio's own APC
    // calibration (LOW = 2 W, MID = 5 W, HIGH = 8 W); below 2 W the output
    // follows the square of the APC target. `cap_cw`: Obergrenze (PMR/Freenet 0,5 W).
    let cw = match (app.settings.fixed_power_cw(), cap_cw) {
        (Some(a), Some(c)) => Some(a.min(c)),
        (a, c) => a.or(c),
    };
    if let Some(cw) = cw {
        let mut apc = [0u32; 3];
        for (i, p) in [Power::Low, Power::Mid, Power::High].into_iter().enumerate() {
            match app.storage.read_pa_calibration(tx_freq_hz, p) {
                Some(v) if v != 0 && v != 0xFF => apc[i] = v as u32,
                _ => return cap_cw.is_none(),
            }
        }
        let w = cw as u32;
        let t = if w <= 200 {
            isqrt(apc[0] * apc[0] * w / 200)
        } else if w <= 500 {
            apc[0] + (apc[1].saturating_sub(apc[0])) * (w - 200) / 300
        } else {
            apc[1] + (apc[2].saturating_sub(apc[1])) * (w.min(800) - 500) / 300
        };
        app.radio.set_pa_target(t.clamp(1, 255) as u8);
    }
    true
}

fn isqrt(n: u32) -> u32 {
    let mut x = 0u32;
    while (x + 1) * (x + 1) <= n {
        x += 1;
    }
    x
}

pub(super) fn set_ptt(app: &mut App, syst: &mut SYST, pressed: bool) {
    app.note_power_save_activity(syst);
    app.note_backlight_activity();
    if pressed && !app.transmitting {
        // An overlay app owns the radio config while it runs, so reloading
        // the VFO side config here would undo it.
        let external = matches!(app.mode, Mode::External(_));
        if app.mode != Mode::Standby && !external {
            return;
        }
        // An overlay app has to opt in before the PTT key can key the
        // transmitter, and a satellite tracker on an RX-only bird never does.
        if external && !super::overlay::tx_enabled() {
            return;
        }
        if app.settings.tx_forbid {
            return;
        }
        if app.settings.busy_lock && app.radio.rssi_open() {
            return;
        }

        let (tx_freq_hz, power) = if external {
            (app.radio.tx_freq_hz(), app.radio.power())
        } else {
            // DW (TDR-AB): transmit on the side that just received, or on
            // a fixed side; without dual-standby always on the master side.
            let side = if app.dual_standby {
                match app.settings.tdr_ab {
                    1 => 0,
                    2 => 1,
                    _ => app.dw_active.unwrap_or(app.master),
                }
            } else {
                app.master
            };
            app.watching = side;
            let s = &app.sides[side];
            let tx_freq_hz = s.cfg.tx_freq_hz;
            let power = s.cfg.power;
            app.radio.set_frequency(s.cfg.freq_hz);
            app.radio.set_tx_frequency(tx_freq_hz);
            app.radio.set_power(power);
            app.radio.set_subaudio_tx(s.cfg.subaudio_tx);
            app.radio.set_subaudio_rx(s.cfg.subaudio_rx);
            app.radio.set_modulation(s.cfg.modulation);
            (tx_freq_hz, power)
        };
        // N8 Freifunk (FLOCK CE+PMR/FN): PMR446/Freenet nur auf Kanalfrequenzen, simplex, schmal, ≤ 0,5 W
        let free = if BandLock::from_u8(app.settings.band_lock) == BandLock::CeFree {
            free_channel(tx_freq_hz)
        } else {
            0
        };
        if free != 0 {
            app.radio.set_wide_bandwidth(false);
        }
        app.tx_free = free == 1;
        let ok = free != 2
            && (free == 0 || app.radio.freq_hz() == tx_freq_hz)
            && reload_pa_calibration(app, tx_freq_hz, power, (free == 1).then_some(50));
        if ok && app.radio.enter_tx(syst) {
            app.transmitting = true;
            app.tot_ticks = 0;
            app.tx_prohibited = false;
            if let Some(dial) = app.dtmf_dial.take() {
                let digits = &dial.digits[..dial.len];
                if dial.len == 3 {
                    let target = [digits[0], digits[1], digits[2]];
                    app.ani_target_override = Some(target);
                    app.radio.send_ani(syst, target);
                } else if dial.len > 0 {
                    app.radio.send_dtmf_digits(syst, digits);
                }
            } else if app.settings.ani_tx && !external {
                if let Some(target) = resolve_ani_target(app) {
                    app.radio.send_ani(syst, target);
                }
            }
        } else {
            app.tx_prohibited = true;
        }
    } else if pressed {
        app.vox_active = false;
        app.vox_work_dly = 0;
    } else {
        // PTT released.
        app.tx_prohibited = false;
        if app.transmitting {
            app.transmitting = false;
            if app.rtone_sounding {
                app.rtone_sounding = false;
            }
            app.radio.end_tx(syst);
            // stay on the side we just talked on and wait for the answer
            app.dual_hold_ticks = DUAL_STANDBY_HOLD_TICKS;
            if !matches!(app.mode, Mode::External(_)) {
                app.dw_active = Some(app.watching);
            }
            app.vox_det_dly = VOX_HOLD_AFTER_PTT_TICKS;
            app.vox_work_dly = 0;
            app.vox_active = false;
        }
    }
}

pub(super) fn poll_tot(app: &mut App, syst: &mut SYST, ticks: u16) {
    let mut secs = app.settings.tot_seconds();
    if app.tx_free && (secs == 0 || secs > FREE_TOT_SECONDS) {
        secs = FREE_TOT_SECONDS;
    }
    if !app.is_transmitting() || secs == 0 {
        return;
    }
    app.tot_ticks = app.tot_ticks.saturating_add(ticks);
    let limit = secs * TICKS_PER_SECOND;
    if app.tot_ticks >= limit {
        set_ptt(app, syst, false);
    }
}
