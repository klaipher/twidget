# How this twidget differs from Telegram's

Upstream: https://github.com/TelegramMessenger/twidget. Base: 4e91abb (telegram-macos 13.3's pin: the macOS
html5ever branch with js-sandbox-rust merged; it contains the Android line 4769d72, the macOS branch cc044e7 and
7249ce7), plus the core renderer fixes of Telegram's `bot-profile` line up to 21f54c1 (Telegram-Android 13.4.4's
pin; see below) and `android/rust` up to fc24c4eb (Telegram-Android 13.4.6's pin, merged 2026-12-26). Ours: branch `nanogram`, used by Nanogram for iOS, macOS and Android. History: [CHANGELOG.md](CHANGELOG.md).

### Frame clocks on NSScreen display links (macOS)
- What: one `FrameTicker` for the script and the renderer clocks in place of their `CVDisplayLink`s: a shared
  `NSScreen.displayLink` per screen on the main run loop, with a `DispatchSource` timer whenever the link does not
  deliver. 60 Hz idle, the display's rate while the user interacts, 30 Hz in Low Power Mode or when hot.
- Where: `apple/Sources/TwidgetFrameClock/` (target in `Package.swift`), `HTMLScript/HTMLScriptClock.swift`,
  `HTMLScriptEngine.swift` and `HTMLScript.swift` (`interactiveUntil`), `TwidgetRenderer/LiteHTMLWidgetRenderer.swift`
  (`WidgetFrameClock`, `isInteracting`, `noteActiveInput` in the input handlers). Tests: `FrameClockTests`.
- Why: `CVDisplayLink` is deprecated, wakes at the panel's full rate and keeps ProMotion there. The timer is there
  because a render server or a test may have no application or screen, and a clock that says it runs but never ticks
  freezes a widget whose draws wait for the tick (`rendersAtTick`).
- Upstream: no. A merge that brings upstream changes to `WidgetFrameClock` or the script clock keeps ours; new input
  handlers in the renderer call `noteActiveInput()`, never for a hover nothing listens to (`noteUserInput()` is not it).

### Swift 7 upcoming features
- What: six upcoming features on every Swift target and test, the clean diagnostic groups as errors (`Package.swift`);
  explicit `any` and `public import` in the sources.
- Upstream: no. A merge that brings upstream Swift code needs `any`, an import of every module whose members it uses
  and `public import` where the public API needs the module; a `public extension` of an imported type without it makes
  the members internal without a diagnostic. A new `nonisolated async` function that must leave the caller's actor is
  `@concurrent`.

### libc++ extensive checks in the C++ renderer
- What: `TwidgetLitehtml` and `LiteHTML` are compiled with `_LIBCPP_HARDENING_MODE_EXTENSIVE`.
- Where: `hardenedCxxSettings` in `Package.swift`.
- Why: they parse and lay out other people's markup; layout measured 0 to 0.4% more instructions.
- Upstream: no.

### Swift 6 and strict memory safety
- What: every Swift target in the Swift 6 language mode with strict memory safety as an error (`Package.swift`, tools
  6.2); `unsafe` marks, `Mutex` / `Atomic` state, `Span` readers in the canvas parser and HTML3D's geometry.
- Where: `apple/Sources/`, `Package.swift`.
- Upstream: no. A merge that brings upstream Swift changes has to keep them warning-free under these settings.

### Swift renderer (from the macOS app's branch)
- Since the merge of Telegram's 4e91abb this is Telegram's own code: the Swift renderer and its tests equal 4e91abb's
  (Telegram's originals of the commits this fork had ported, now with profile surfaces and agent control). What follows
  is kept for the record.
- What: text selection hosts can switch on, content safe areas, paint limits of widget-sandbox v0.6.0 (at most 16
  heavy boxes, 2 backdrop filters; `prefers-color-scheme` follows the chat theme in litehtml too), percentage image
  heights against an indefinite container, exact curve extrema for `transform-box: fill-box`. Tests: V030LayoutTests,
  CanvasSizingTests, WidgetSafeAreaTests, WidgetPaintPolicyTests, and the opt-in stress-kit runner.
- Where: `apple/Sources/TwidgetRenderer/`, `apple/Sources/LiteHTML/`, `litehtml/`, `core/src/renderer.cpp`, `apple/Tests/`.
- Upstream: no. The macOS grid and aspect-ratio fixes are not carried: the Android line already has its own. The canvas-size fix is carried in
  `litehtml/src/el_image.cpp`, written to work with Android's `core/src/renderer.cpp` fix (db9afca) too: a canvas with a
  width or height attribute uses them (default 300x150) and does not map them to CSS; one with neither attribute but a
  `tw-canvas:` source asks the container for the drawn size.

### Rust safety pass
- What: the html5ever parser ignores start tags below `max_depth` and searches siblings from the end (linear time),
  and checks integer overflow in release builds; `unsafe` lints at deny in
  `lh-html5-ffi`; `unwrap`/`expect`/`panic` denied outside tests in the crates that have none; the box blur uses checked
  chunks; an inline around many blocks moves its remaining children when it splits; fuzz targets.
- Where: `litehtml/html5/` (`core/src/sink.rs`, `ffi/`, `compat/lh_html5.h`, one accessor in the vendored `html5ever`
  tree builder), `rust/crates/filters`, `rust/crates/litehtml/src/render_item.rs` (`split_inlines`), the crates' `lib.rs`,
  `rust/fuzz/`.
- Upstream: no.

### Rust edition and C interface helpers (2026-12-30)
- What: `litehtml/html5` on edition 2024; `lh-html5-ffi` and the helper's C interface read the caller's bytes through
  one checked helper each.
- Where: `litehtml/html5/*/Cargo.toml`, `litehtml/html5/ffi/src/lib.rs`, `rust/crates/helper_ffi/src/lib.rs`, one
  pattern in the vendored `html5ever` tree builder.
- Upstream: yes, as is.

### gumbo limits (from the iOS app's fork)
- What: the bundled gumbo parses in linear time and bounded memory: limits for tree depth, attributes, nodes,
  formatting elements, total attributes and bytes; tree freed without recursion; two tokenizer and tag-name fixes.
- Where: `litehtml/src/gumbo/`, `litehtml/gumbo-include/`.
- Also: `consume_named_ref` in `char_ref.c` checks the input's length in every branch. Edited in the generated file;
  `char_ref.rl` is not carried here.
- Upstream: no. Telegram's 6f41081 (stop at 400 open elements, and once clones pass the input's length plus 1 MiB,
  setting `GumboOutput::truncated`) is carried as two options, `max_open_elements` and `max_cloned_bytes_over_input`,
  off in `kGumboDefaultOptions` (iOS WidgetRuntime's parser and the iOS repo's GumboForkTests keep this fork's
  `max_tree_depth` 512, which ignores deeper start tags instead of stopping) and on for litehtml's own documents
  (`document_gumbo_options` in document.cpp: 400 and 1 MiB). gumbo stays the parser of iOS and Android and of the Mac
  with `TWIDGET_HTML_PARSER=gumbo`; the Mac's default is Telegram's html5ever (below).

### The iOS app's litehtml and Apple-layer edits (VENDOR.md edits 1 to 91)
- What: the Nanogram iOS app kept a litehtml fork whose 91 numbered edits (third-party/twidget/VENDOR.md there, base
  b5878f9) are carried here, on top of the Android line and the macOS branch. Where this branch already had the same
  feature (the Android line and the macOS branch implement many of them independently), this branch's version stays and
  the iOS copy is not carried. Provenance: each commit message names its edits; `git log` plus VENDOR.md there is the
  edit-by-edit record. The iOS history was squashed, so the work is grouped by area, not one commit per edit.
- Method: `git merge-file` of the iOS tree against the pristine b5878f9 copy and this branch, with the iOS app's pure
  deletions left out (it removed the macOS template-patching path, `restoreLocked` and similar; the shared code keeps
  them), then hand resolution of every overlap (about 110 regions) and a sweep of the merged text for the superseded edits.
- Carried (behaviour from the iOS app): 1-3, 5-7, 10-27, 29-30, 31.4-31.5 (and 31.3's `appearance`), 32.4, 38.1 (the
  `<use>` instance budget, on this branch's `<use>`), 39, 41-43, 51-54, 55 (shorthand table), 59-65, 68, 71,
  73-91, the exported SVG functions of 72 (`svg_path_bounds`, `svg_element_transform`) and 30.2 (`svg_computed_property`),
  the external DOM (`telegram_external.{h,cpp}`), the master CSS in C++ (`telegram_master_css.{h,cpp}`), the host
  profile hooks (`document_container`), `LHHostSupport.h`, and the iOS guards of the Apple layer.
- Not carried because this branch has the same feature: 4 (pre-existing), 8, 9, 28, 31.1-31.2, 32.1-32.3, 33, 34, 35,
  36, 37, 38.2, 40, 44, 45, 46, 48, 49, 50, 56, 57, 58, 66, 67, 69, 70, 72 (the fill-box painter). The iOS copies of
  these are dropped, not merged: where the two disagree the macOS and Android behaviour wins.
- Adapted, not copied:
  - `:lang()` and `:empty` (31.4, 31.5): the iOS rules replace this branch's (the patch-in-place matching needs
    `m_children_for_matching`). Behaviour change for macOS and Android: `:lang()` no longer falls back to the container's
    default language, `:empty` counts comments as content.
  - `document::apply_retag`: the iOS procedure keeps the name; the macOS template path's version is now
    `apply_template_retag`.
  - The colour scheme: both `media_features::dark_color_scheme` (macOS) and `color_scheme` (iOS) are read; the Apple
    container sets both. The iOS `prefers-color-scheme` table entry and case are dropped for this branch's.
  - Edit 19 (pseudo-element content caps, `el_pseudo_image`) and edit 21 (the style-byte budget for var() splices,
    `find_custom_property`, `charge_splice`) are re-expressed on this branch's content parser and its token budget
    (`max_var_substitution_tokens`), which stays as well: the stricter limit of the two applies.
  - Apple layer: the iOS image policy and `maxPixelBytes` are merged into this branch's `LoadImageFromData` (PNG row
    recovery, SVG aspect); `CreateFeatureFont` takes a `CTFontRef`, so iOS gets font features too; the box-shadow
    downsampling (65) uses `TWClipPath`.
  - SVG: the iOS `<use>` budget (`kMaxUseElements` 8,192 shared per document) is added to this branch's `draw_use`.
- Edit 47 (UAX #9 bidi) IS carried: `line_box::reorder_with_host_levels` asks `document_container::bidi_levels` for the
  embedding level of each unit (a word or an atomic inline, inline edges travelling with their content), applies rule L2 and
  lays the units again in visual order inside the extent the line was laid out in (a right to left line is mirrored first).
  The branch's own simplified reordering (`reorder_bidi_fallback`: a word is right to left by its first strong
  character) runs when the host answers false or with levels of another size AND opts in through
  `document_container::reorder_bidi_by_first_strong_character()` (macOS `LHContainer`, `core/`'s container for
  Android, web, Qt and Windows). Its default is false: without levels the line keeps its logical order, as upstream's
  hook says (iOS fork_test edit 47).
- NOT carried although the iOS app has it:
  - Edits 48, 49, 56 (calc): this branch's `css_units_calc` registry (nesting 16) replaces the iOS trees (64 nodes each,
    shared by an atomic count). The registry is shared by all documents of the process and holds at most 16,384 distinct
    expressions (raised from 4,096); after that new calc() declarations are dropped, those already interned keep
    working. The iOS trees were per length and could not fill up, so one widget that writes 16,384 distinct calc()
    values could still turn calc() off for widgets created later until the app restarts. Per-document ownership needs
    a reference count in `css_length` and a build to prove it; it is the follow-up if this limit is ever reached.
  - The `calc_node::live()`, `css_length::is_calc()` and `litehtml::calc_fonts()` test hooks of the iOS `fork_test.cpp`
    do not exist here (the calc tree is file-local), so the first edit 48 block of the iOS `fork_test.cpp` (the
    calc_node, is_calc, calc_value and calc_fonts checks) is dropped from the iOS repository, and the conformance and
    Twidget counts are rebaselined there. Its tabular-nums check reads the `tnum` feature of the font description.
- Stricter cap wins: edit 14 (component nesting 64), 15 (list caps), 10 (text pieces), 19, 21 (style bytes) and the
  gumbo limits are the iOS values, since this branch had none of them; where this branch has its own cap (the var()
  token budget 16,384, calc 16,384 expressions, `<use>` depth 8) both apply.
- Syntax check (2026-11-14, `clang -fsyntax-only` per translation unit, no app or package build): every file the iOS BUILD
  and Package.swift compile, including the host test `fork_test.cpp` of the iOS repository, now parses and type-checks clean for macOS (arm64, 13.0) and iOS (arm64, 15.0): the Apple layer
  (8 `.mm`, `core/lhx_sanitizer.cpp`), `litehtml/src` (65 `.cpp`), gumbo (11 `.c`), `twa_icons.cpp`, and the 9 LiteHTML test
  suites the iOS app shares (macOS: all 30). The Swift targets pass `swiftc -parse` on both SDKs. The merge had left: a
  stray `#import <Cocoa/Cocoa.h>` ahead of its guard in 5 Apple files, a duplicated `RoundedRectLength`, an unbalanced
  `#else` in the dashed-border code (iOS keeps edit 36's Blink metrics, macOS its `BorderDash`, each under
  `TARGET_OS_OSX`), `NSFont` and `NSValue` rect API unguarded for iOS, `document.cpp` with three pieces of the macOS
  version spliced into iOS functions and four macOS members and helpers dropped (`m_gumbo`, `m_track_nodes`,
  `m_node_elements`, `tree_neutral_change`, `table_part`, `restylable_in_place`), a missing include in `line_box.cpp` and a
  doubled declaration in `style.cpp`. Not run: any link, test or app build.

### litehtml merged with upstream Telegram-iOS 13.2 (base b5878f9)
- What: the litehtml of Telegram-iOS 13.2 (Telegram twidget b5878f9 plus its VENDOR edits) merged into this fork's litehtml
  (`git merge-file`, base b5878f9, then hand resolution), so iOS, macOS and Android share one litehtml again. Upstream's
  features win where both have one: `calc_node`, text-overflow, object-fit/position, individual transforms,
  `initial`/`unset`/`revert`, `tabular_nums`, word-spacing in space widths. The fork's features stay (see CHANGELOG).
- What moved: the asserted structs are upstream's, so extras live beside them: font features as a string through
  `document_container::create_font(descr, features, ...)` (iOS WidgetRuntime ignores it and keeps `tabular_nums`),
  stroke gradients through `draw_path_stroke_gradient`, group owners through `begin_group(owner)`.
- Known gaps: SVG text is measured by the fork's `svg_text_runs` (getBBox, getComputedTextLength) but painted by
  upstream's painter, so the two can differ for tspan dx/dy and text-anchor. `css_effects.cpp`'s string
  `has_viewport_units` has no caller now. tests/core_tests.cpp and tests/apple_tests.cpp were not run.
- Not run: any build, link or test; syntax checks only.

### litehtml merged with upstream Telegram-iOS 13.5 (base: Telegram-iOS 13.2's copy)
- What: Telegram-iOS 13.5's litehtml and Apple-layer edits (VENDOR.md edits 92 to 129, 200 to 208, and 63 widened)
  merged three-way into `litehtml/` and `apple/Sources/LiteHTML/{LHContainer.h,LHContainer.mm,LHHostSupport.h}`: OURS
  this fork, BASE Telegram-iOS 13.2's `third-party/twidget/LiteHTML` (the base of the 13.2 merge above), THEIRS 13.5's.
  `git merge-file --diff-algorithm=histogram` (myers left 10 false conflicts in `document.cpp`, histogram 1); the rest
  resolved by hand. Brought in: render-tree keeping for patches (edits 92 to 127: links and unlinks of single children,
  table rows and flex items, `::before`/`::after` kept or relinked, `read_kept_items`, `check_var_readers`), ASan poison
  of destroyed render items (128), the declaration cache's byte budget and uncached animation samples (129), the layout
  budget (202), list markers out of range as decimal (201), SVG path data ending at its first error (204), bolder/lighter
  on the root (205), the background tile-row cap (206), `LHHostContainer::purgeSharedCaches` (207) and the SVG raster
  clipped to the tile with at most 16 open transparency layers (208).
- Kept this fork's where both had one:
  - Edit 200 (a repeating gradient that cannot be drawn is its average colour): the fork's `repeat_color_points` guard
    (4,096 points, average over the stops as placed) stays; 13.5's second check and its `average_color` are not taken.
    13.5's test (`fork_test.cpp`, edit 200) passes on it.
  - Edit 203 (a value past 16,384 tokens after `var()` substitution is invalid): the fork's `var_budget`
    (`max_var_substitution_tokens` 16,384) stays, and so does its guaranteed-invalid value for a custom property whose
    `var()` does not resolve. 13.5's `substituted_tokens` count is not taken.
  - Edit 121 (what the session removed is not restyled): 13.5's filter is taken and the fork's earlier one (edit 21's
    fix, before `restyling` is computed) stays, so the replay decision does not count removed elements.
- Adapted:
  - Edit 202 and `core/`'s layout budget shared `m_layout_budget` and `set_layout_budget`: one counter now.
    `charge_layout()` counts each fresh box (`layouts_fresh()`, `layout_spent()`); past the budget it sets
    `layout_over_budget()` and `layout_exhausted()`. `layout_exhausted()` stays set (the core renderer's stop), and a
    later `render()` of an exhausted document lays out nothing and reports `layout_over_budget()` again; `spend_layout()`
    is gone. iOS WidgetRuntime stops the widget at the first over-budget layout, so it sees no difference.
  - `paint_only_property` is 13.5's wider set (background longhands, `accent-color`, the corners) for the external DOM's
    restyle; the macOS template path (`style_change_is_paint_only`) keeps the previous set as
    `template_paint_only_property`.
  - 13.5's `text_property` also lists `font-variant-numeric` and `font-feature-settings`: this fork's `font` shorthand
    resets `font-variant-numeric`, and both reach only the font. Without them a `font` change by a class replaced the
    render tree (13.5's `external_test.cpp` "font:italic bold 18px serif", 18 checks).
  - The declaration cache: 13.5's byte budget and `cache` flag, plus this fork's rule that a declaration holding a
    viewport unit is not cached.
- Checked: CMake build and `ctest` 8/8 on macOS; Telegram-iOS 13.5's eight `third-party/twidget/tests` host programs
  (smoke, fork, external, scheme, profile hooks, CSS nesting, CSS lists, pseudo nesting) built against this branch's
  `litehtml/` with the iOS BUILD's flags: all pass; `apple/Sources/LiteHTML/*.mm` syntax-checked for macOS and iOS. Not
  run: the iOS app's WidgetRuntime tests, the Mac app, Android.

### Collapsed table borders are a host choice
- What: `document_container::paint_collapsed_borders_over_cells()` (default false = upstream: cells paint their own
  borders). `apple/` LHContainer and `core/` return true and get the fork's CSS 2.1 §17.6.2.1 resolution with the
  borders painted after the cells. iOS WidgetRuntime keeps the default: its paint_visitor walk must see every draw
  inside a visited paint.
- Also: an unresolved `var()` unsets its declaration (upstream edit 57 again), and `dir=auto` yields to a declared
  `direction` (iOS WidgetRuntime declares the direction it resolves from its DOM).

### Merged with Telegram's 4e91abb (telegram-macos 13.3)
- What: Telegram's twidget 4e91abb (merge base 7249ce7, 298 commits) merged with a merge commit (f24c32f): the html5ever
  parser for the Mac (`litehtml/html5`, a Rust core without unsafe code and its vendored html5ever and markup5ever;
  `LiteHTMLParser.xcframework` built by `litehtml/html5/build-xcframework.sh`, not committed; `html5/compat/gumbo_html5.cpp`
  implements the gumbo calls litehtml makes), the Rust port and helper (`rust/`, not used by our apps), the core's wire,
  remote and renderer ends (`core/src/wire`, `remote`, `platform_end`, `renderer_end`, `text_widths`), about 60
  litehtml hardening commits by Telegram, the macOS Apple-layer decode hardening, and the macOS Swift renderer's own
  versions of the commits this fork had ported.
- Taken as Telegram has it: the Swift renderer and its tests; the macOS raster decode policy (magic bytes, 1024 px a
  side, a twidget icon PNG at 2x) and the sanitizer's raster-only data: image types on macOS; `LHIconPNGDataURL`;
  Package.swift (html5ever by default, `TWIDGET_HTML_PARSER=gumbo` for gumbo; hardened C/C++ flags); CMakeLists (new
  libraries and tests; `-ffp-contract=off`); the length clamp at 2^25 px (b13025c) for layout; the per-element `var()`
  token budget (1609ba3, on the fork's splice charges); the generated-content byte budget and eight generations a pass
  (a4d947b, 8ae9e40, beside the fork's caps); generated content is no sibling for the structural pseudo-classes and the
  + and ~ combinators (7661f1b; it replaces edit 120's rule that counted a ::before from its sheet's pass on); counters
  incremented once an element and looked up in place (4383064); selector places instead of addresses in paint and
  style-sharing keys (d50fee0; author sheets are sheet 1, and a selector `replace_selectors` swaps in takes the place of
  the one it replaces); one selector budget for operations outside a pass (609a946; a no-op while an edit-18 session is
  open); siblings charged to it (866f097); `:nth-*` in 64 bits; `:empty` rebuilds in the macOS template path (through
  the fork's scope bit 8); the style-sheet cache bound and case-insensitive `@media` (462bfff, 1823486); C-locale numbers
  (80b75c5, `c_locale.h`); the 1,000-track grid lists (88b4b0b); the table's padded-cell budget (7eb9cec); SVG arcs
  with non-finite angles (cce7caa); the `<use>` inheritance walk that leaves each host once (3abfc88, on the fork's
  `use_instances()`); deferred text widths (d533840, with the fork's word-spacing added on top).
- Kept this fork's where both had one: calc() is the fork's `calc_node` (Telegram's `calc_expression` rework and its
  128-node cap are not taken; the fork folds terms and caps a tree at 64 nodes, so `calc(10% + 1px x 200)` is a length
  here); CSS component nesting 64 (Telegram 128); the `<use>` budget of edit 38 (8,192 elements a document; Telegram's
  unit budget of 6f02c97 is not taken, but its rule that text inside an instance is not charged is); gradient look-ups
  by the document's id map; the declaration cache of edit 129 (Telegram's 512-byte key cap is not taken);
  text-overflow (Telegram's `apply_ellipsis` changes do not apply: the fork has upstream Telegram-iOS's ellipsis);
  object-position in `el_image::fitted`; the iOS image policy on iOS (4096 px, 16 Mpx, `maxPixelBytes`).
- Host choices (new `document_container` hooks, defaults are the fork's): `build_depth_limit()` (256; TwidgetCore and
  the macOS LHContainer answer Telegram's 128, `document::max_build_depth`, 7b0e021) and `matching_selectors_limit()`
  (0, none; TwidgetCore and the macOS LHContainer answer Telegram's 256, d47e5ad). iOS WidgetRuntime keeps 256 levels
  (`max_external_depth`) and no cap, which its tests rely on.
- Adapted: a transform or box-shadow length that reaches the 2^25 px clamp is unset like a non-finite one, and a transform
  whose origin or translation reaches it is drawn untransformed (`length_in_range`); `prefers-color-scheme` stays the
  fork's (Telegram's duplicate read only `dark_color_scheme`); a canvas asks the container for its size when its source is
  `tw-canvas:` (Telegram's rule) or when it has neither attribute but a source (iOS's `twcanvas:`); a word-spaced run's
  paint units are batched from the run's word-spacing (the fork's fonts carry none).
- Checked (2026-12-04, macOS host, no app build): CMake + ninja, `ctest` 13/18 (twidget_litehtml, css_keywords,
  paint_policy, local_paint_key, alpha_bounds, paint_exclusion_cache, paint_exclusion_rules, remote, ends, parity_core,
  parity_bench, apple, litehtml_core_foundation pass). Failing: twidget_wire, twidget_parity_corpus and
  twidget_parity_corpus_stub fail on Telegram's 4e91abb itself with the same widget-sandbox (a779a51; the recordings
  were made with widget-sandbox v0.6.5-42-g0170015, and wire's nothrow-new calibration); twidget_unchecked_casts
  (Telegram's new lint) flags 31 unchecked downcasts in the fork's iOS patch code (document.cpp 8,
  telegram_external.cpp 23), which predate the merge; twidget_core passes all but 11 of Telegram's checks: 8 by this
  fork's stricter caps (edit 15: 8 background layers, 32 colour stops, so the long-list gradient and 40-layer tiling
  checks cannot hold; calc_node folding) and 3 that a23d978 fails the same way (the 10,000 text-piece cap of edit 10
  cuts a `<style>` of 15,800 words and generated content of 20 `attr()`s, and an element whose class flips keeps ~1,000
  more text pieces a flip in the macOS/core template path until the cap). The iOS repo's eight litehtml host tests built
  with its BUILD flags: seven pass; external_test fails 6 checks of testACountedPrintWaitsForTheRun (edit 118), which
  expected the later counted items to be made again: with 4383064 a re-matched element no longer counts twice, so they
  keep their numbers and items (each case still equals a fresh build). The iOS repo's GumboForkTests and html5lib tests
  pass (1,747 cases, 31 expected failures). `cargo test` in `litehtml/html5`: 27 tests pass. Apple layer syntax-checked
  for macOS and iOS.

### Telegram-Android 13.4.4's core renderer fixes (Telegram's `bot-profile` line, 21f54c1)
- What: released Telegram-Android 13.4.4 pins Telegram's twidget 21f54c1, three commits on top of 7249ce7 (which this
  branch already has). Two are cherry-picked as Telegram has them (`-x`): d6eabf2, the bot's profile page in the core
  renderer (the host's `surface` and `deviceSafeArea` messages, `--tg-safe-area-inset-*`, `--tg-viewport-height`, no
  cap on a page's content safe area and no corners there, a page's height between its viewport and 4000 px), and
  3b6c9b1, a scripted layer keeps the overflow clip it moves under (Telegram's main has the same patch as 78145f8;
  3b6c9b1 is the one taken, as it sits on d6eabf2).
- Reconciled: 21f54c1 bounds a widget's image URLs to 1024 and 4 MiB of their bytes. This branch already had the same
  rule from db79e8d (Telegram's macOS line, 4096 URLs and 32 MiB): a URL past either bound is neither loaded nor kept,
  an `<img>` gets its error event, one violation reports it, and a canvas's `tw-canvas:` source is not counted. The
  fork's mechanism (canvas sources of sizes no longer held are also erased) stays, with Telegram's tighter numbers.
  Differences left: the violation text is the fork's ("image limit: N sources, M bytes"; Telegram's says "image limit:
  more than 1024 images or 4194304 bytes of their URLs"); both start with "image limit", which is what the tests read.
  The Rust port (`rust/crates/document`, not used by our apps) keeps 4096 and 32 MiB, as Telegram's own port does.
- Trade-off: a widget that names more than 1024 distinct image URLs over its life (a long gallery of different `data:`
  images, an `<img>` whose source a script changes to a new URL each time) shows broken images past the 1024th, where it
  showed up to 4096 before. This is Telegram's choice for its released Android app and is taken for safety.
- Tests: `tests/core_tests.cpp` has d6eabf2's profile-page checks and 3b6c9b1's clip check as Telegram has them, the
  fork's bound test with the new numbers (1024 of 1100 load; 4 of 5 one-megabyte URLs) and Telegram's 21f54c1 check (an
  `<img>` given 1500 new sources: 1024 reach the backend, 476 fail, one violation).
- Checked: the picks applied without conflicts; `clang++ -fsyntax-only` of the three changed C++ files. Not run yet:
  `core_tests`.

### Build and test steps still owed
- All: `core_tests` for the Telegram-Android 13.4.4 picks (profile page, scripted-layer clip, image bound).
- iOS: the combined iOS build, the 10 twidget/gumbo cc_tests, TwidgetRenderingTests, FidelityRenderTests, WidgetRuntime tests.
- macOS: the Mac app build; apple/Tests (V030LayoutTests, CanvasSizingTests, WidgetSafeAreaTests, WidgetPaintPolicyTests).
- Android: `ng check` with the widget corpus; `core/` tests; the CMake globs now compile `telegram_external.cpp` and
  `telegram_master_css.cpp` on every platform. After 4e91abb: `core/src/text_widths.cpp` must join the core sources.
- macOS after 4e91abb: `core-xprojects/litehtml-parser/build.sh` builds `LiteHTMLParser.xcframework` (Rust) now that
  Package.swift names it; the Mac app's widget tests with html5ever.

### Frame clock follows the host's display (macOS)
- What: `LiteHTMLWidgetRenderer.setHostDisplay(_:)`. The frame clock (CVDisplayLink) follows the window's screen, or, when the window has none (a render server parks it off-screen), the display the host reports. Before, an off-screen window left the clock on the main display, so on a mixed-refresh setup the renderer ticked at the wrong rate.
- Where: `apple/Sources/TwidgetRenderer/LiteHTMLWidgetRenderer.swift` (`resolveDisplay`, `setHostDisplay`, `screenChanged`). Tests: `HostDisplayTests`. `setHostDisplay` hops to the executor like the other public setters (`preparesOffscreen`, `keepsTilesWhileHidden`), so a detached executor does not race `screenChanged`/`startClock`. `screenChanged` now also runs `reportSize`, `placeSurfaces` and `setNeedsRender` in a render server (it used to return early without a screen); harmless, `reportSize` is deduplicated by key.
- Upstream: no (our addition; small hunks in a Telegram file, kept minimal). The clock itself is described under "Frame clocks on NSScreen display links".

### `string_id` has a fixed underlying type
- What: `enum string_id : int`. `_id()` returns values past the last enumerator for strings added at run time; without a fixed type, converting those to the enum is undefined behaviour.
- Where: `litehtml/include/litehtml/string_id.h`.
- Upstream: no (worth offering to litehtml).

## Remote SwiftPM dependency identity

The Apple manifest uses the supported branch requirement and matches each sandbox product to the repository name in HTTPS and SSH URLs. Local paths retain their explicit alias. Suitable for upstream. During sync check the default checkout, a remote branch and a renamed repository with SwiftPM dump-package.
