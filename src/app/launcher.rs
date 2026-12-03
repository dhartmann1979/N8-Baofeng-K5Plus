use super::overlay;
use super::{App, Mode};

/// Every launcher slot is an overlay app now
pub fn total_item_count() -> usize {
    overlay::SLOT_COUNT as usize
}

pub fn label_at(app: &mut App, index: usize, w: &mut dyn core::fmt::Write) {
    overlay::slot_name(app, index as u8, w);
}

pub fn is_available_at(app: &mut App, index: usize) -> bool {
    overlay::slot_valid(app, index as u8)
}

/// N8: Menü öffnen und merken, ob überhaupt Apps aufgespielt sind.
pub fn open_menu(app: &mut App) {
    app.launcher_no_apps = (0..total_item_count()).all(|i| !is_available_at(app, i));
    app.input.clear();
    app.mode = Mode::AppMenu;
}

struct NameEq<'n> {
    want: &'n [u8],
    pos: usize,
    ok: bool,
}

impl core::fmt::Write for NameEq<'_> {
    fn write_str(&mut self, s: &str) -> core::fmt::Result {
        for &b in s.as_bytes() {
            self.ok &= self.want.get(self.pos) == Some(&b);
            self.pos += 1;
        }
        Ok(())
    }
}

/// N8: App mit diesem Namen starten (Kurztasten FM/SEARCH). Fehlt sie, öffnet sich das Menü mit Hinweis.
pub fn launch_by_name(app: &mut App, syst: &mut cortex_m::peripheral::SYST, name: &str) {
    for slot in 0..total_item_count() {
        if !is_available_at(app, slot) {
            continue;
        }
        let mut eq = NameEq { want: name.as_bytes(), pos: 0, ok: true };
        label_at(app, slot, &mut eq);
        if eq.ok && eq.pos == name.len() {
            app.launcher_index = slot;
            overlay::enter(app, syst, slot as u8);
            return;
        }
    }
    open_menu(app);
}
