# dev-notes

Tool reference and measured findings, split out of `CLAUDE.md` (which was 2158
lines and loaded into every session). CLAUDE.md keeps the rules and a one-line
hook per finding; the detail — *why* a number is what it is, and which
experiments were already run and failed — lives here.

Every command, here and in the tools' own headers, assumes the project root as cwd
and `$G` as the Godot 4.8 executable (`_console.exe` on Windows, so stdout reaches
the shell):

```bash
G="${GODOT:-../Godot_v4.6.1-stable_64/Godot_v4.8-stable_win64_console.exe}"
```

Numbers measured before 2026-12-22 were taken on Godot 4.6.1.

| File | Covers |
|---|---|
| [terrain.md](terrain.md) | Procedural generation harnesses, tileset atlas copy, scene baking |
| [vfx.md](vfx.md) | Rain shader, blob fire, off-screen fire aura |
| [journal.md](journal.md) | Field journal: page warp, calendar, known sets/shop, language gate |
| [tiles.md](tiles.md) | Tile ink measurement, fences |
| [ui.md](ui.md) | Screen-space chrome: the pause modal and its about/licence view |
| [ftue.md](ftue.md) | Opening day: start time, first-day fire grace, the tutorial strip |
| [visitors.md](visitors.md) | Visitor sheets, recolour, parties, routing behaviour |
| [vegetation.md](vegetation.md) | Regrowth/trample: one value per cell |
| [fauna.md](fauna.md) | Animals: root-motion sprite bake, MotionSheetWalker, habitat and abundance |
| [flora.md](flora.md) | Eight plant species, three ecosystems: placement rules, calibration, budget |
| [performance.md](performance.md) | Every profiler and benchmark, and what they found |
| [balance-sim.md](balance-sim.md) | Monte Carlo balance simulator |
| [sim-model.md](sim-model.md) | XMILE stock-and-flow model of the run: constants, fit, what it gets wrong; design proposals scored on loss (skill ÷ luck); the derived diagram and the reviewer's loop map |
| [voice.md](voice.md) | The coordinator's live mumble voice: voice_lab, the GDScript port, web playback |
| [cinematics.md](cinematics.md) | Offline socials/demo renders: dressed mountain, scripted shots, looping MP4 |
| [codebase-review.md](codebase-review.md) | 2026-12 review of the whole codebase: findings ranked in stages, what is done, what was decided |
| [web-engine.md](web-engine.md) | The size-stripped web export template: what is compiled out, rebuilding it |
| [interviews/](interviews/) | Conversaciones con habitantes de páramo: fuentes crudas y lecciones de diseño |

**Reading a finding:** anything marked MEASURED was really run. Findings that
say an idea was *rejected* are there to stop it being rebuilt — read those
before proposing the optimisation they describe.
