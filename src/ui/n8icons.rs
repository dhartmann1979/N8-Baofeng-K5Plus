//! N8-Iconset für das 160×128-Display: 12×12 Pixel, einfarbig, in den
//! Farben der N8schicht. Jede Zeile ist als Text gezeichnet ('#' = Punkt)
//! und wird beim Übersetzen in 12-Bit-Masken umgewandelt (24 Byte je Icon).

use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;

pub const SIZE: i32 = 12;

/// N8schicht-Farben (RGB565)
pub const N8_BLUE: Rgb565 = Rgb565::new(1, 33, 31); // #0A84FF
pub const N8_SKY: Rgb565 = Rgb565::new(11, 50, 31); // #5AC8FA
pub const N8_PURPLE: Rgb565 = Rgb565::new(23, 22, 30); // #BF5AF2
pub const N8_YELLOW: Rgb565 = Rgb565::new(31, 53, 1); // #FFD60A
pub const N8_GREEN: Rgb565 = Rgb565::new(6, 52, 11); // #30D158
pub const N8_ORANGE: Rgb565 = Rgb565::new(31, 39, 1); // #FF9F0A
/// N8schicht-CI wie im N8-Portal und im Logosatz: Nachthimmel, Nachtblau, Mond-Gelb,
/// Pille Blau → Lila.
// Am echten Display (ST7735, Gamma des Herstellers) wirken sehr dunkle Blautöne hellblau –
// darum Hintergrund schwarz und die Flächen kräftiger, aber dunkler gewählt.
pub const N8_BG: Rgb565 = Rgb565::BLACK; // Nachthimmel am Gerät
pub const N8_NAVY: Rgb565 = Rgb565::new(2, 6, 12); // Nachtblau (Kopf- und Fußzeilen)
pub const N8_RIM: Rgb565 = Rgb565::new(5, 13, 12); // #2B3566 Linien, Chips
pub const N8_MUTED: Rgb565 = Rgb565::new(17, 40, 26); // #8FA3D0 Nebentext

/// CI-Verlauf der N8-Pille (Blau #0A84FF → Lila #BF5AF2) als Fläche.
pub fn gradient<D>(lcd: &mut D, x: i32, y: i32, w: i32, h: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    use embedded_graphics::primitives::{PrimitiveStyle, Rectangle};
    const STEPS: i32 = 16;
    // Pille dunkler als im Logo, damit sie am Gerät nicht weiß überstrahlt
    let (a, b) = (Rgb565::new(0, 22, 24), Rgb565::new(17, 14, 23));
    let mix = |p: u8, q: u8, i: i32| (p as i32 + (q as i32 - p as i32) * i / (STEPS - 1)) as u8;
    for i in 0..STEPS {
        let x0 = x + w * i / STEPS;
        let x1 = x + w * (i + 1) / STEPS;
        let c = Rgb565::new(mix(a.r(), b.r(), i), mix(a.g(), b.g(), i), mix(a.b(), b.b(), i));
        Rectangle::new(Point::new(x0, y), Size::new((x1 - x0) as u32, h as u32))
            .into_styled(PrimitiveStyle::with_fill(c))
            .draw(lcd)
            .ok();
    }
}

pub struct Icon {
    pub rows: [u16; 12],
    pub color: Rgb565,
}

const fn art(s: &[&str; 12]) -> [u16; 12] {
    let mut rows = [0u16; 12];
    let mut y = 0;
    while y < 12 {
        let b = s[y].as_bytes();
        let mut x = 0;
        while x < 12 && x < b.len() {
            if b[x] == b'#' {
                rows[y] |= 1 << (11 - x);
            }
            x += 1;
        }
        y += 1;
    }
    rows
}

pub static FM: Icon = Icon {
    color: N8_YELLOW,
    rows: art(&[
        "         #  ",
        "        #   ",
        "       #    ",
        "############",
        "#          #",
        "# ### ###  #",
        "# # # # #  #",
        "# ### ###  #",
        "#      ### #",
        "#      ### #",
        "############",
        "            ",
    ]),
};

pub static CHANNELS: Icon = Icon {
    color: N8_SKY,
    rows: art(&[
        "            ",
        "##  ########",
        "##  ########",
        "            ",
        "##  ########",
        "##  ########",
        "            ",
        "##  ########",
        "##  ########",
        "            ",
        "##  #####   ",
        "##  #####   ",
    ]),
};

pub static SATELLITE: Icon = Icon {
    color: N8_PURPLE,
    rows: art(&[
        "      #     ",
        "     #      ",
        "    ####    ",
        "### #### ###",
        "# # #  # # #",
        "############",
        "# # #  # # #",
        "### #### ###",
        "    ####    ",
        "     ##     ",
        "    #  #    ",
        "            ",
    ]),
};

pub static SCAN_TONE: Icon = Icon {
    color: N8_GREEN,
    rows: art(&[
        "    ########",
        "    ########",
        "    #      #",
        "    #      #",
        "    #      #",
        "    #      #",
        "    #      #",
        "  ###    ###",
        " ####   ####",
        " ####   ####",
        "  ##     ## ",
        "            ",
    ]),
};

pub static SEARCH: Icon = Icon {
    color: N8_SKY,
    rows: art(&[
        "  ####      ",
        " #    #     ",
        "#      #    ",
        "#      #    ",
        "#      #    ",
        "#      #    ",
        " #    #     ",
        "  #####     ",
        "      ###   ",
        "       ###  ",
        "        ### ",
        "         ## ",
    ]),
};

pub static SETTINGS: Icon = Icon {
    color: N8_ORANGE,
    rows: art(&[
        "     ##     ",
        "  #  ##  #  ",
        " ##########",
        "  ###  ###  ",
        "  ##    ##  ",
        "####    ####",
        "####    ####",
        "  ##    ##  ",
        "  ###  ###  ",
        " ########## ",
        "  #  ##  #  ",
        "     ##     ",
    ]),
};

pub static SPECTRUM: Icon = Icon {
    color: N8_BLUE,
    rows: art(&[
        "      #     ",
        "      #     ",
        "      #   # ",
        "   #  #   # ",
        "   #  #   # ",
        "   #  ##  # ",
        " # #  ##  ##",
        " # ## ##  ##",
        " # ## ### ##",
        "## ## ### ##",
        "############",
        "            ",
    ]),
};

pub static APP: Icon = Icon {
    color: N8_BLUE,
    rows: art(&[
        "            ",
        " #### ####  ",
        " #  # #  #  ",
        " #  # #  #  ",
        " #### ####  ",
        "            ",
        " #### ####  ",
        " #  # #  #  ",
        " #  # #  #  ",
        " #### ####  ",
        "            ",
        "            ",
    ]),
};

// N8: Symbole der Einstellungs-Gruppen (Settings-App, Zeilen mit Kennbyte 1..=8)
pub static G_FUNK: Icon = Icon {
    color: N8_BLUE,
    rows: art(&[
        "     ##     ",
        "  #  ##  #  ",
        " #   ##   # ",
        "#  # ## #  #",
        "#  # ## #  #",
        " #   ##   # ",
        "  #  ##  #  ",
        "     ##     ",
        "    #  #    ",
        "    #  #    ",
        "   #    #   ",
        "   #    #   ",
    ]),
};

pub static G_DW: Icon = Icon {
    color: N8_GREEN,
    rows: art(&[
        "  #     ### ",
        " # #    #  #",
        "#   #   ### ",
        "#####   #  #",
        "#   #   ### ",
        "            ",
        "   #        ",
        "  ######### ",
        " ########## ",
        "  ######### ",
        "   #        ",
        "            ",
    ]),
};

pub static G_AUDIO: Icon = Icon {
    color: N8_PURPLE,
    rows: art(&[
        "     #      ",
        "    ##   #  ",
        "   ###    # ",
        "#####  #  # ",
        "#####   #  #",
        "#####   #  #",
        "#####   #  #",
        "#####  #  # ",
        "   ###    # ",
        "    ##   #  ",
        "     #      ",
        "            ",
    ]),
};

pub static G_ANZEIGE: Icon = Icon {
    color: N8_YELLOW,
    rows: art(&[
        "############",
        "#          #",
        "# ##  #### #",
        "#          #",
        "# ######## #",
        "# ######## #",
        "#          #",
        "############",
        "     ##     ",
        "     ##     ",
        "   ######   ",
        "            ",
    ]),
};

pub static G_TASTEN: Icon = Icon {
    color: N8_SKY,
    rows: art(&[
        "### ### ### ",
        "### ### ### ",
        "            ",
        "### ### ### ",
        "### ### ### ",
        "            ",
        "### ### ### ",
        "### ### ### ",
        "            ",
        "    ###     ",
        "    ###     ",
        "            ",
    ]),
};

pub static G_KENNUNG: Icon = Icon {
    color: N8_ORANGE,
    rows: art(&[
        "############",
        "#          #",
        "# ### ###  #",
        "#  #  #  # #",
        "#  #  #  # #",
        "#  #  #  # #",
        "# ### ###  #",
        "#          #",
        "############",
        "            ",
        "            ",
        "            ",
    ]),
};

/// Kennbyte 1..=8 am Anfang eines Listen-Namens → Gruppen-Symbol.
pub fn for_group(tag: u8) -> Option<&'static Icon> {
    Some(match tag {
        1 => &G_FUNK,
        2 => &G_DW,
        3 => &G_AUDIO,
        4 => &G_ANZEIGE,
        5 => &G_TASTEN,
        6 => &G_KENNUNG,
        7 => &SETTINGS,
        8 => &SEARCH,
        _ => return None,
    })
}

/// Apps im Menü: interner Name, deutscher Kachelname (`|` = Umbruch), Icon
static APPS: [(&str, &str, &Icon); 7] = [
    ("FM", "UKW-|Radio", &FM),
    ("CHANMGR", "Kanaele", &CHANNELS),
    ("SATELLITE", "Satel-|lit", &SATELLITE),
    ("SCANQT", "Ton-|Suche", &SCAN_TONE),
    ("SEARCH", "Such-|lauf", &SEARCH),
    ("SETTINGS", "Ein-|stellen", &SETTINGS),
    ("SPECTRUM", "Spek-|trum", &SPECTRUM),
];

/// Icon und deutscher Kachelname zum Namen einer App (wie er im Menü steht).
pub fn for_app(name: &str) -> Option<(&'static Icon, &'static str)> {
    if name.is_empty() || name == "EMPTY" {
        return None;
    }
    Some(APPS.iter().find(|a| a.0 == name).map_or((&APP, ""), |a| (a.2, a.1)))
}

/// Zeichnet ein Icon; `color` überschreibt die Icon-Farbe (z. B. weiß auf Blau).
pub fn draw<D>(lcd: &mut D, icon: &Icon, x: i32, y: i32, color: Option<Rgb565>)
where
    D: DrawTarget<Color = Rgb565>,
{
    let c = color.unwrap_or(icon.color);
    let pixels = icon.rows.iter().enumerate().flat_map(move |(dy, row)| {
        (0..SIZE).filter_map(move |dx| {
            (row & (1 << (11 - dx)) != 0).then(|| Pixel(Point::new(x + dx, y + dy as i32), c))
        })
    });
    lcd.draw_iter(pixels).ok();
}

/// Icon in doppelter Größe (24×24) für das Kachelmenü. Vergrößert mit EPX (Scale2x):
/// Schrägen werden glatt statt treppig, damit die Symbole auf 160×128 klar erkennbar sind.
pub fn draw2<D>(lcd: &mut D, icon: &Icon, x: i32, y: i32, color: Option<Rgb565>)
where
    D: DrawTarget<Color = Rgb565>,
{
    let c = color.unwrap_or(icon.color);
    let at = |cx: i32, cy: i32| -> bool {
        (0..SIZE).contains(&cx) && (0..SIZE).contains(&cy) && icon.rows[cy as usize] & (1 << (11 - cx)) != 0
    };
    let pixels = (0..SIZE * SIZE * 4).filter_map(move |k| {
        let (cell, q) = (k / 4, k % 4);
        let (cx, cy) = (cell % SIZE, cell / SIZE);
        let p = at(cx, cy);
        let (a, b, l, d) = (at(cx, cy - 1), at(cx + 1, cy), at(cx - 1, cy), at(cx, cy + 1));
        // Viertel 0 oben links, 1 oben rechts, 2 unten links, 3 unten rechts
        let on = match q {
            0 if l == a && l != d && a != b => a,
            1 if a == b && a != l && b != d => b,
            2 if d == l && d != b && l != a => l,
            3 if b == d && b != a && d != l => d,
            _ => p,
        };
        on.then(|| Pixel(Point::new(x + cx * 2 + (q & 1), y + cy * 2 + (q >> 1)), c))
    });
    lcd.draw_iter(pixels).ok();
}

/// Mondsichel der N8schicht (Logo-Marke in Kopfzeilen, wie beim N8-GD-88).
pub static MOON: Icon = Icon {
    color: N8_SKY,
    rows: art(&[
        "    ##      ",
        "  ###    #  ",
        " ####   ### ",
        " ###     #  ",
        "####        ",
        "####        ",
        "####        ",
        "#####       ",
        " #####      ",
        " ######     ",
        "  ########  ",
        "    ####    ",
    ]),
};

/// N8-Marke „☾N8“ für die Kopfzeile: Mondsichel und „N8“, 26 Pixel breit.
pub fn draw_mark<D>(lcd: &mut D, x: i32, y: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    use embedded_graphics::mono_font::{ascii::FONT_6X10, MonoTextStyle};
    use embedded_graphics::text::Text;
    draw(lcd, &MOON, x, y, None);
    Text::new("N8", Point::new(x + 13, y + 9), MonoTextStyle::new(&FONT_6X10, N8_SKY))
        .draw(lcd)
        .ok();
}
