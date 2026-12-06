#[path = "../../../apps/aprs/src/ax25.rs"]
pub mod ax25;

#[cfg(test)]
mod tests {
    use super::ax25::*;

    fn fcs(d: &[u8]) -> u16 {
        let mut crc: u16 = 0xFFFF;
        for &b in d {
            crc ^= b as u16;
            for _ in 0..8 {
                crc = if crc & 1 != 0 { (crc >> 1) ^ 0x8408 } else { crc >> 1 };
            }
        }
        !crc
    }

    fn addr(call: &str, ssid: u8, last: bool) -> Vec<u8> {
        let mut v: Vec<u8> = call.bytes().chain(std::iter::repeat(b' ')).take(6).map(|c| c << 1).collect();
        v.push(0x60 | (ssid << 1) | last as u8);
        v
    }

    /// Rahmen → Bits auf dem Funk (Flags, Stopfen, NRZI) wie ein APRS-Sender.
    fn air_bits(frame: &[u8], flags_before: usize, start_level: u8) -> Vec<u8> {
        let mut data = Vec::new();
        for _ in 0..flags_before {
            data.extend((0..8).map(|i| (0x7Eu8 >> i) & 1));
        }
        let mut ones = 0;
        for &byte in frame {
            for i in 0..8 {
                let b = (byte >> i) & 1;
                data.push(b);
                if b == 1 {
                    ones += 1;
                    if ones == 5 {
                        data.push(0);
                        ones = 0;
                    }
                } else {
                    ones = 0;
                }
            }
        }
        for _ in 0..3 {
            data.extend((0..8).map(|i| (0x7Eu8 >> i) & 1));
        }
        let mut level = start_level;
        data.iter()
            .map(|&b| {
                if b == 0 {
                    level ^= 1;
                }
                level
            })
            .collect()
    }

    /// Bits so in Bytes packen, wie Variante `v` sie wieder ausliest.
    fn pack(bits: &[u8], v: u8) -> Vec<u8> {
        let mut out = vec![0u8; (bits.len() + 15) / 16 * 2];
        for (i, &b) in bits.iter().enumerate() {
            let mut byte = i / 8;
            if v & 1 != 0 {
                byte ^= 1;
            }
            let sh = if v & 2 != 0 { i % 8 } else { 7 - i % 8 };
            out[byte] |= b << sh;
        }
        out
    }

    fn sample() -> Vec<u8> {
        let mut f = addr("APRS", 0, false);
        f.extend(addr("DL1ABC", 9, false));
        f.extend(addr("WIDE1", 1, true));
        f.extend([0x03, 0xF0]);
        // viele Einsen (0x7E/0xFF im Text) erzwingen Stopfbits
        f.extend(b"!5130.00N/00700.00E-N8 Test ~~~\xFF");
        let c = fcs(&f);
        f.extend([c as u8, (c >> 8) as u8]);
        f
    }

    #[test]
    fn decodes_all_variants_and_polarities() {
        let f = sample();
        for v in 0..4u8 {
            for level in 0..2u8 {
                for skip in 0..8usize {
                    // Sync greift mitten in der Präambel: ein paar Bits fehlen vorn
                    let bits = air_bits(&f, 6, level);
                    let raw = pack(&bits[skip..], v);
                    let mut frame = [0u8; 330];
                    let got = (0..4u8).find_map(|w| find_frame(&raw, raw.len() * 8, w, &mut frame));
                    let n = got.unwrap_or_else(|| panic!("nicht gefunden v={v} level={level} skip={skip}"));
                    assert_eq!(&frame[..n], &f[..], "v={v} level={level} skip={skip}");
                }
            }
        }
    }

    #[test]
    fn parses_header_and_info() {
        let f = sample();
        let (mut head, mut hl, mut info, mut il) = ([0u8; HEAD_LEN], 0u8, [0u8; INFO_LEN], 0u8);
        parse(&f[..f.len() - 2], &mut head, &mut hl, &mut info, &mut il);
        assert_eq!(&head[..hl as usize], b"DL1ABC-9>APRS");
        assert!(info[..il as usize].starts_with(b"!5130.00N/00700.00E-N8 Test ~~~"));
    }

    #[test]
    fn rejects_bad_crc() {
        let mut f = sample();
        f[20] ^= 0x10;
        let raw = pack(&air_bits(&f, 6, 0), 0);
        let mut frame = [0u8; 330];
        assert!((0..4u8).all(|w| find_frame(&raw, raw.len() * 8, w, &mut frame).is_none()));
    }

    /// Das Sync-Wort FE FE FE FE steht in jeder Flag-Präambel (Periode 8), egal wo sie beginnt.
    #[test]
    fn flag_preamble_contains_sync_word() {
        for level in 0..2u8 {
            let bits = air_bits(&[], 8, level);
            let pat: Vec<u8> = [0xFEu8; 4].iter().flat_map(|&b| (0..8).rev().map(move |i| (b >> i) & 1)).collect();
            let inv: Vec<u8> = pat.iter().map(|b| b ^ 1).collect();
            let has = |p: &Vec<u8>| bits.windows(32).any(|w| w == &p[..]);
            assert!(has(&pat) || has(&inv));
            assert!(has(&pat) != has(&inv), "genau eine Polarität passt");
        }
    }
}
