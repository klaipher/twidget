//! The renderer's input as a widget's engine sends it: one JSON message per line, each followed by a tick and a
//! paint. Nothing a message says may panic.
#![no_main]

mod backend;

use std::sync::Arc;

use libfuzzer_sys::fuzz_target;
use twidget_document::{DocumentEngine, Process};
use twidget_json::Json;
use twidget_renderer::Renderer;

fuzz_target!(|data: &[u8]| {
    let backend = backend::Stub::default();
    let engine = DocumentEngine::new(Arc::new(Process::default()), backend.clone());
    let mut renderer = Renderer::new(320.0, 2.0, false, engine, backend, None);
    for line in data.split(|&b| b == b'\n').take(32) {
        let Some(message) = Json::parse(line) else { continue };
        drop(renderer.receive(&message));
        drop(renderer.tick());
        if renderer.dirty() {
            drop(renderer.paint());
        }
    }
    drop(renderer.hover(0, 10.0, 10.0, 0));
});
