//! N8-Absturzprotokoll (nach dem Vorbild des N8-GD-88): Ein Fehler (HardFault, Panik,
//! App-Fehler) legt vor dem Neustart einen Eintrag in einem RAM-Bereich ab, den der Start
//! nicht löscht (`.uninit`). Der nächste Start zeigt ihn einmal an – so bleibt nach einem
//! Neustart im Betrieb etwas zum Ablesen statt eines stummen Neustarts.
//!
//! Der Eintrag ist mit einer Prüfsumme gesichert: Überschreibt der Bootloader beim Neustart
//! den Bereich, fehlt eben die Anzeige, falsche Werte erscheinen nie.

use core::mem::MaybeUninit;
use core::ptr::{read_volatile, write_volatile};

/// Art des Fehlers
pub const KIND_FAULT: u32 = 1; // HardFault: `addr` = Programmzähler
pub const KIND_PANIC: u32 = 2; // Panik (ohne Ort)
pub const KIND_APP: u32 = 3; // Fehler in einer App: `addr` = Zeile der App

const MAGIC: u32 = 0x4E38_4352; // "N8CR"

#[repr(C)]
#[derive(Clone, Copy)]
struct Rec {
    magic: u32,
    kind: u32,
    addr: u32,
    /// Fehler seit dem Einschalten (bleibt über Neustarts erhalten)
    count: u32,
    /// noch nicht angezeigt
    fresh: u32,
    check: u32,
}

#[unsafe(link_section = ".uninit.N8CRASH")]
static mut REC: MaybeUninit<Rec> = MaybeUninit::uninit();

fn check(r: &Rec) -> u32 {
    (r.magic ^ r.kind.rotate_left(5) ^ r.addr.rotate_left(11) ^ r.count.rotate_left(17) ^ r.fresh)
        .wrapping_mul(0x9E37_79B1)
}

fn load() -> Option<Rec> {
    let r = unsafe { read_volatile(&raw const REC as *const Rec) };
    (r.magic == MAGIC && r.check == check(&r)).then_some(r)
}

fn store(mut r: Rec) {
    r.magic = MAGIC;
    r.check = check(&r);
    unsafe { write_volatile(&raw mut REC as *mut Rec, r) };
}

/// Fehler festhalten (vor dem Neustart, Interrupts sind aus).
pub fn record(kind: u32, addr: u32) {
    let count = load().map_or(0, |r| r.count).saturating_add(1);
    store(Rec { magic: MAGIC, kind, addr, count, fresh: 1, check: 0 });
}

/// Beim Start: frisch eingeschaltet (Power-on-Reset) → Zähler verwerfen. Liefert einen noch
/// nicht angezeigten Eintrag als (Art, Adresse/Zeile, Anzahl) und markiert ihn als gesehen.
pub fn take(power_on: bool) -> Option<(u32, u32, u32)> {
    let r = load()?;
    if power_on {
        store(Rec { count: 0, fresh: 0, ..r });
        return None;
    }
    if r.fresh == 0 {
        return None;
    }
    store(Rec { fresh: 0, ..r });
    Some((r.kind, r.addr, r.count))
}
