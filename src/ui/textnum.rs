//! N8: Zahlen in Text, ohne core::fmt (gemeinsam für Firmware und Simulator).

/// N8: Zahl ausgeben ohne core::fmt (spart ~2 KB Flash). `width` = Mindestbreite, aufgefüllt mit `pad`;
/// `base` 8, 10 oder 16 (Großbuchstaben).
#[inline(never)]
pub fn num(w: &mut dyn core::fmt::Write, mut v: u32, width: usize, pad: u8, base: u32) {
    let mut b = [0u8; 12];
    let mut i = b.len();
    loop {
        let d = (v % base) as u8;
        i -= 1;
        b[i] = if d < 10 { b'0' + d } else { b'A' + d - 10 };
        v /= base;
        if v == 0 {
            break;
        }
    }
    while b.len() - i < width && i > 0 {
        i -= 1;
        b[i] = pad;
    }
    let _ = w.write_str(unsafe { core::str::from_utf8_unchecked(&b[i..]) });
}

/// Dezimalzahl, `width` Stellen mit führenden Nullen.
pub fn dec(w: &mut dyn core::fmt::Write, v: u32, width: usize) {
    num(w, v, width, b'0', 10);
}

/// Vorzeichenbehaftete Dezimalzahl.
pub fn sdec(w: &mut dyn core::fmt::Write, v: i32) {
    if v < 0 {
        let _ = w.write_str("-");
    }
    num(w, v.unsigned_abs(), 0, b'0', 10);
}
