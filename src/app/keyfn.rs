use super::{scan, App};
use cortex_m::peripheral::SYST;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum KeyFunction {
    None,
    WideNarrow,
    Monitor,
    Mode,
    TxTone,
    Scan,
    Power,
    Flashlight,
    Reverse,
    FmApp,
    SearchApp,
}

pub(super) fn from_u8(v: u8) -> KeyFunction {
    match v {
        1 => KeyFunction::WideNarrow,
        2 => KeyFunction::Monitor,
        3 => KeyFunction::Mode,
        4 => KeyFunction::TxTone,
        5 => KeyFunction::FmApp,
        6 => KeyFunction::Scan,
        7 => KeyFunction::Power,
        8 => KeyFunction::Flashlight,
        9 => KeyFunction::SearchApp,
        10 => KeyFunction::Reverse,
        _ => KeyFunction::None,
    }
}

pub(super) fn invoke(app: &mut App, syst: &mut SYST, func: KeyFunction) {
    match func {
        KeyFunction::None | KeyFunction::TxTone => {}
        KeyFunction::WideNarrow => app.toggle_wide_narrow(syst),
        KeyFunction::Monitor => app.radio.toggle_monitor(),
        KeyFunction::Mode => app.toggle_modulation(syst),
        KeyFunction::FmApp => super::launcher::launch_by_name(app, syst, "FM"),
        KeyFunction::SearchApp => super::launcher::launch_by_name(app, syst, "SEARCH"),
        KeyFunction::Scan => scan::enter(app, syst),
        KeyFunction::Power => app.toggle_power(syst),
        KeyFunction::Flashlight => app.flashlight.toggle(),
        KeyFunction::Reverse => app.toggle_reverse(syst),
    }
}
