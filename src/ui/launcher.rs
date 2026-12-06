use super::list::{draw_list, Cache, ListSource};
use crate::app;
use embedded_graphics::mono_font::ascii::FONT_5X8;
use embedded_graphics::mono_font::{MonoTextStyle, MonoTextStyleBuilder};
use embedded_graphics::pixelcolor::Rgb565;
use embedded_graphics::prelude::*;
use embedded_graphics::text::Text;

struct LauncherSource<'a, 'b>(&'a mut app::App<'b>);

impl<'a, 'b> ListSource for LauncherSource<'a, 'b> {
    fn row_count(&mut self) -> usize {
        self.0.launcher_item_count()
    }

    fn label(&mut self, index: usize, w: &mut dyn core::fmt::Write) {
        self.0.launcher_label_at(index, w);
    }

    fn tile_label(&mut self, index: usize, w: &mut dyn core::fmt::Write) {
        let mut name: crate::ui::TextBuf<20> = crate::ui::TextBuf::new();
        self.0.launcher_label_at(index, &mut name);
        // N8: deutsche Namen unter den Kacheln (wie beim N8-GD-88)
        let de = match name.as_str() {
            "FM" => "UKW-|Radio",
            "CHANMGR" => "Kanaele",
            "SATELLITE" => "Satel-|lit",
            "SCANQT" => "Ton-|Suche",
            "SEARCH" => "Such-|lauf",
            "SETTINGS" => "Ein-|stellen",
            "SPECTRUM" => "Spek-|trum",
            "EMPTY" => "",
            n => n,
        };
        let _ = w.write_str(de);
    }

    fn icon(&mut self, index: usize) -> Option<&'static crate::ui::n8icons::Icon> {
        let mut name: crate::ui::TextBuf<20> = crate::ui::TextBuf::new();
        self.0.launcher_label_at(index, &mut name);
        crate::ui::n8icons::for_app(name.as_str())
    }

    fn value(&mut self, index: usize, w: &mut dyn core::fmt::Write) -> bool {
        if self.0.launcher_available_at(index) {
            false
        } else {
            let _ = w.write_str("----");
            true
        }
    }
}

pub fn draw_app_menu<D>(lcd: &mut D, app: &mut app::App, cache: &mut Cache)
where
    D: DrawTarget<Color = Rgb565>,
{
    let index = app.launcher_index();
    // N8: ohne aufgespielte Apps zeigt das Menü nur EMPTY – dann sagen, was zu tun ist
    let title = if app.launcher_no_apps() {
        "MENUE\x1fApps im Flasher aufspielen"
    } else {
        "MENUE"
    };
    let mut source = LauncherSource(app);
    draw_list(lcd, title, &mut source, index, false, cache);

    let err = crate::app::overlay::take_load_err();
    if err != 0 {
        use core::fmt::Write;
        let style: MonoTextStyle<'_, Rgb565> = MonoTextStyleBuilder::new()
            .font(&FONT_5X8)
            .text_color(Rgb565::RED)
            .build();
        let mut buf: crate::ui::TextBuf<16> = crate::ui::TextBuf::new();
        let _ = buf.write_str("LDERR ");
        crate::ui::dec(&mut buf, err as u32, 0);
        Text::new(
            buf.as_str(),
            Point::new(2, crate::drivers::st7735::HEIGHT as i32 - 9),
            style,
        )
        .draw(lcd)
        .ok();
    }
}
