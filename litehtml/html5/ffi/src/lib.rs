//! The C interface of the parser (`compat/lh_html5.h`): the only crate here with `unsafe`.

#![deny(unsafe_op_in_unsafe_fn, clippy::undocumented_unsafe_blocks, clippy::multiple_unsafe_ops_per_block)]

use lh_html5::{parse, Flat, FlatAttr, FlatNode, Limits};

#[repr(C)]
pub struct LhParse {
    pub nodes: *const FlatNode,
    pub node_count: u32,
    pub root: u32,
    pub children: *const u32,
    pub child_count: u32,
    pub attr_count: u32,
    pub attrs: *const FlatAttr,
    pub strings: *const u8,
    pub strings_len: usize,
    pub quirks: u8,
    pub truncated: u8,
    pub positions: u8,
    flat: Flat,
}

fn boxed(flat: Flat) -> *mut LhParse {
    let mut out = Box::new(LhParse {
        nodes: std::ptr::null(),
        node_count: flat.nodes.len() as u32,
        root: flat.root,
        children: std::ptr::null(),
        child_count: flat.children.len() as u32,
        attr_count: flat.attrs.len() as u32,
        attrs: std::ptr::null(),
        strings: std::ptr::null(),
        strings_len: flat.strings.len(),
        quirks: flat.quirks,
        truncated: flat.truncated as u8,
        positions: flat.positions as u8,
        flat,
    });
    out.nodes = out.flat.nodes.as_ptr();
    out.children = out.flat.children.as_ptr();
    out.attrs = out.flat.attrs.as_ptr();
    out.strings = out.flat.strings.as_ptr();
    Box::into_raw(out)
}

/// The caller's bytes: empty for a null pointer, a zero length or a length no allocation can have.
///
/// # Safety
/// A non-null `data` with `len` at most `isize::MAX` points to `len` readable bytes that live and do not change for `'a`.
unsafe fn borrowed<'a>(data: *const u8, len: usize) -> &'a [u8] {
    if data.is_null() || len == 0 || len > isize::MAX as usize {
        return &[];
    }
    // SAFETY: the caller's promise, `len` within isize.
    unsafe { std::slice::from_raw_parts(data, len) }
}

/// The tree of `len` bytes of HTML. Any bytes are accepted (bad UTF-8 is replaced); a null `input` is empty. The
/// result is owned by the caller until [`lh_html5_free`], does not borrow `input`, and may be read and freed on any
/// thread.
///
/// # Safety
/// `input` must point to `len` readable bytes, or be null. A `len` over `isize::MAX` is read as an empty page.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lh_html5_parse(input: *const u8, len: usize, fragment: bool) -> *mut LhParse {
    // SAFETY: the caller's promise for `input` and `len`.
    let bytes = unsafe { borrowed(input, len) };
    boxed(parse(bytes, fragment, Limits::default()))
}

/// # Safety
/// `result` must be null or a pointer returned by `lh_html5_parse` and not freed before.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lh_html5_free(result: *mut LhParse) {
    if !result.is_null() {
        // SAFETY: the pointer came from Box::into_raw in `boxed` and is freed once.
        drop(unsafe { Box::from_raw(result) });
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn lh_html5_tag_count() -> u32 {
    lh_html5::TAGS.len() as u32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_tree_outlives_the_input_and_is_freed_once() {
        for fragment in [false, true] {
            let mut input = b"<p a=\"1\">x\xff<template><b></template>".to_vec();
            // SAFETY: `input` is `len` readable bytes.
            let parsed = unsafe { lh_html5_parse(input.as_ptr(), input.len(), fragment) };
            input.fill(0);
            drop(input);
            // SAFETY: `parsed` is a live result of `lh_html5_parse`, read before it is freed.
            let result = unsafe { &*parsed };
            // SAFETY: `nodes` holds `node_count` nodes while the result lives.
            let nodes = unsafe { std::slice::from_raw_parts(result.nodes, result.node_count as usize) };
            // SAFETY: `strings` holds `strings_len` bytes while the result lives.
            let strings = unsafe { std::slice::from_raw_parts(result.strings, result.strings_len) };
            assert!(nodes.len() > 1 && strings.contains(&b'x'));
            // SAFETY: not freed before, and nothing above is used after.
            unsafe { lh_html5_free(parsed) };
        }
    }

    #[test]
    fn a_null_input_is_an_empty_page_and_a_null_result_is_nothing_to_free() {
        // SAFETY: null is accepted for the input, whatever `len` says.
        let parsed = unsafe { lh_html5_parse(std::ptr::null(), 7, true) };
        // SAFETY: a live result, read before it is freed.
        assert!(unsafe { &*parsed }.node_count > 0);
        // SAFETY: freed once.
        unsafe { lh_html5_free(parsed) };
        // SAFETY: null is accepted.
        unsafe { lh_html5_free(std::ptr::null_mut()) };
        // SAFETY: a length over `isize::MAX` is not read.
        let parsed = unsafe { lh_html5_parse(b"x".as_ptr(), usize::MAX, false) };
        // SAFETY: a live result, read before it is freed.
        assert_eq!(unsafe { &*parsed }.strings_len, {
            // SAFETY: a null input.
            let empty = unsafe { lh_html5_parse(std::ptr::null(), 0, false) };
            // SAFETY: a live result, read before it is freed.
            let len = unsafe { &*empty }.strings_len;
            // SAFETY: freed once.
            unsafe { lh_html5_free(empty) };
            len
        });
        // SAFETY: freed once.
        unsafe { lh_html5_free(parsed) };
    }
}
