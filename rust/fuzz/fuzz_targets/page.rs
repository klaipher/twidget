//! A stranger's HTML and CSS through the litehtml port: parsed, laid out, painted and hit. The first byte picks the
//! width.
#![no_main]

mod backend;

use std::sync::Arc;

use libfuzzer_sys::fuzz_target;
use twidget_document::{DocumentEngine, Process};
use twidget_renderer::Engine;

fuzz_target!(|data: &[u8]| {
    let Some((&first, pages)) = data.split_first() else { return };
    // Documents separated by NUL bytes: the first is built, each later one patched into it.
    let mut pages = pages.split(|&b| b == 0);
    let Some(html) = pages.next() else { return };
    let width = f32::from(first) * 4.0;
    let mut engine = DocumentEngine::new(Arc::new(Process::default()), backend::Stub::default());
    engine.viewport(f64::from(width), 2.0);
    if !engine.create(html, b"") {
        return;
    }
    let _ = engine.element_count();
    engine.measure_words();
    engine.render(width, 200_000);
    engine.index();
    let _ = engine.height();
    let _ = engine.boxes();
    engine.paint_order();
    drop(engine.draw());
    let _ = engine.hit(f64::from(width) / 2.0, 10.0, None);
    drop(engine.text_runs());
    for next in pages.take(4) {
        let _ = engine.update_from_string(next);
        engine.render(width, 200_000);
        engine.index();
        drop(engine.draw());
    }
});
