# UI chrome

Notes on the screen-space UI that is not the journal. The journal's own pages,
and the title screen's language gate, are in [journal.md](journal.md).

## Pause modal — `scripts/tools/preview_pause_menu.gd`

Renders every view and widget state of `scenes/ui/pause_menu.tscn` in both
locales: `0_main_*` (the settings + info sections), `2_about_*` (author +
licence links), `9_credits_*` / `10_foot_*` (the photo credits, top and end), `11_none_*` (before any has been seen), `4_confirm_*` (the restart guard), `6_lang_*` (the language
dropdown, open) and `8_check_en` (the fullscreen checkbox ticked — the tool runs
windowed, so that one state is forced by hand).

```bash
... --script res://scripts/tools/preview_pause_menu.gd -- --out preview_out/pause
```

Needs a rendering context — do **not** pass `--headless`.

- **The panel does not grow to its content.** `Margin` is *anchored* to the panel
  rect rather than being a container child, so `Panel.custom_minimum_size` **is**
  the content box: a view taller than it is drawn outside the frame, silently.
  Only one view is visible at a time, so the **tallest** view sets the number —
  Main, at 133px of a 144px budget (184x164 panel, 10px margins), since the
  settings/info split overtook About. Adding a row to any view means
  re-running `test_locale_manager.gd`, which prints both the needed and the
  available height.
- **`_set_view` also swaps the header key** (`TITLE_KEYS`), so a new view needs
  an entry there or the title keeps the previous view's word.
- **Show it with `visible = true`, not `open()`, in a tool** — `open()` sets
  `get_tree().paused`, which stops the tool's own `_process`. And do it from
  `_process`, not `_initialize`: the scene's `_ready` runs after `_initialize`
  and sets `visible = false`.
- **The language row's value does not follow the locale.** It is literal text
  (the active language's own native name), refreshed by hand off
  `LocaleManager.locale_changed` — a tool that sets the locale through
  `TranslationServer` directly must call `_refresh_language_row()` itself.

### The widgets

Three of the modal's controls are hand-built rather than taken from Godot's
widget set, and each was rejected for a concrete reason:

- **Fullscreen is a checkbox**, so the row names the setting and the box carries
  its value. `CheckBox` would have needed its own check glyph drawn into the icon
  sheet and registered as a theme icon, and would still not carry the panel's
  frame. The box is instead `solid_surface` + `frame_border` at **10x10** — the
  frame's authored size, which is why it is not 8x8 — with a `solid_accent` fill
  inset 3px that is simply hidden when off. The fill is the **bright** accent
  (P12) on purpose: `solid_accent_soft` is the same tone as the frame, and at 4x4
  the two states were indistinguishable.
- **Language is a dropdown**, a Panel inside the modal rather than an
  `OptionButton`. That widget opens a `PopupMenu` — a separate `Window` with its
  own theme items (none of which `paramo_theme.tres` styles) that does not
  inherit this CanvasLayer's integer upscale. The list is built at runtime from
  `LocaleManager.SUPPORTED`, so a third locale needs no edit to the scene, and it
  is sized and placed from the row it drops out of **every time it opens** — the
  panel lays out on the frame after a view swap, so baked geometry is stale on
  first show.
- **A submenu's way back is the chevron anchored to the panel's top-left**, not a
  row inside the view: same place in every submenu, and it costs the view no
  height. `_set_view` derives its visibility (`v != View.MAIN`), so a view added
  later is escapable without touching that line. Esc still backs out too, and it
  now closes the dropdown first — the innermost thing open goes first.

**A Container resets a child's `rotation` (and `scale`) every layout pass.** The
dropdown's chevron is the back chevron turned 90°, and inside the `HBoxContainer`
it silently rendered unrotated. The fix is a plain `Control` wrapper that the
container sizes, with the rotated `TextureRect` anchored inside it.

### Hotkeys under the modal

`get_tree().paused` does not silence hotkeys. It silences most of them, because the SceneTree skips input on a node that cannot process — but every node that must stay alive under pause runs `PROCESS_MODE_ALWAYS`, and those keep hearing keys behind the modal. Two did: Space threw the journal open on top of the pause menu, and any key advanced an FTUE narrative line the player never read.

- **The test is `PauseMenu.is_blocking()`, not `get_tree().paused`.** The journal pauses the tree as well, and its own Space must still close it. The flag is a `static var` on `PauseMenu`, set in `open()`/`close()` and cleared in `_exit_tree()` — same shape and same per-process caveat as `TutorialGate`. The `_exit_tree` clear is what covers the desktop restart path, where `reload_current_scene()` frees the modal without closing it.
- **Something Esc closes takes it in `_input`.** `PauseMenu` is later in the tree than the placement controller, so in the unhandled pass it hears Esc first and opened over a placement it left standing. The journal, the album and the placement all take it earlier.
- **A gated handler returns without consuming the event.** The key belongs to the pause menu; swallowing it would eat Esc.
- **Any new `PROCESS_MODE_ALWAYS` node that reads input needs the guard** — pausable nodes get it for free. `test_pause_hotkeys.gd` pins both halves of that engine behaviour, so the assumption is checked rather than remembered.
- `DisplayManager`'s F11 is deliberately **not** gated: the modal has its own fullscreen row and polls the window mode every frame, so the two agree either way.

### The About view

It exists so the licences are reachable from inside the game: Paramo is MIT, but
the deployed build carries AGPL (Strudel) and MIT-with-required-notice (FluidR3)
works, and `THIRD-PARTY-NOTICES.md` is the document that says so. Three of
the buttons deep-link to the repo, `LICENSE` and `THIRD-PARTY-NOTICES.md` on `main`; the
fourth opens the photo credits.

- **`OS.shell_open` is the whole link mechanism, on both platforms.** On web it
  lands on `godot_js_os_shell_open`, i.e. `window.open(uri, "_blank")`. A browser
  may still refuse that as a popup, because Godot dispatches the button press
  from its own frame rather than from inside the DOM click handler — so the repo
  URL is **also printed as plain text** in the panel. Removing that label turns a
  blocked popup into a dead end.
- **The author line is half copy and half proper noun.** "by Tomás Correa · 2026"
  is a preposition that translates (`UI_ABOUT_BY` → "por") in front of a name that
  does not and is capitalised. The whole line cannot be one CSV row: the
  lowercase-chrome check in `test_localization.gd` scans the CSV and knows nothing
  about names. So the key holds the preposition, `PauseMenu.AUTHOR` holds the
  name, and `_refresh_author()` composes them — which costs the label its
  automatic re-translation, hence the `_notification` hook. The URL is literal for
  the simpler reason that an address has nothing to translate, and it still
  follows the lowercase convention.
- **Link targets are tested against the files in the repo**
  (`test_about_links_point_at_the_licence_documents`). Renaming `LICENSE` or
  `THIRD-PARTY-NOTICES.md` breaks the in-game links, and that test is what says so.

### The photo credits

A page of About (Back and Esc return there). It lists the photographs this run has shown, the
last first: a small preview, who took it, and links to the original and to the licence; the
line at the foot says they were changed. That is what CC BY 4.0 section 3(a)(1) asks for, and
3(a)(2) lets it be met "in any reasonable manner based on the medium", so nothing is printed on
the pictures. CC0 ones are listed too, by choice.

- **Only what has been seen**, because a list of everything would show the species still to be
  found. `SpeciesCodex.photo_shown` records it, from the journal's pages and the trap's
  monitor. What ships unseen is credited in `THIRD-PARTY-NOTICES.md`, one page up; 3(a)(2) names
  a link to such a list as a way to do it. A test fails on a species' photograph without a
  whole `PhotoCredit`, and on one that is not CC0 and not in the notices.
- **Any number of rows** (`PhotoCreditList`): four exist, and scrolling refills the one that
  left. MEASURED (desktop, `gl_compatibility`): 10 and 1000 photographs both take 38 nodes,
  2.3 MB of pictures and about 10 ms to open; a scroll step costs 0.01 ms, or 3 ms when a new
  picture comes in (worst 4.5).
- **No thumbnails in the build.** The preview is the shipped photograph, cut close round the
  animal (`preview_of`).
- **`PhotoData.file` is a path, not a texture**, so a photograph is loaded when something shows
  it and freed after. As `ext_resource`s all 24 were loaded with their species: 8.1 MB of video
  memory and 49 ms before the map, MEASURED on desktop, growing with every photograph added.
  The price is about 2 ms (3 to 6 for a trap's) each time one is first shown. `texture` reads the
  disk whenever nobody holds the picture, so keep it in a variable while you use it.
- `ScrollContainer` and `LinkButton` survive `disable_advanced_gui` (read in
  `register_scene_types.cpp`, 4.8). Both are dressed in `paramo_theme.tres`.
- A herbarium sheet is credited to the institution that holds it, a living plant to its
  photographer.

## The walk reticle — `UXOverlay.State.WALKING` (2026-09-12)

While the player walks to a clicked cell, the hover reticle (BaseX + Circle) stays PINNED on that cell and ignores the mouse; a new click re-pins, and arrival hands it back. Entry is `ClickToMoveController.path_dispatched` (user clicks only: walk-then-act approaches call `Player.follow_path` directly and lock the reticle on their target themselves). Exit is the new `Player.arrived`, which `GridWalker` fires once on the first idle frame after ANY end of a walk — path ran out, `stop()`, or an aborted step into a wall — so there is no separate "cancelled" path to forget. A `lock_at` (radial menu) or a build mode takes precedence and `unlock()` returns to WALKING rather than HOVER while the player is still moving. `hovered_cell` reads the destination for the duration, so a consumer that keys off it sees what the reticle shows. `tests/test_walk_reticle.gd` drives it on the tileset test map.
