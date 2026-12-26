# Web engine template

The "Web" and "Web Profile" presets do not use Godot's stock web template. They
point `custom_template/release` at `res://engine/templates/web_nothreads_release.zip`,
a Godot build with every subsystem the game never reaches compiled
out. The zip is committed; `engine/.gdignore` keeps the editor from scanning it and
`engine/*` is in both presets' `exclude_filter`.

The committed zip is a Godot 4.8 build (2026-12-22). It has to match the editor:
`deploy.yml` stops if the version inside the wasm is not the editor's.

## Why

MEASURED 2026-10-08 on the live site, fresh profile, no service worker: a first
visit transferred 11.51 MB before the player did anything, and 9.57 MB of that
was `index.wasm`, the stock engine.

| first visit, before any input | engine (gzip) | pck (gzip) | total |
|---|---|---|---|
| stock template (live, measured) | 9.57 MB | 1.57 MB | 11.51 MB |
| stripped v1 (staging, measured) | 5.28 MB | 1.57 MB | 7.22 MB |
| stripped v2 (this note; local export, projected at Pages' gzip) | ≈4.45 MB | ≈1.25 MB | ≈5.8 MB |

v2's projection uses the local export's `gzip -6` sizes scaled by what Pages added
over `gzip -6` on v1 (+1.6% wasm, +0.2% pck). Confirm on staging.

## What is stripped (`engine/paramo_web.py`)

Checked before stripping: every engine class named in a `.tscn`, `.tres` or
runtime `.gd` (`scripts/tools/` excluded) is 2D canvas, core GUI, or one of the
modules kept below.

- `disable_3d`, physics 2D and 3D, navigation 2D and 3D, XR. Routing is
  `AStar2D` (core); nothing has a collision shape or a tile physics/navigation layer.
- `disable_advanced_gui` (MEASURED −487 KB gzip). Removes dialogs, `PopupMenu`,
  `OptionButton`, `RichTextLabel`, `Tree`, `TextEdit`... and `SubViewportContainer`,
  which the journal pages used to extend. They now extend `ViewportPanel`
  (`scripts/ui/viewport_panel.gd`), which reproduces the container for
  `stretch = false`: draw each SubViewport child's texture at its own size, render
  it only while visible, report its size as the minimum. Input forwarding is not
  reproduced; the journal never used it (pages are `mouse_filter = IGNORE` with
  `gui_disable_input` viewports, and `JournalShopInput` maps clicks itself). Read the
  `#ifndef ADVANCED_GUI_DISABLED` block in `scene/register_scene_types.cpp` before
  adding a control: a grep for the obvious widgets missed `SubViewportContainer`
  the first time.
- `deprecated=no` (MEASURED −98 KB gzip). Drops every binding Godot wraps in
  `#ifndef DISABLE_DEPRECATED`. Desktop and GUT still have them, so a deprecated
  call only fails on web, as a script parse error at load. The first build hit
  `Image.create()` in four shipped scripts (now `Image.create_empty()`).
  `engine/find_deprecated_uses.py <godot src> .` lists every shipped use of the
  283 deprecated bindings; run it after a Godot upgrade.
- `modules_enabled_by_default=no`, then back on: `gdscript`, `text_server_fb`,
  `tilemap` (`TileMapLayer`, `TileSet`), `noise` (`FastNoiseLite`), `webp` (every Lossless texture is stored as lossless
  WebP, plus the lossy bitácora photographs). Gone: FreeType, the advanced text
  server (ICU/HarfBuzz), svg, every image decoder except png/webp,
  ogg/vorbis/mp3/theora (all audio is QOA-compressed WAV, which is core), regex
  (tools only), networking, mbedtls, gltf and the 3D modules.
- No FreeType (MEASURED −233 KB gzip). The shipped fonts are bitmap bakes, see below.
- `brotli=no` (no WOFF2 fonts), `minizip=no` (the pck is loaded directly).
- `lto=full`. `optimize` stays at the web platform's own `size` (-Os): Godot's
  comment in `platform/web/detect.py` puts -Oz at ~100 KiB smaller for a runtime cost.

**Rejected: dropping `webp`.** −95 KB engine, but every lossless texture would have
to be re-stored as PNG and the pck grows by about as much.

**Known cost:** without svg the default theme's icons are empty. Every
player-facing control is styled by `paramo_theme.tres`; the only default-themed
controls are the `CheckButton`s in the debug overlay, which lose their toggle glyph
on web. Without FreeType, outlines on text cannot be drawn: `profile_web.gd`'s
overlay loses its outline.

## Photographs

Each one is a download. Trap pictures ship 384 wide and polaroid ones 192x192, as lossy WebP at
quality 0.6; `test_the_photographs_ship_small` fails on a larger one. MEASURED, all 24, against
the full-size bakes at 0.75: 498 to 246 KB (a trap picture 42 to 21 KB with its mipmaps, a plant's
12 to 6), and the web pck 1549 to 1296 KB gzipped, 2950 to 2698 KB raw.

| trap picture | KB for 7, no mipmaps | SSIM against the uncompressed 462, at 1024 px |
|---|---|---|
| 462, 0.75, method 2 (before) | 194 | 0.96 |
| 462, 0.6 | 148 | 0.95 |
| 416, 0.6 | 111 | 0.92 |
| **384, 0.6** | 97 | 0.90 |
| 352, 0.5 | 73 | 0.87, foliage smears on the monitor |

- `webp_compression/compression_method=6` (default 2) in `project.godot`: the slowest search for
  the same quality, 7% off a photograph, costs only import time. It applies to what is imported
  after the change, so a local cache keeps its old files; CI imports from nothing.
- The mipmaps are about 30% of a trap picture. They stay: the cards show it at a fraction
  of its size (what they look like without was not tried). Making them at load instead is the next lever.

## Fonts: bitmap bakes

`assets/fonts/bitmap/tiny5_8.res` and `fantastic_boogaloo_16.res` are what the theme
and the journal use; `workbench_16.res` sets the bitácora's species names, and
`tiny5_8_tight.tres` is a `FontVariation` over the Tiny5 bake (-1 row of spacing). `scripts/tools/bake_bitmap_fonts.gd` writes them from the TTFs:
every glyph the face has, rasterised once at the face's em, fixed-size with
integer-only scaling. Fixed-size fonts skip the display's oversampling, so the text
server never asks for a size that was not baked. The TTFs stay in the repo as the
source and are dropped from the export (`assets/fonts/*.ttf`).

Consequences:
- A face is only legal at whole multiples of its baked size. Tiny5 always was (8 px
  em); FantasticBoogaloo, a true outline face, was legal at any size as a TTF and
  now only at 16, 32...
- No kerning. The web build never had any: its fallback text server reads only the
  legacy `kern` table, and neither face has one (Tiny5 kerns through GPOS).
- A glyph the face lacks draws as a missing glyph, as it did on web before (no
  system fonts there).

MEASURED: `scripts/tools/verify_bitmap_fonts.gd` draws every string in
`paramo.csv` (both locales) plus a glyph line with the TTF and with the bake, at
every size used, at 1× and under 4× oversampling: 1290 renders, 0 differing pixels.
It runs on the HarfBuzz text server, because the official editor binaries do not
include the fallback one. That is the stricter test: the rasters come from the same
FreeType, and HarfBuzz additionally applies the TTF's GPOS kerning and GSUB.

Re-run the bake after swapping a TTF or its import settings, then the verify tool.

## Rebuilding

Needed after a Godot upgrade (the template must match the editor version exactly)
or when a stripped feature is wanted back. A new engine class in a scene or a
script must be checked against the list above; if it lives in a disabled
subsystem the web build fails at load with "Cannot get class" or a script parse
error, while desktop runs fine.

```bash
# toolchain, once: emscripten pinned to Godot 4.8's CI (.github/workflows/web_builds.yml)
git clone --depth 1 --branch 4.8-stable https://github.com/godotengine/godot.git ../godot-4.8-src
git clone --depth 1 https://github.com/emscripten-core/emsdk.git ../emsdk
../emsdk/emsdk install 6.0.12 && ../emsdk/emsdk activate 6.0.12   # needs Python >= 3.10
source ../emsdk/emsdk_env.sh && pip install scons

engine/build_web_template.sh ../godot-4.8-src    # ~3 min on 24 threads, writes engine/templates/
python3 engine/find_deprecated_uses.py ../godot-4.8-src .
```

The web platform's `get_flags()` overrides `target` and `optimize` from a profile
file, so the script passes `platform`/`target` on the command line. The committed
build was made on Windows (Git Bash) with emscripten 6.0.12 from 4.8-stable
`6b1d9928d`, with SCons from uv:
`uv run --no-project --with scons bash engine/build_web_template.sh ../godot-4.8-src`.

**A Godot upgrade can move a core class into a module, and this profile turns every
module off.** `TileMapLayer` and `TileSet` were core in 4.6 and are the `tilemap` module
in 4.8. The first 4.8 build compiled and exported without a warning, and the game never
started. On an upgrade, compare the `modules/` folders of the two versions.

MEASURED 2026-12-22, 4.6.1 build to 4.8 build, `gzip -6`: wasm 4.40 to 4.28 MB (19.2 to
15.1 MB unpacked). In Chrome the shipped preset starts a run with no errors, and walking,
the journal's run spread and the pause menu work. The upgrade path below was rerun with
the 4.6.1 build as the installed one: it is served whole until its worker is replaced,
then 4.8 starts, with no failed load. The profiler gives the same shares as before
(ground layers 41% of the frame, their y-sort 15%). The bitácora was not opened.

Verify a rebuild in a browser, not just by exporting: the export succeeds with a
missing class. Serve the export, open the console, and expect no
"Cannot get class" / "Parse Error" lines before `RunController: run started`.

## What else ships less (2026-10-08)

- `scripts/tools/*` and the three test scenes are in `exclude_filter` (−295 KB
  pck gzip). The runtime scripts that lived there moved to `scripts/systems/`
  (`procedural_world`, `ground_layer_configurator`), `scripts/objects/`
  (`frailejon`) and `scripts/debug/` (`web_profile_boot`, `profile_web`).
  `tests/test_export_exclusions.gd` fails if shipped code reaches an excluded file
  through the resource graph from `main.tscn`, a path string, or a tool class_name.
- The music engine (255 KB) is no longer in the HTML head; `paramo-music.js` loads
  it, see "Music" below. The drum samples are lossless FLAC
  (`docs/music/samples/README.md`).

## Music: downloaded after the game, run on the first click

Browsers allow no sound before a click or a key, but downloading needs neither.
`title_intro.gd` calls `ParamoMusic.preload()` in its `_ready`: a script running means the
game is downloaded, and the map takes about 3 s more. The page then fetches the song, the
engine, the soundfonts and the drums into the browser's cache, one at a time at low priority,
and runs nothing. A click during the loading bar waits for that call.

MEASURED 2026-12-24 (local export at Pages' caching, headless Chrome, whole connection
throttled, click 1.5 s after the language screen; "all layers" is the arrangement sped up so
that every layer enters):

| | before | after |
|---|---|---|
| click to first note, 1.6 Mbit/s | 2.08 s | 0.12 s |
| click to first note, 12 Mbit/s | 0.63 s | 0.10 s |
| notes dropped while a sound loaded, all layers | 3 | 0 |
| game files complete, 1.6 Mbit/s | 30.3 s | 29.5 s |

A first visit is 5.73 MB, then 1.10 MB of music. Before, the same 1.10 MB came as the layers
entered, over about 3 minutes; now a visitor who leaves early has paid for it too.

What to fetch is the `// files:` line `sync_music.gd` writes into the published song, read off
its `sound("...").n(k)` calls and the engine's own soundfont table; it fails on a sound it
cannot place. The run above asked for the same 13 files with and without the list. Rejected:
running the engine early (840 KB of script while the map generates, for an audio context that
may not sound).

## Returning players: one build, never two

Changing the engine exposed a bug in Godot 4.6's generated service worker. It
caches `index.js` at install but `index.wasm` / `index.pck` only when a page it
controls fetches them later, and it checks that its cache is complete for the HTML
request alone. A player whose cache holds an old `index.js` and no wasm got new
HTML from the network, the old `index.js` from the cache and the new wasm from the
network, and the load died at the end of the progress bar with
`Aborted(Assertion failed: missing Wasm export: _emwebxr_on_input_event)`.
REPRODUCED locally (stock live build, then this branch's build, HTTP cache expired),
and seen on staging.

Two fixes, both needed:

- **`scripts/tools/patch_service_worker.gd`**, run by CI on every deploy. Install
  caches every file (`addAll` is all-or-nothing, so a worker version holds one
  complete build), the completeness check runs for every request, only OK
  responses are cached, and the offline page only answers navigations. That install
  asks with `cache: 'no-cache'`: without it, a player who came back within Pages'
  `max-age=600` of a deploy had the old files copied from the HTTP cache into the
  new version's cache and kept them until the deploy after. REPRODUCED and fixed
  2026-12-24 against a server that sends the same header. Every
  replacement must match exactly once or the deploy fails, so a Godot upgrade that
  changes the generated file cannot ship an unpatched worker. Local exports to
  `docs/` are not patched.
- **The stale-build guard**, inline in both presets' `head_include`. Workers already
  installed keep the old behaviour until replaced, and the HTML always comes from
  the network, so the guard always arrives. On `missing Wasm export` or a
  `LinkError` it unregisters this scope's worker, deletes the `Paramo-*` caches,
  revalidates `index.js` / `index.wasm` / `index.pck` (`cache: 'no-cache'`, bodies
  read so the HTTP cache keeps them) and reloads, once per tab session.

MEASURED with a logging server that sends Pages' `max-age=600`:

| case | result |
|---|---|
| first visit, patched worker | each file downloaded once; install revalidates the page's copies (measured before `no-cache`, when it reused them unasked) |
| second visit, HTTP cache cleared | js / wasm / pck all from the worker cache, 0 bytes from the server |
| old stock worker, deploy, revisit | one failed start, guard reload, game starts; extra cost one `index.js` (≈72 KB gzip) and two 304s |
| patched worker, deploy of a different engine, revisit | old build served whole and starts, new build downloaded once in the background; next visit runs the new build from cache |

**A lost graphics context** (driver reset, a sleeping laptop, too many tabs) cannot be
recovered: the engine shows an English alert and leaves a blank canvas. A listener in
both presets' `head_include` takes the event first and covers the page with a button,
in both languages, that reloads it. The run is lost either way.

Rejected: `skipWaiting()` in the new worker. It would take over mid-load, after the
page has its `index.js` and before the wasm arrives, which is this bug again.

## Phones: a notice, before the download

Every verb is a right-click, which a touchscreen does not send. The first script in both
presets' `head_include` sends a device with a touchscreen and no mouse or trackpad to
`docs/phone/`, a static page which `deploy.yml` copies beside the export: gameplay art to the
edges, one line of pitch, one button to send the link, in the phone's language with a switch.
Its loop is the `lake_night_portrait` shot ([cinematics](cinematics.md)). The test is `(any-pointer: coarse)` without `(any-pointer: fine)`, not the
user agent: an iPad with a trackpad can play, and iPads call themselves Macs. A touchscreen
laptop has both and gets the game, and so does a browser that cannot answer. `?play`, the page's
"try it here anyway" link, skips the test. `document.write('<plaintext hidden>')` after the
redirect turns the rest of the page into text, so the engine cannot start downloading while
the navigation is in flight. The phone page sends a device that fails the same test back to
the game, so a link shared from a phone works on a computer.

MEASURED 2026-12-25, exports before and after, headless Chrome: every exported file is
byte-identical except that one script in `index.html` and the service worker's build stamp; a
desktop makes the same requests in the same order and boots in 4.2 / 4.3 s. An emulated phone
fetches `index.js` and `index.png` (the preload scanner) but never the wasm or the pck.
Not checked: what real phones answer, above all ones with a stylus, which may report a fine
pointer and so get the game.

Rejected: an overlay on the canvas (the game still downloads behind it); a custom HTML shell
(a copy of Godot's to re-check on every upgrade).

## Not done, measured

- Brotli. Pages only gzips. Brotli-11 would take the engine to ≈2.95 MB and, with
  `script_export_mode=1` (uncompressed tokens, which gzip does not care about), the
  pck to ≈0.9 MB. Chrome/Edge cannot decompress brotli in the page
  (`DecompressionStream`), so on Pages it needs a ~98 KB wasm decoder and a custom
  shell, and the engine loses streaming compilation. Cloudflare Pages reportedly
  compresses at level 4 (≈4.6 MB for the v1 engine), which is worse.
- An extra `wasm-opt -Oz` pass: −130 KB gzip, ≈0 under brotli.
