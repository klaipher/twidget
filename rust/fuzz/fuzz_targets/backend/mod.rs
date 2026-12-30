//! A platform with no fonts to read and no images: metrics from the size, 8 px a byte.

use twidget_renderer::Backend;
use twidget_wire::FontMetrics;

#[derive(Clone, Debug, Default)]
pub struct Stub(std::rc::Rc<std::cell::Cell<i32>>);

impl Backend for Stub {
    fn create_font(&mut self, _families: &[u8], size: f32, _weight: i32, _italic: bool, _features: &[u8], out: &mut FontMetrics) -> i32 {
        out.ascent = size * 0.8;
        out.descent = size * 0.2;
        out.height = size * 1.2;
        out.x_height = size * 0.5;
        out.zero_width = 8.0;
        self.0.set(self.0.get().wrapping_add(1));
        self.0.get()
    }
    fn delete_font(&mut self, _font: i32) {}
    fn text_width(&mut self, _font: i32, text: &[u8]) -> f32 {
        8.0 * text.len() as f32
    }
    fn load_image(&mut self, _id: i32, _url: &[u8], w: &mut f32, h: &mut f32) -> bool {
        (*w, *h) = (16.0, 16.0);
        true
    }
}
