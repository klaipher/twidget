# How this twidget differs from Telegram's

Upstream: https://github.com/TelegramMessenger/twidget. Base: 4769d72 (the Android line, on the reorganised layout).
Ours: branch `nanogram`, used by Nanogram for iOS, macOS and Android. History: [CHANGELOG.md](CHANGELOG.md).

### Swift renderer (from the macOS app's branch)
- What: text selection hosts can switch on, content safe areas, paint limits of widget-sandbox v0.6.0 (at most 16
  heavy boxes, 2 backdrop filters; `prefers-color-scheme` follows the chat theme in litehtml too), percentage image
  heights against an indefinite container, exact curve extrema for `transform-box: fill-box`. Tests: V030LayoutTests,
  CanvasSizingTests, WidgetSafeAreaTests, WidgetPaintPolicyTests, and the opt-in stress-kit runner.
- Where: `apple/Sources/TwidgetRenderer/`, `apple/Sources/LiteHTML/`, `litehtml/`, `core/src/renderer.cpp`, `apple/Tests/`.
- Upstream: no. The macOS grid and aspect-ratio fixes are not carried: the Android line already has its own. The canvas-size fix is carried in
  `litehtml/src/el_image.cpp`, written to work with Android's `core/src/renderer.cpp` fix (db9afca) too: a canvas with a
  width or height attribute uses them (default 300x150) and does not map them to CSS; one with neither attribute but a
  `tw-canvas:` source asks the container for the drawn size.

### gumbo limits (from the iOS app's fork)
- What: the bundled gumbo parses in linear time and bounded memory: limits for tree depth, attributes, nodes,
  formatting elements, total attributes and bytes; tree freed without recursion; two tokenizer and tag-name fixes.
- Where: `litehtml/src/gumbo/`, `litehtml/gumbo-include/`.
- Upstream: no.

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

### Build and test steps still owed
- iOS: the combined iOS build, the 10 twidget/gumbo cc_tests, TwidgetRenderingTests, FidelityRenderTests, WidgetRuntime tests.
- macOS: the Mac app build; apple/Tests (V030LayoutTests, CanvasSizingTests, WidgetSafeAreaTests, WidgetPaintPolicyTests).
- Android: `ng check` with the widget corpus; `core/` tests; the CMake globs now compile `telegram_external.cpp` and
  `telegram_master_css.cpp` on every platform.
