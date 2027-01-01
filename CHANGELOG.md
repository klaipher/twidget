# twidget (Nanogram fork) changelog

Branch `nanogram`. Base: Telegram's 4e91abb (telegram-macos 13.3; it contains the Android line 4769d72). Newest first.

## Unreleased

- **Frame clocks save energy** (2027-01-01, `0e3f07c9e`): the script clock (`HTMLScriptClock`) and the renderer clock
  (`WidgetFrameClock`) no longer use `CVDisplayLink`, which is deprecated, woke at the panel's full rate and could not
  let ProMotion slow down. Both use `FrameTicker` (new target `TwidgetFrameClock`): one `NSScreen` display link per
  screen on the main run loop, and a timer whenever the link does not deliver (no application or screen, the main thread
  has not made it yet, a sleeping display (one tick a second then), no tick for 250 ms). Rate: 60 (30 to 60) when idle, the display's full rate
  only while the user interacts and for 1 s after, 30 (24 to 30) in Low Power Mode or under serious thermal pressure.
  A hover counts only when the widget listens to the move. On a 120 Hz screen an animation nobody touches now runs at 60.
- 2027-01-01 (`2f37fa42b`). SwiftPM remote dependencies use the repository name and branch. Local WidgetSandbox checkouts keep their explicit name.

- 2026-12-31: Debug builds in Xcode no longer print a redefinition of libc++'s hardening mode; the modes stay as they were.
- **litehtml compiles without a warning in Xcode** (2026-12-31): an element's type is read through `dynamic_type` (a
  reference first, then `typeid`), two `strtol` results are converted explicitly, a lambda no longer captures a structured
  binding under C++17. No behaviour change.
- **Wrong-thread calls are checked in debug builds** (2026-12-30): `-disable-dynamic-actor-isolation` is gone from
  `Package.swift`. The renderer's headers compile under `-Wextra` and C++17. A theme font pattern that does not compile
  accepts nothing. Unsafe Rust is linted in tests too (36dbd1b).
- **Swift 7 upcoming features** (2026-12-30): the Swift targets and their tests turn on `ExistentialAny`,
  `InternalImportsByDefault`, `MemberImportVisibility`, `NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and
  `ImmutableWeakCaptures`; a new use of a deprecated call and six other clean diagnostic groups is an error, also a
  deprecated call in C and C++. Sources say `any` and `public import`; the public symbols are the same as before. The `CVDisplayLink` clocks say why they stay in `@diagnose`. The lab
  packages under `apple/` move to tools 6.2 with the same settings. `LiteHTMLLab` compiles again: its `threetest --png`
  takes the picture of its own window with ScreenCaptureKit, because `CGWindowListCreateImage` is gone on macOS 26.
- **Rust** (2026-12-30): the HTML parser workspace (`litehtml/html5`) is on edition 2024. Both C interfaces
  (`lh-html5-ffi`, the helper's) state why each unsafe block holds under lints, and read the caller's bytes through one
  checked helper each; the parser reads a length over `isize::MAX` as an empty page.
- **libc++ extensive checks in the C++ renderer** (2026-12-30): `Package.swift` builds `TwidgetLitehtml` and `LiteHTML` with `_LIBCPP_HARDENING_MODE_EXTENSIVE` (was fast).
- **Swift 6 and strict memory safety in every Swift target** (2026-12-30): `Package.swift` is tools 6.2; the Swift
  targets build in the Swift 6 language mode with strict memory safety as an error, the tests stay on Swift 5. NSLock
  state moved to `Mutex` / `Atomic`, the widget document view is `nonisolated` with main actor overrides, the canvas
  message parser and the pixel un-premultiply read through `Span`. Fixed on the way: a data race on a JS thread
  timer's cancelled flag, `NSView.bounds` read off the main thread by a detached view, and the magic move finish
  running on the main thread while the renderer lives on another executor. `LiteHTMLWidgetRenderer.init`,
  `menuClick(atWindowPoint:event:)` and `WidgetRendererEnvironment.presentMenu` are now declared main actor
  (`@preconcurrency`, so Swift 5 callers compile as before).
- **Magic move timers run on the renderer's executor** (2026-12-30): `MagicMoveStage.scheduleAfter` replaces the main
  queue timers, so with an executor other than the main thread the end of a move no longer races the next `play` or
  `cancel`. New test: `testTimersRunOnTheGivenExecutorAndOnlyForTheLatestPlay`.
- gumbo: the character reference reader checks the input's length in every branch. Same trees as before.
- `litehtml::string_id` has a fixed underlying type (`int`): ids of strings added at run time are past the enum's
  named values, which was undefined behaviour in C++ (UBSan: "not a valid value for type 'string_id'" in the selector
  parser). The enum keeps its size.
- **Rust safety pass (2026-12-30).**
  - The Mac's HTML parser (`litehtml/html5`): a start tag below `max_depth` is ignored (`truncated` is set), and parsing
    time stays linear in the size of a page. Text-only elements (`script`, `style`, `textarea`, `title` and the like)
    keep their text.
  - The same parser: siblings are searched from the end (same tree), and its release build checks integer overflow.
  - The same parser's C interface: `unsafe` lints at deny, one operation per block, safety docs, header notes on
    ownership, null and threads.
  - `rust/crates/litehtml`: an inline element around many block elements moves its remaining children at every block
    instead of taking and letting go each one (20,000 blocks with text between them: a third of the instructions; same
    render tree).
  - `rust/crates/filters`: the box blur walks checked chunks; same bytes, about half the instructions.
  - Crates whose code outside tests has no `unwrap`, `expect` or `panic` now deny them there.
  - New fuzz targets `rust/fuzz`: `page` (build, layout, paint and patch of a page) and `messages` (the renderer's JSON
    input).

- **Telegram's `android/rust` line merged up to fc24c4eb** (2026-12-26, r1226; Telegram-Android 13.4.6's pin, six
  commits, no conflicts). Only `rust/` changes: the bot's profile page in the Rust renderer, a scripted layer's overflow
  clip, filters that take their memory fallibly. The C++ and Swift renderers already carried their part (9b8ea51,
  c444545), so iOS and the Mac build the same code as before; Android 13.4.6 builds `rust/`.

- 2026-12-20, platform floor 26 (Nanogram owner decision): every Package.swift here declares 26 (macOS, and iOS where listed), the
  apps' own minimum, so SwiftPM test builds compile like the app.

- **Core renderer fixes from Telegram-Android 13.4.4** (its twidget pin is Telegram's 21f54c1 on branch `bot-profile`;
  NANOGRAM-CHANGES.md has the decisions):
  - The bot's profile page (9b8ea51, cherry-picked from d6eabf2): the core renderer reads the host's `surface` and
    `deviceSafeArea` messages. `--tg-safe-area-inset-*` carry the device's edges (always 0px in a bubble, any finite
    value of 0 or more on a profile page); on a page the content safe area has no cap on a side and no corners (a
    bubble keeps 0-64 and 0-200 px); a page sets `--tg-viewport-height` and reports a height of at least its viewport
    and at most 4000 px. The widget cannot set either layer or the viewport on the root, and the UA layer pads the
    body by the sum of both layers.
  - A scripted layer keeps the overflow clip it moves under (c444545, cherry-picked from 3b6c9b1; Telegram's main has
    the same patch as 78145f8): the clip was tested against the room after the clip had cut it, so a square-cornered
    `overflow: hidden` was dropped from every scripted layer and a column a script rolls in a one-line window showed
    whole.
  - A widget's images (3d18fd4, Telegram's 21f54c1 reconciled): the container keeps at most 1024 image URLs and 4 MiB
    of URL bytes over a widget's life (was 4096 and 32 MiB). The fork's mechanism from db79e8d stays, as it already
    did what 21f54c1 does: a URL past either bound is not loaded or kept, an `<img>` gets its error event, one
    violation reports it, and a canvas's own `tw-canvas:` source is not counted. `tests/core_tests.cpp`: the fork's
    bound test takes the new numbers and Telegram's own check from 21f54c1 is added.
  - Checked: both picks applied cleanly; `clang++ -fsyntax-only` of `core/src/css.cpp`, `core/src/renderer.cpp` and
    `tests/core_tests.cpp` (no new warnings). Not built or run yet: `core_tests`.

- **Telegram's twidget 4e91abb merged** (telegram-macos 13.3.0's pin; merge commit f24c32f on branch
  `merge/telegram-macos-133`; NANOGRAM-CHANGES.md has every decision):
  - Came in: the html5ever HTML parser for the Mac (`litehtml/html5`, Rust, built into `LiteHTMLParser.xcframework` by
    `litehtml/html5/build-xcframework.sh`; Package.swift uses it unless `TWIDGET_HTML_PARSER=gumbo`), the Rust port
    (`rust/`), the core's wire/remote/renderer ends and batched text widths (`core/src/text_widths.cpp` is now part of
    TwidgetCore), about 60 litehtml hardening commits (length clamp at 2^25 px, generated-content budget, per-element
    `var()` budget, selector budgets, 64-bit `:nth-*`, counters counted once, generated content no sibling, grid
    track and table cell caps, C-locale numbers, selector places in keys), the macOS image decode hardening and icon
    PNG data URLs, and Telegram's own Swift renderer (taken whole: it holds the originals of what this fork had ported).
  - Kept the fork's: gumbo and its limits for iOS and Android (Telegram's two new parser stops are gumbo options, on
    for litehtml's documents, off for iOS's parser), `calc_node`, CSS nesting 64, the `<use>` budget of edit 38, the
    declaration cache of edit 129, the list caps of edit 15, the iOS image policy, the external DOM's 256 levels, the
    layout budget (`set_layout_budget`, `layouts_fresh`, `layout_over_budget`) and the core renderer's stop
    (`layout_exhausted`).
  - Host choices: `document_container::build_depth_limit()` (256; TwidgetCore and the macOS LHContainer: 128) and
    `matching_selectors_limit()` (none; TwidgetCore and the macOS LHContainer: 256).
  - Fixes after the merge: `<use>` instances no longer charge white-space text (d1bd6d6); a word-spaced run's paint units
    are measured before layout (9f0b832); `selector_budget` yields to an open step session (c1545fd); the fork's
    `prefers-color-scheme` reads both scheme fields again (3e2a777); a transform or shadow length past the clamp is unset
    (117e97a); depth and matching-selector limits are host choices (6bf0c58).
  - Checked on the macOS host: ctest 13/18 (the 5 failures are explained in NANOGRAM-CHANGES.md: 3 fail on 4e91abb
    itself here, 1 is Telegram's new cast lint on 31 pre-existing fork sites, 1 is twidget_core with 11 of its checks
    against the fork's stricter caps or pre-existing behaviour); the iOS repo's eight litehtml host tests (7 pass,
    external_test 6 checks of edit 118's renumbering expectations) and its gumbo tests (pass); `cargo test` in
    `litehtml/html5` (pass). No app build.

- **litehtml merged with upstream Telegram-iOS 13.5** (base: 13.2's copy; NANOGRAM-CHANGES.md has the decisions): render-tree keeping for patches (edits 92 to 127), ASan poison of destroyed render items, a byte budget for the declaration cache, a per-layout box budget (one counter with `core/`'s), out-of-range list markers as decimal, the background tile-row cap, `purgeSharedCaches`, SVG rasters clipped to the tile. The fork's repeating-gradient and `var()` token guards stay. Telegram-iOS 13.5's eight litehtml host test programs pass on this branch; ctest 8/8.

- **Telegram's hostile-markup fixes merged** (Telegram twidget 3e25003 and 7249ce7; they were on `main` but not on this branch, so the iOS widget tests crashed or hung on widget-sandbox's newer attack pages): `font-weight: bolder`/`lighter` on the root is relative to 400 instead of reading a null parent (a crash; `attacks/render-root-font-weight-bolder.html`); SVG path data after a closepath that is no command, or not starting with a moveto, ends the path (it looped forever and ran out of memory; `attacks/render-svg-path-closepath.html`); core's CPU filter pass caps an infinite blur radius, draws no blur for NaN and clamps shadow offsets. The `<use>` fan-out cap upstream added (10,000 uses per pass) conflicted with the fork's own `<use>` (edit 38: 8 levels, 8,192 elements per paint, already bounded) and was not taken; the fork's stays. ctest 8/8.

- **Fixes for the iOS widget tests after the 13.2 merge** (iOS WidgetRuntime's first run against this fork; regression test `tests/litehtml_tests.cpp`, ctest `twidget_litehtml`):
  - Collapsed table borders are now opt-in: `document_container::paint_collapsed_borders_over_cells()` (default false, upstream's painting: each cell draws its own borders in its own paint, the table its own). `apple/` `LHContainer` and `core/` opt in and keep the fork's behaviour (conflict resolution, borders after the cells). The fork's table pass drew the borders outside any visited paint, so iOS WidgetRuntime's layer mirror saw stray draws, stopped every widget with a `border-collapse: collapse` table ("Widget core error", `render-internal`) and lost the cell borders of the rest.
  - An unresolved `var()` (no such property and no fallback, a cycle, bad syntax) makes the declaration unset again (Telegram edit 57): `subst_vars_` ignored `resolve_vars`'s result, so the tokens stayed, the declaration was dropped and an earlier one (`flex-grow:3; flex:var(--nope)`) stood.
  - `dir=auto` is a presentational hint: a `direction` declared for the element itself wins (iOS WidgetRuntime resolves dir=auto from its DOM and declares it through `[data-tg-dir]`), and the first-strong walk skips bdi, script, style, textarea and elements with a dir of their own, as HTML's auto directionality does.
  - The bidi fallback is opt-in: `document_container::reorder_bidi_by_first_strong_character()` (default false). Since the 13.2 merge `line_box::reorder_bidi` ran the fork's first-strong-character reordering for every host whose `bidi_levels` gave no levels, so with upstream's default hook a `direction: rtl` line of two inline-blocks came out mirrored (iOS `TwidgetForkTests` fork_test.cpp:358, "the default hook keeps the logical order"). Without levels the order is now logical, as upstream's; `apple/` `LHContainer` and `core/` opt in and keep the reordering they had before the merge; iOS WidgetRuntime answers `bidi_levels` itself and is unaffected. Regression test `testBidiFallbackFollowsTheHostsChoice`.
  - `apple/` `LHContainer::draw_box_shadow`: under `LH_EXACT_SHADOWS` a shadow whose raster the cache cannot hold (a turned or skewed CTM) was drawn through a second, differently laid out low-resolution raster (the fork's pre-edit-65 `|down` fallback) instead of at full resolution, so the "exact" reference of a turned shadow was itself approximate and 11 levels from the edit-65 raster at 3x (iOS `TwidgetRenderingTests` `testBlurredShadowsStayCloseToTheExactOnes`, limit 8; the same 11 before the merge). Without `LH_EXACT_SHADOWS` that fallback never drew (a blur past 24 device pixels takes the edit-65 branch and `DrawDownsampled` declines smaller ones), so it is removed and production output does not change; the turned shadow is now 2 levels from the exact one. The test is added to `apple/Tests` `ShadowRasterTests`.
  - A patch's style bytes equal a rebuild's again (edit 21): `document::commit_patch` no longer restyles an element the session matched again (the environment's reach, an attribute change) and then removed or moved, itself or with an ancestor. Its charges went back when it left the tree, but the restyle spliced its `var()`s again (the fork's `subst_vars` keeps a shorthand's `var()` tokens, so every compute splices them; out of the tree a `var()` takes its fallback) and those bytes stayed charged, held by nothing: iOS WidgetRuntime `testRandomEditsMatchARebuild` saw 16808 style bytes against a rebuild's 14520 after a reduced-motion change, two removals and a move (one detached `<button>`'s background, font, padding and border-radius fallbacks, 2288). Regression test `testAPatchKeepsTheStyleBytesOfAFreshBuild`.
  - The style-pass replay (edit 84) starts the text-piece cap's flag where a build's style pass starts it: set when the document's own text was cut by the parse or the caller's walk (recorded at finalize), not cleared. A commit that replayed a document whose own text was cut, with generated content making no piece, left `text_limited()` false while a fresh build has it true (iOS `TwidgetExternalTests` external_test.cpp:793, `.x::before{content:attr (title)}`, which 13.2's parser read as `attr(title)` and the fork's, as CSS does, does not). Regression test `testAReplayKeepsTheParsesTextCut`.
  - `apple/` `LHContainer::draw_borders`: the per-side polygons have four corners but were drawn as five points, the fifth (0, 0), so in a rounded ring with one side of another colour the right side's polygon reached over the top side (26d60e6). Seen on iOS (`LayerTreePainterTests`) and present on the Mac.

- **litehtml merged with upstream Telegram-iOS 13.2** (their litehtml = Telegram twidget b5878f9 plus its VENDOR edits), three-way: OURS = this fork, BASE = b5878f9, THEIRS = 13.2 (the first attempt used the wrong base and was discarded). The struct layouts the iOS WidgetRuntime asserts are upstream's again (`css_length` 16, `vector_path` 168, `filter_function` 64, `paint_group` 52, `font_description` 168 bytes); the fork's extra data moved to hooks and side tables. Checked with `clang -fsyntax-only` only (litehtml 66/66, WidgetRuntime 121/121, iOS host tests 140/143 with the 3 failures from generated headers missing in this checkout, apple/ 10/10 for macOS and iOS, apple/Tests 44/44, core 10/10, tests/core_tests.cpp parses); no build, link or test run.
  - Came in from 13.2: `calc_node` (calc trees, `calc_ref`), `text-overflow: ellipsis` (render-item ellipsis, `ellipsis_bytes`), `object-fit` and `object-position`, individual `translate`/`rotate`/`scale`, CSS `initial`/`unset`/`revert`, `@layer` origins, `tabular_nums` in `font_description`, word-spacing added to space widths by litehtml, start/end text-align against the block's direction, the SVG painter and `<use>` budget, and VENDOR edits 1 to 91 as upstream has them (they are in the merged files).
  - Fork features kept: collapsed table borders, the `grid` shorthand, `has_viewport_units`, `render_out_of_flow`, `same_resolved_layout_input`, `get_wrapping`/`set_word_break`, `compute_opacity`/`compute_transform` and `patch_inline_properties` (macOS inline-patch fast path; it also reads the individual transforms), `max_var_substitution_tokens`, the bidi fallback (`strong_direction`), `style::add_length_property`, the border-clip and render-tree-rebuild repairs, gumbo, Mac template patching, per-element layout origins for partial repaint, and repeating-gradient limits.
  - Changed or moved to hooks: font features. `font_description` keeps only `tabular_nums`; the merged `font-variant-numeric` and `font-feature-settings` list (`tnum=1,zero=1`, validated at parse time as before) is kept in `css_properties::get_font_features()` and reaches the host through the new `document_container::create_font(descr, features, doc, fm)` (the default forwards to the old three-argument one); `document::get_font` caches by `descr.hash() + ":ff=" + features`. SVG stroke gradients: `document_container::draw_path_stroke_gradient` and a `begin_group(owner)` overload carry what `vector_path` and `paint_group` no longer can. Fork `css_wide_keyword`, `ua_property` and the calc engine are replaced by upstream's `initial`/`unset`/`revert` and `calc_node`; the fork's own text-overflow code was removed in favour of upstream's.
  - Consumers: apple/ and core/ read `tabular_nums`/features instead of `descr.features`, pass word-spacing 0 (litehtml spaces already carry it), use `css_length::is_calc()`, `text_may_hold_viewport_unit`, `ellipsis_bytes()`/`ellipsis_hidden()` for text runs, and the stroke-gradient hook; neither implements `bidi_levels`, so both use litehtml's fallback reordering.
  - Review fixes after the merge: bidi reordered twice per line; RTL alignment flipped twice; repeating-gradient guard (zero or tiny period hung) restored; the fallback reordering skipped `direction: rtl` lines (now mirrors across the line's own extent); `quotes` is a raw declaration again; `element::mark_layout_dirty` records the layout origin again; text runs after an ellipsis report no text; dead text-overflow, `m_layered` and `get_transform_fill_box` code and two `#if 0` merge artefacts removed.
  - word-spacing on preserved and no-break spaces (core): upstream widens only collapsible spaces, so under `white-space: pre`/`pre-wrap` and at U+00A0 inside a word the core renderer lost word-spacing (tests/core_tests.cpp "word-spacing widens each space as it paints"). New opt-in hooks `document_container::word_spacing_on_every_separator()` (default false) and `draw_spaced_text(..., word_spacing)` (default forwards to `draw_text`): when the host opts in, `el_text` widens every U+0020/U+00A0 in layout and hands the run's word-spacing at paint, and core's renderer splits the run at those spaces as before the merge. Hosts that do not opt in (iOS WidgetRuntime, apple/) keep upstream's behaviour; no struct changed.

- **SwiftPM**: `litehtml/no-public-headers/` now exists (with a README). Xcode 27's package resolver rejects a `publicHeadersPath` that is missing, which stopped the macOS app from resolving packages.

- Restore `style::add_length_property` (litehtml/src/style.cpp): the Apple-layer merge dropped its definition while the header and 11 callers kept it, so the Android link failed with an undefined symbol (first combined build, 2026-11-14). Every other litehtml definition matches the last working copy 653c029.
- Apple layer and litehtml (repair): dotted and dashed side borders clip to the side on iOS as well (the clip had moved under the macOS-only branch), and `document::apply_template_values` and `update_structure` rebuild the render tree again when the patch cannot keep it (the merge had dropped the macOS tail of `restyle_after_patch`; the iOS `commit_patch` path is unchanged).
- Apple layer and litehtml: the merge of the iOS app's edits now compiles for iOS and macOS (syntax-checked per file): imports and guards of Cocoa, the iOS and macOS dash metrics for dashed borders, iOS spellings of the font and rect API, and the splices the merge left in `document.cpp`.
- litehtml: UAX #9 bidi through the host (`document_container::bidi_levels`, rule L2) when the host answers; the simplified first-strong-character reordering remains the fallback.
- litehtml: the calc() registry holds 16,384 distinct expressions per process (was 4,096).
- litehtml and the Apple layer: the Nanogram iOS app's edits (VENDOR.md edits 1 to 91 there) are carried, so one litehtml serves the iOS, macOS and Android apps: an external-DOM builder and the master CSS in C++, patches in place (text, attributes, structure, pseudo-classes, counters, environment, sheets, document element), a style-byte budget, caps on nesting, lists, text pieces and pseudo-element content, a `<use>` instance budget, `:lang()` and `:empty` per Blink, getComputedStyle lookups, host profile hooks, iOS image policy and no-network counters. Features this branch already had (the macOS and Android versions of fill-box, calc, CSS-wide keywords, object-fit, text-overflow, direction and bidi, colour-stop fix-up, dash metrics, grid-template and others) stay as they were. See NANOGRAM-CHANGES.md for what is and is not carried.
- litehtml: a `<canvas>` takes its intrinsic size from its width and height attributes (default 300x150) and they no longer become CSS sizes, so a responsive canvas keeps its aspect ratio in the Swift renderer; the core renderer's `tw-canvas:` path still works.
- gumbo: parsing is linear in the input and bounded in memory (13 limits and fixes).
- Swift renderer: widget-sandbox v0.6.0 paint limits, content safe areas, host-enabled text selection, percentage image
  heights, exact `fill-box` extrema; new layout, canvas, safe-area and paint-policy tests; opt-in stress-kit runner.
