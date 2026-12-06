//! AX.25 aus dem Rohbitstrom des FSK-Modems: NRZI, Flags, Stopfbits, CRC-16/X.25, Adressen.
//! Ohne Abhängigkeiten, damit `tools/aprs_test` es auf dem PC prüfen kann.

pub const HEAD_LEN: usize = 24;
pub const INFO_LEN: usize = 78;

/// Rohbit `i` in Variante `v`: bit0 = Bytes im 16-Bit-Wort tauschen, bit1 = LSB zuerst.
pub fn raw_bit(raw: &[u8], i: usize, v: u8) -> u8 {
    let mut byte = i / 8;
    if v & 1 != 0 {
        byte ^= 1;
    }
    let bit = i % 8;
    let sh = if v & 2 != 0 { bit } else { 7 - bit };
    (raw[byte] >> sh) & 1
}

/// NRZI rückgängig, Flags suchen, Stopfbits entfernen. Gibt die Länge (mit FCS) des ersten
/// Rahmens mit gültiger CRC zurück; der Rahmen steht dann in `frame`.
pub fn find_frame(raw: &[u8], nbits: usize, v: u8, frame: &mut [u8]) -> Option<usize> {
    if nbits == 0 {
        return None;
    }
    let mut prev = raw_bit(raw, 0, v);
    let mut ones = 0u8;
    let mut in_frame = false;
    let mut acc = 0u8;
    let mut bits = 0usize;
    let mut n = 0usize;
    for i in 1..nbits {
        let r = raw_bit(raw, i, v);
        let b = (r == prev) as u8;
        prev = r;
        if b == 1 {
            ones += 1;
            if ones > 6 {
                in_frame = false;
                continue;
            }
        } else {
            let o = ones;
            ones = 0;
            if o == 6 {
                // Flag: seine führende 0 und die sechs Einsen stecken noch unvollständig in `acc`
                if in_frame && bits % 8 == 7 && n >= 18 && crc_ok(&frame[..n]) {
                    return Some(n);
                }
                in_frame = true;
                bits = 0;
                n = 0;
                continue;
            }
            if o == 5 {
                continue; // Stopfbit
            }
        }
        if in_frame {
            acc = (acc >> 1) | (b << 7);
            bits += 1;
            if bits % 8 == 0 {
                if n < frame.len() {
                    frame[n] = acc;
                    n += 1;
                } else {
                    in_frame = false;
                }
            }
        }
    }
    None
}

pub fn crc_ok(d: &[u8]) -> bool {
    let mut crc: u16 = 0xFFFF;
    for &b in d {
        crc ^= b as u16;
        for _ in 0..8 {
            crc = if crc & 1 != 0 { (crc >> 1) ^ 0x8408 } else { crc >> 1 };
        }
    }
    crc == 0xF0B8
}

/// Rahmen ohne FCS → „QUELLE>ZIEL“ und Infofeld als Text.
pub fn parse(f: &[u8], head: &mut [u8; HEAD_LEN], hl: &mut u8, info: &mut [u8; INFO_LEN], il: &mut u8) {
    let mut h = 0usize;
    let mut end = 0usize;
    while end + 7 <= f.len() {
        end += 7;
        if f[end - 1] & 1 != 0 {
            break;
        }
    }
    if end >= 14 {
        call(&f[7..14], head, &mut h);
        if h < HEAD_LEN {
            head[h] = b'>';
            h += 1;
        }
        call(&f[0..7], head, &mut h);
    }
    *hl = h as u8;
    let body = if end + 2 <= f.len() { &f[end + 2..] } else { &[][..] };
    let mut n = 0usize;
    for &c in body {
        if n >= INFO_LEN {
            break;
        }
        info[n] = if (0x20..0x7F).contains(&c) { c } else { b'.' };
        n += 1;
    }
    *il = n as u8;
}

fn call(a: &[u8], out: &mut [u8; HEAD_LEN], len: &mut usize) {
    for &c in &a[..6] {
        let ch = c >> 1;
        if ch != b' ' && *len < HEAD_LEN {
            out[*len] = ch;
            *len += 1;
        }
    }
    let ssid = (a[6] >> 1) & 0x0F;
    if ssid != 0 && *len + 3 <= HEAD_LEN {
        out[*len] = b'-';
        *len += 1;
        if ssid >= 10 {
            out[*len] = b'1';
            *len += 1;
        }
        out[*len] = b'0' + ssid % 10;
        *len += 1;
    }
}
