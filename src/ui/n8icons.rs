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
pub const N8_NAVY: Rgb565 = Rgb565::new(2, 6, 12);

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
        "###         ",
        "####        ",
        " ####       ",
        "  ## ##     ",
        "    ####    ",
        "   ######   ",
        "    ####    ",
        "     ## ##  ",
        "       #### ",
        "  #     ####",
        "  # #    ###",
        "  # # #     ",
    ]),
};

pub static SCAN_TONE: Icon = Icon {
    color: N8_GREEN,
    rows: art(&[
        "            ",
        "  ##        ",
        " #  #       ",
        "#    #      ",
        "#    #     #",
        "      #    #",
        "      #   # ",
        "       #  # ",
        "        ##  ",
        "            ",
        "# # # # # # ",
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

pub static HELLO: Icon = Icon {
    color: N8_YELLOW,
    rows: art(&[
        "     #      ",
        "     #      ",
        "    ###     ",
        "#############",
        " ######### ",
        "   #####    ",
        "   #####    ",
        "  ### ###   ",
        "  ##   ##   ",
        " #       #  ",
        "            ",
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

/// Icon zum Namen einer App (wie er im Menü steht).
pub fn for_app(name: &str) -> Option<&'static Icon> {
    Some(match name {
        "" | "EMPTY" => return None,
        "FM" => &FM,
        "CHANMGR" => &CHANNELS,
        "SATELLITE" => &SATELLITE,
        "SCANQT" => &SCAN_TONE,
        "SEARCH" => &SEARCH,
        "SETTINGS" => &SETTINGS,
        "SPECTRUM" => &SPECTRUM,
        "HELLO" => &HELLO,
        _ => &APP,
    })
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
