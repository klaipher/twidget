use std::time::{Duration, Instant};

use lh_html5::{parse, Limits, NONE};

fn text_of(flat: &lh_html5::Flat, kind_name: &str) -> Vec<String> {
    flat.nodes
        .iter()
        .filter(|n| n.name.start != NONE && flat.str(n.name) == kind_name)
        .map(|n| flat.str(n.name).to_string())
        .collect()
}

#[test]
fn reconstructed_formatting_elements_do_not_amplify_strings() {
    let mut html = String::from("<p><b x=\"");
    html.push_str(&"A".repeat(400_000));
    html.push_str("\"></p>");
    for _ in 0..20_000 {
        html.push_str("<p>x</p>");
    }
    let flat = parse(html.as_bytes(), false, Limits::default());
    assert!(flat.truncated);
    assert!(flat.strings.len() <= (1 << 20) + html.len() * 16);
    assert!(flat.strings.len() <= 64 << 20);
}

#[test]
fn many_attributes_stay_fast_and_capped() {
    let mut html = String::from("<div ");
    for i in 0..20_000 {
        html.push_str(&format!("a{i} "));
    }
    html.push('>');
    let started = Instant::now();
    let flat = parse(html.as_bytes(), false, Limits::default());
    assert!(started.elapsed() < Duration::from_secs(5));
    assert!(flat.truncated);
    assert!(flat.nodes.iter().all(|n| n.attr_count <= 256));
    assert!(!text_of(&flat, "div").is_empty());
}

#[test]
fn depth_and_node_caps_hold() {
    let deep = "<div>".repeat(5_000);
    let flat = parse(deep.as_bytes(), false, Limits::default());
    assert!(flat.truncated);
    assert!(flat.nodes.len() < 1_000);

    let wide = "<i></i>".repeat(300_000);
    let flat = parse(wide.as_bytes(), false, Limits::default());
    assert!(flat.truncated);
    assert!(flat.nodes.len() <= 200_002);
}

#[test]
fn invalid_utf8_and_empty_input_parse() {
    let flat = parse(b"<p>\xff\xfe</p>", false, Limits::default());
    assert!(!flat.positions);
    assert!(!flat.nodes.is_empty());
    let flat = parse(b"", true, Limits::default());
    assert!(!flat.nodes.is_empty());
}

#[test]
fn positions_point_into_input() {
    let html = "<div id=\"a\" class='b'>t&amp;x<span>y</span></div>";
    let flat = parse(html.as_bytes(), false, Limits::default());
    assert!(flat.positions);
    for n in &flat.nodes {
        if n.source.start != NONE {
            assert!((n.source.start + n.source.len) as usize <= html.len());
        }
    }
    let quoted: Vec<&str> = flat
        .attrs
        .iter()
        .filter(|a| a.source.start != NONE)
        .map(|a| &html[a.source.start as usize..(a.source.start + a.source.len) as usize])
        .collect();
    assert_eq!(quoted, vec!["\"a\"", "'b'"]);
}

#[test]
fn nesting_past_the_depth_limit_takes_linear_time_and_keeps_the_shallow_tree() {
    let limits = Limits { max_depth: 8, ..Default::default() };
    let shallow = parse("<div>".repeat(20).as_bytes(), false, limits);
    let started = Instant::now();
    let deep = parse("<div>".repeat(60_000).as_bytes(), false, limits);
    assert!(started.elapsed() < Duration::from_secs(10), "{:?}", started.elapsed());
    assert!(deep.truncated);
    assert_eq!(deep.nodes.len(), shallow.nodes.len());
    // Too deep for an element, but a text-only element's content must stay text, not become markup.
    let page = "<div>".repeat(20) + "<style></div></div></div></div></div></div><p>leak</style>";
    let flat = parse(page.as_bytes(), false, limits);
    assert!(!flat.nodes.iter().any(|n| flat.str(n.name) == "p"));
}

#[test]
fn content_moved_out_of_a_table_takes_linear_time() {
    let page = |n: usize| "<table>".to_string() + &"<i>y</i>".repeat(n);
    let time = |n: usize| {
        let html = page(n);
        (0..3)
            .map(|_| {
                let started = Instant::now();
                assert_eq!(parse(html.as_bytes(), false, Limits::default()).nodes.len(), 2 * n + 5);
                started.elapsed()
            })
            .min()
            .unwrap()
    };
    // Eight times the elements: about eight times the time.
    let (small, large) = (time(10_000), time(80_000));
    assert!(large < small * 30 + Duration::from_millis(50), "{small:?} {large:?}");
}
