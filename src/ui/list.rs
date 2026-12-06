use embedded_graphics::mono_font::{ascii::{FONT_5X8, FONT_6X10}, MonoTextStyle};
use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;
use embedded_graphics::primitives::{PrimitiveStyle, Rectangle};
use embedded_graphics::text::Text;

use super::{clear_strip, n8icons, TextBuf, SCREEN_H, SCREEN_W};
use core::fmt::Write as _;

const BG: Rgb565 = n8icons::N8_BG;
const FG: Rgb565 = Rgb565::WHITE;
// N8schicht-CI: Titel nachtblau mit Verlaufslinie, Auswahl als Pille im Verlauf Blau → Lila.
const TITLE_BG: Rgb565 = n8icons::N8_NAVY;
/// Auswahl wie beim N8-GD-88: N8-Himmelblau, Schrift und Icon schwarz
const SEL_BG: Rgb565 = n8icons::N8_SKY;
const SEL_FG: Rgb565 = Rgb565::BLACK;
const ICON_X: i32 = 4;
const ICON_TEXT_X: i32 = ICON_X + n8icons::SIZE + 4;

const ROW_HEIGHT: i32 = FONT_6X10.character_size.height as i32 + 4;
const TITLE_HEIGHT: i32 = ROW_HEIGHT;
const LIST_TOP: i32 = TITLE_HEIGHT;
const VISIBLE_ROWS: usize = ((SCREEN_H - LIST_TOP) / ROW_HEIGHT) as usize;
const RIGHT_MARGIN: i32 = 4;

const ARROW_GAP: i32 = 6;
const SCROLL_W: i32 = 2;
const ROW_RULE: Rgb565 = Rgb565::new(3, 8, 8);

fn rect<D>(lcd: &mut D, x: i32, y: i32, w: i32, h: i32, c: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    Rectangle::new(Point::new(x, y), Size::new(w as u32, h as u32))
        .into_styled(PrimitiveStyle::with_fill(c))
        .draw(lcd)
        .ok();
}

/// N8: schmale Bildlaufleiste rechts, nur wenn die Liste länger als der Bildschirm ist.
fn draw_scrollbar<D>(lcd: &mut D, total: usize, top: usize, rows: usize)
where
    D: DrawTarget<Color = Rgb565>,
{
    if total <= rows {
        return;
    }
    let h = rows as i32 * ROW_HEIGHT;
    let x = SCREEN_W - SCROLL_W;
    rect(lcd, x, LIST_TOP, SCROLL_W, h, n8icons::N8_RIM);
    let thumb = (h * rows as i32 / total as i32).max(6);
    let y = LIST_TOP + (h - thumb) * top as i32 / (total - rows) as i32;
    rect(lcd, x, y, SCROLL_W, thumb, n8icons::N8_SKY);
}

const TITLE_MAX: usize = 16;
const VALUE_MAX: usize = 18;

pub(crate) trait ListSource {
    fn row_count(&mut self) -> usize;
    fn label(&mut self, index: usize, w: &mut dyn core::fmt::Write);
    fn value(&mut self, _index: usize, _w: &mut dyn core::fmt::Write) -> bool {
        false
    }
    fn cursor(&mut self, _index: usize) -> Option<usize> {
        None
    }
    /// Darf die Liste als Kachelmenü erscheinen (alle Einträge abrufbar)?
    fn grid_ok(&mut self) -> bool {
        true
    }
    /// N8: kurzer Name unter der Kachel (Standard: der Listenname)
    fn tile_label(&mut self, index: usize, w: &mut dyn core::fmt::Write) {
        self.label(index, w)
    }
    /// N8: optionales Icon vor dem Namen (z. B. im App-Menü).
    fn icon(&mut self, _index: usize) -> Option<&'static n8icons::Icon> {
        None
    }
}

pub(crate) struct Cache {
    title: Option<TitleKey>,
    selected: Option<usize>,
    total: Option<usize>,
    scroll_top: Option<usize>,
    sel: Option<SelRender>,
}

#[derive(Clone, Copy, PartialEq)]
struct TitleKey {
    len: u8,
    buf: [u8; TITLE_MAX],
}

impl TitleKey {
    fn of(title: &str) -> Self {
        let b = title.as_bytes();
        let n = b.len().min(TITLE_MAX);
        let mut buf = [0u8; TITLE_MAX];
        buf[..n].copy_from_slice(&b[..n]);
        TitleKey { len: n as u8, buf }
    }
}

#[derive(Clone, Copy, PartialEq)]
struct SelRender {
    show_arrows: bool,
    value: TextBuf<VALUE_MAX>,
    cursor: Option<usize>,
}

fn render_sel(
    source: &mut dyn ListSource,
    selected: usize,
    show_arrows: bool,
) -> SelRender {
    let mut value: TextBuf<VALUE_MAX> = TextBuf::new();
    let has_value = source.value(selected, &mut value);
    let cursor = if has_value {
        source.cursor(selected)
    } else {
        None
    };
    SelRender {
        show_arrows,
        value,
        cursor,
    }
}

impl Cache {
    pub fn new() -> Self {
        Cache {
            title: None,
            selected: None,
            total: None,
            scroll_top: None,
            sel: None,
        }
    }

    fn matches_title(&self, title: &str) -> bool {
        match self.title {
            Some(k) => {
                let n = k.len as usize;
                title.len() == n && k.buf[..n] == title.as_bytes()[..n]
            }
            None => false,
        }
    }
}

pub(crate) fn draw_list<D>(
    lcd: &mut D,
    title: &str,
    source: &mut dyn ListSource,
    selected: usize,
    show_arrows: bool,
    cache: &mut Cache,
) where
    D: DrawTarget<Color = Rgb565>,
{
    // N8: "Titel\x1fHilfetext" → Hilfezeile unten, eine Zeile weniger Liste
    let (title, footer) = match title.bytes().position(|b| b == 0x1f) {
        Some(i) => (&title[..i], &title[i + 1..]),
        None => (title, ""),
    };
    let total = source.row_count();
    // N8-Kachelmenü (wie bei großen Funkgeräten): bis 8 Einträge mit Icons als 4×2-Raster
    if total > 0 && total <= GRID_COLS * 2 && source.grid_ok() && source.icon(0).is_some() {
        draw_grid(lcd, title, footer, source, selected, cache);
        return;
    }
    let rows = VISIBLE_ROWS - (!footer.is_empty()) as usize;
    let top = scroll_top(total, selected, rows);

    let title_changed = !cache.matches_title(title);
    let first = cache.selected.is_none()
        || matches!(cache.scroll_top, None | Some(GRID_MARK))
        || title_changed;

    if first {
        clear_strip(lcd, 0, SCREEN_H);
        draw_title(lcd, title);
        for slot in 0..rows {
            draw_row(lcd, source, top + slot, selected, show_arrows, total, slot);
        }
    } else {
        let prev_selected = cache.selected.unwrap();
        let prev_top = cache.scroll_top.unwrap();
        let prev_total = cache.total.unwrap();

        if top != prev_top || total != prev_total {
            clear_body(lcd);
            for slot in 0..rows {
                draw_row(
                    lcd,
                    source,
                    top + slot,
                    selected,
                    show_arrows,
                    total,
                    slot,
                );
            }
        } else if selected != prev_selected {
            draw_row(
                lcd,
                source,
                prev_selected,
                selected,
                show_arrows,
                total,
                slot_of(prev_selected, top),
            );
            draw_row(
                lcd,
                source,
                selected,
                selected,
                show_arrows,
                total,
                slot_of(selected, top),
            );
        } else {
            if cache.sel != Some(render_sel(source, selected, show_arrows)) {
                draw_row(
                    lcd,
                    source,
                    selected,
                    selected,
                    show_arrows,
                    total,
                    slot_of(selected, top),
                );
            }
        }
    }

    if !footer.is_empty() {
        draw_footer(lcd, footer, LIST_TOP + rows as i32 * ROW_HEIGHT);
    }

    draw_scrollbar(lcd, total, top, rows);
    cache.title = Some(TitleKey::of(title));
    cache.selected = Some(selected);
    cache.total = Some(total);
    cache.scroll_top = Some(top);
    cache.sel = Some(render_sel(source, selected, show_arrows));
}

const GRID_COLS: usize = 4;
/// Merker im Cache: zuletzt wurde das Kachelmenü gezeichnet.
const GRID_MARK: usize = usize::MAX;
const TILE_W: i32 = SCREEN_W / GRID_COLS as i32;
const GRID_Y: i32 = TITLE_HEIGHT;
const FOOT_H: i32 = 12;
const TILE_H: i32 = (SCREEN_H - FOOT_H - GRID_Y) / 2;
const TINY_W: i32 = FONT_5X8.character_size.width as i32;
/// so viele Zeichen passen unter eine Kachel
const TILE_CHARS: usize = (TILE_W / TINY_W) as usize - 1;

fn draw_footer<D>(lcd: &mut D, footer: &str, y: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    rect(lcd, 0, y, SCREEN_W, SCREEN_H - y, TITLE_BG);
    Text::new(
        footer,
        Point::new(4, y + FONT_6X10.baseline as i32 + 3),
        MonoTextStyle::new(&FONT_6X10, n8icons::N8_MUTED),
    )
    .draw(lcd)
    .ok();
}

fn tiny<D>(lcd: &mut D, t: &str, cx: i32, base: i32, c: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let x = cx - t.len() as i32 * TINY_W / 2;
    Text::new(t, Point::new(x, base), MonoTextStyle::new(&FONT_5X8, c)).draw(lcd).ok();
}

/// Name unter der Kachel wie beim N8-GD-88, höchstens zwei Zeilen: GROSSBUCHSTABEN werden zu
/// Groß-/Kleinschreibung, `|` bricht von Hand um, sonst an einer Lücke oder mit Trennstrich
/// ("TON & SUCHLAUF" → "Ton &" / "Suchlauf", "DOPPELEMPFANG" → "Doppel-" / "empfang").
fn tile_lines(raw: &str, l1: &mut TextBuf<12>, l2: &mut TextBuf<12>) {
    let b = raw.as_bytes();
    let upper = !b.iter().any(u8::is_ascii_lowercase);
    let (cut, skip) = if let Some(i) = b.iter().position(|&c| c == b'|') {
        (i, 1)
    } else if b.len() <= TILE_CHARS {
        (b.len(), 0)
    } else if let Some(i) = b[..=TILE_CHARS].iter().rposition(|&c| c == b' ') {
        (i, 1)
    } else {
        (TILE_CHARS - 1, 0)
    };
    let mut word_start = true;
    let mut paren = false;
    for (i, &c) in b.iter().enumerate() {
        if i >= cut && i < cut + skip {
            word_start = true;
            continue;
        }
        let o = if !upper || word_start || paren { c } else { c.to_ascii_lowercase() };
        paren = (paren || c == b'(') && c != b')';
        word_start = c == b' ' || c == b'-';
        let line = if i < cut { &mut *l1 } else { &mut *l2 };
        let _ = line.write_char(o as char);
    }
    if skip == 0 && !l2.as_str().is_empty() {
        let _ = l1.write_char('-');
    }
}

/// Eine Kachel wie beim N8-GD-88: Nummer oben links, Icon, Name darunter;
/// ausgewählt ganz in N8-Himmelblau mit schwarzer Schrift.
fn draw_tile<D>(lcd: &mut D, source: &mut dyn ListSource, index: usize, selected: bool)
where
    D: DrawTarget<Color = Rgb565>,
{
    let x = (index % GRID_COLS) as i32 * TILE_W;
    let y = GRID_Y + (index / GRID_COLS) as i32 * TILE_H;
    let icon = source.icon(index);
    rect(lcd, x, y, TILE_W, TILE_H, BG);
    if selected {
        rect(lcd, x + 1, y + 1, TILE_W - 2, TILE_H - 2, SEL_BG);
    }
    let mut value: TextBuf<8> = TextBuf::new();
    let off = source.value(index, &mut value);
    let dim = n8icons::N8_MUTED;
    let (num_c, txt_c) = if selected { (SEL_FG, SEL_FG) } else if off { (dim, dim) } else { (dim, FG) };
    let digit = [b'1' + index as u8];
    tiny(lcd, core::str::from_utf8(&digit).unwrap_or(""), x + 5, y + 9, num_c);
    let Some(icon) = icon else { return };
    let tint = if selected { Some(SEL_FG) } else if off { Some(dim) } else { None };
    n8icons::draw2(lcd, icon, x + TILE_W - 2 * n8icons::SIZE - 4, y + 4, tint);
    let mut name: TextBuf<24> = TextBuf::new();
    source.tile_label(index, &mut name);
    let (mut l1, mut l2) = (TextBuf::new(), TextBuf::new());
    tile_lines(name.as_str(), &mut l1, &mut l2);
    let cx = x + TILE_W / 2;
    tiny(lcd, l1.as_str(), cx, y + 37, txt_c);
    tiny(lcd, l2.as_str(), cx, y + 46, txt_c);
}

fn draw_grid<D>(
    lcd: &mut D,
    title: &str,
    footer: &str,
    source: &mut dyn ListSource,
    selected: usize,
    cache: &mut Cache,
) where
    D: DrawTarget<Color = Rgb565>,
{
    let total = source.row_count();
    // Wechsel von der Liste (oder anderer Titel/Länge) → alles neu zeichnen
    let first = cache.scroll_top != Some(GRID_MARK)
        || cache.selected.is_none()
        || !cache.matches_title(title)
        || cache.total != Some(total);
    if first {
        clear_strip(lcd, 0, SCREEN_H);
        draw_title(lcd, title);
        for i in 0..total {
            draw_tile(lcd, source, i, i == selected);
        }
    } else if cache.selected != Some(selected) {
        if let Some(prev) = cache.selected {
            if prev < total {
                draw_tile(lcd, source, prev, false);
            }
        }
        draw_tile(lcd, source, selected, true);
    } else {
        return;
    }
    // Fußzeile: Hilfe zum gewählten Eintrag oder die Tastenbelegung
    draw_footer(lcd, if footer.is_empty() { "1-8 oeffnen  EXIT zurueck" } else { footer }, SCREEN_H - FOOT_H);
    cache.title = Some(TitleKey::of(title));
    cache.selected = Some(selected);
    cache.total = Some(total);
    cache.scroll_top = Some(GRID_MARK);
    cache.sel = None;
}

fn slot_of(index: usize, top: usize) -> usize {
    index - top
}

fn clear_body<D>(lcd: &mut D)
where
    D: DrawTarget<Color = Rgb565>,
{
    Rectangle::new(
        Point::new(0, LIST_TOP),
        Size::new(SCREEN_W as u32, (SCREEN_H - LIST_TOP) as u32),
    )
    .into_styled(PrimitiveStyle::with_fill(BG))
    .draw(lcd)
    .ok();
}

fn draw_title<D>(lcd: &mut D, title: &str)
where
    D: DrawTarget<Color = Rgb565>,
{
    Rectangle::new(
        Point::new(0, 0),
        Size::new(SCREEN_W as u32, TITLE_HEIGHT as u32),
    )
    .into_styled(PrimitiveStyle::with_fill(TITLE_BG))
    .draw(lcd)
    .ok();
    n8icons::gradient(lcd, 0, TITLE_HEIGHT - 1, SCREEN_W, 1);
    n8icons::draw_mark(lcd, 2, 1);
    draw_centered(lcd, title, FONT_6X10.baseline as i32 + 2);
}

fn draw_row<D>(
    lcd: &mut D,
    source: &mut dyn ListSource,
    index: usize,
    selected: usize,
    show_arrows: bool,
    total: usize,
    slot: usize,
) where
    D: DrawTarget<Color = Rgb565>,
{
    let row_top = LIST_TOP + slot as i32 * ROW_HEIGHT;
    rect(lcd, 0, row_top, SCREEN_W - SCROLL_W, ROW_HEIGHT, BG);

    if index >= total {
        return; // blank row below the end of a shorter list
    }

    let is_selected = index == selected;
    if is_selected {
        // N8 (wie N8-GD-88): Auswahl als volle N8-Himmelblau-Zeile mit dunkler Schrift
        rect(lcd, 0, row_top, SCREEN_W - SCROLL_W, ROW_HEIGHT, SEL_BG);
    } else if index + 1 < total && slot + 1 < VISIBLE_ROWS {
        // feine Trennlinie zwischen den Zeilen
        rect(lcd, ICON_X, row_top + ROW_HEIGHT - 1, SCREEN_W - ICON_X - SCROLL_W - 2, 1, ROW_RULE);
    }
    let fg = if is_selected { SEL_FG } else { FG };
    // Werte rechts in N8-Himmelblau, in der Auswahl dunkel
    let value_fg = if is_selected { SEL_FG } else { n8icons::N8_SKY };
    let baseline = row_top + FONT_6X10.baseline as i32 + 2;

    let mut label: TextBuf<20> = TextBuf::new();
    source.label(index, &mut label);
    let label_is_empty = label.as_str().is_empty();

    let mut label_x = 4;
    if let Some(icon) = source.icon(index) {
        let tint = if is_selected { Some(SEL_FG) } else { None };
        n8icons::draw(lcd, icon, ICON_X, row_top + 1, tint);
        label_x = ICON_TEXT_X;
    }

    if !label_is_empty {
        Text::new(
            label.as_str(),
            Point::new(label_x, baseline),
            MonoTextStyle::new(&FONT_6X10, fg),
        )
        .draw(lcd)
        .ok();
    }

    let mut value: TextBuf<18> = TextBuf::new();
    if source.value(index, &mut value) {
        if let Some(cursor) = source.cursor(index) {
            if label_is_empty {
                draw_value_with_cursor_left(
                    lcd,
                    value.as_str(),
                    cursor,
                    row_top,
                    baseline,
                    value_fg,
                );
            } else {
                draw_value_with_cursor(
                    lcd,
                    value.as_str(),
                    cursor,
                    row_top,
                    baseline,
                    value_fg,
                );
            }
        } else if is_selected && show_arrows {
            draw_editing_value(lcd, value.as_str(), row_top, value_fg);
        } else if label_is_empty {
            draw_value_left(lcd, value.as_str(), baseline, value_fg);
        } else {
            draw_value(lcd, value.as_str(), baseline, value_fg);
        }
    }
}

fn scroll_top(total: usize, selected: usize, rows: usize) -> usize {
    if total <= rows {
        return 0;
    }
    selected.saturating_sub(rows / 2).min(total - rows)
}

fn draw_centered<D>(lcd: &mut D, text: &str, baseline_y: i32)
where
    D: DrawTarget<Color = Rgb565>,
{
    let width =
        text.len() as i32 * FONT_6X10.character_size.width as i32;
    let x = (SCREEN_W - width) / 2;
    Text::new(
        text,
        Point::new(x, baseline_y),
        MonoTextStyle::new(&FONT_6X10, FG),
    )
    .draw(lcd)
    .ok();
}

fn draw_value<D>(lcd: &mut D, text: &str, baseline_y: i32, fg: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let width =
        text.len() as i32 * FONT_6X10.character_size.width as i32;
    let x = SCREEN_W - RIGHT_MARGIN - width;
    Text::new(
        text,
        Point::new(x, baseline_y),
        MonoTextStyle::new(&FONT_6X10, fg),
    )
    .draw(lcd)
    .ok();
}

fn draw_value_left<D>(lcd: &mut D, text: &str, baseline_y: i32, fg: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    Text::new(
        text,
        Point::new(4, baseline_y),
        MonoTextStyle::new(&FONT_6X10, fg),
    )
    .draw(lcd)
    .ok();
}

fn draw_value_with_cursor<D>(
    lcd: &mut D,
    text: &str,
    cursor_index: usize,
    row_top: i32,
    baseline_y: i32,
    fg: Rgb565,
) where
    D: DrawTarget<Color = Rgb565>,
{
    draw_value(lcd, text, baseline_y, fg);

    let char_w = FONT_6X10.character_size.width as i32;
    let width = text.len() as i32 * char_w;
    let x0 = SCREEN_W - RIGHT_MARGIN - width;

    draw_cursor_box(lcd, text, cursor_index, x0, row_top, baseline_y, fg);
}

fn draw_value_with_cursor_left<D>(
    lcd: &mut D,
    text: &str,
    cursor_index: usize,
    row_top: i32,
    baseline_y: i32,
    fg: Rgb565,
) where
    D: DrawTarget<Color = Rgb565>,
{
    draw_value_left(lcd, text, baseline_y, fg);
    draw_cursor_box(lcd, text, cursor_index, 4, row_top, baseline_y, fg);
}

fn draw_cursor_box<D>(
    lcd: &mut D,
    text: &str,
    cursor_index: usize,
    x0: i32,
    row_top: i32,
    baseline_y: i32,
    fg: Rgb565,
) where
    D: DrawTarget<Color = Rgb565>,
{
    let char_w = FONT_6X10.character_size.width as i32;

    let ch = text.as_bytes().get(cursor_index).map_or(' ', |&b| b as char);
    let cursor_x = x0 + cursor_index as i32 * char_w;
    let inverted = if fg == SEL_FG { SEL_BG } else { BG };
    Rectangle::new(
        Point::new(cursor_x, row_top),
        Size::new(char_w as u32, ROW_HEIGHT as u32),
    )
    .into_styled(PrimitiveStyle::with_fill(fg))
    .draw(lcd)
    .ok();

    let mut ch_buf = [0u8; 4];
    Text::new(
        ch.encode_utf8(&mut ch_buf),
        Point::new(cursor_x, baseline_y),
        MonoTextStyle::new(&FONT_6X10, inverted),
    )
    .draw(lcd)
    .ok();
}

/// `'^'`/`'v'` glyphs stand in for up/down arrow triangles
fn draw_editing_value<D>(lcd: &mut D, text: &str, row_top: i32, fg: Rgb565)
where
    D: DrawTarget<Color = Rgb565>,
{
    let char_w = FONT_6X10.character_size.width as i32;
    let value_width = text.len() as i32 * char_w;
    let total_width = char_w + ARROW_GAP + value_width + ARROW_GAP + char_w;
    let start_x = SCREEN_W - RIGHT_MARGIN - total_width;
    let baseline = row_top + FONT_6X10.baseline as i32 + 2;
    let style = MonoTextStyle::new(&FONT_6X10, fg);

    Text::new("^", Point::new(start_x, baseline), style)
        .draw(lcd)
        .ok();

    let value_x = start_x + char_w + ARROW_GAP;
    Text::new(text, Point::new(value_x, baseline), style)
        .draw(lcd)
        .ok();

    let down_x = value_x + value_width + ARROW_GAP;
    Text::new("v", Point::new(down_x, baseline), style)
        .draw(lcd)
        .ok();
}
