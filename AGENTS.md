# AGENTS.md

Guidance for AI agents and new contributors working on OpenCent.

## What this is

OpenCent is a native reimplementation of the 1990 DOS game *Centurion: Defender of Rome*,
written in Zig. It is a close port of the original machine code: the game logic, its
arithmetic and even its quirks follow the original, so that a scripted game produces exactly
the same frames and audio as the reference. The program needs the original game files at run
time (`OVL0.OVL`, the `.DIR`/`.DAT` archives); they are **not** part of this repository.

- Never commit game files or save games (`*.OVL`, `*.CSV`, archives); `.gitignore` excludes them.
- Never write into a real game folder. The tests copy or link the files into a temporary folder.
- The maintainer commits and pushes; do not commit unless asked.

## Toolchain and commands

Zig **0.17** (the build file does not work with older versions). SDL2 for the windowed build
(Linux: pkg-config; Windows: `-Dsdl2=DIR`, see the header of `build.zig`).

```
zig build                    # opencent (SDL2) in zig-out/bin
zig build headless           # opencent-headless: no SDL, virtual time, scripted input (tests)
zig build check              # type-check every declaration, also code the game never calls
zig build run -- GAME_DIR [--skip-intro] [--load N]
zig build release            # stripped ReleaseFast builds for all targets in zig-out/release
python tests/regress.py zig-out/bin/opencent-headless GAME_DIR   # regression tests
```

Run `zig build check` after every change: Zig only analyses reachable code, so `check.zig`
references every module's declarations. Add new modules to the list in `src/check.zig`.

## Source map (`src/`)

| File | Contents |
|---|---|
| `main.zig` | entry point, command line, finds the game folder |
| `engine.zig` | the facade every game module imports as `E`: re-exports functions of the other modules, shared constants and small types (`Input`, `Dirs`, `MenuStyle`, `NavalResult`, `Text(N)`) |
| `globals.zig` | all global state: the DGROUP image `s_dg`, the game folder, the language, the game state (`GameState`) |
| `ds.zig` | DGROUP **addresses** (scalars, tables, strings, menus) and the record **structs** (`province_struct`, `legion_struct`, `fleet_struct`, `enemy_struct`, `commander_struct`) |
| `constants.zig` | the game's constant **values** (imported as `C`): counts, ids, ranks, limits, colours, the enums of record fields, and read-only tables extracted from the game data (`NEIGHBOURS`, `LOCATION_XY`, `RANK_THRESHOLDS`, the name tables ...) |
| `data.zig` | DGROUP access (`dsU8`/`dsW16`...), the game records (`get_province` ...), the initial state, loading and saving files, archives, LZSS, pictures |
| `save.zig` | the save game format: GameState <-> the original's 1780-byte save image |
| `text.zig`, `translations/` | translatable texts: `static.zig` (English, defines the ids), `dutch.zig` |
| `menu_texts.zig` | the title and item texts (ids) of every menu struct |
| `sys.zig` | OS services on the Zig std library (files, env, clock, allocator) |
| `gfx.zig` | 320x200x8 graphics, pictures, text rendering (UTF-8, composed accented letters) |
| `ui.zig` | mouse, input, menus, message boxes, save/load/new game, Game Control menu |
| `map.zig`, `screens.zig` | strategic map; province, Rome and province-list screens |
| `turn.zig` | End Turn: revolts, enemy armies, events, rank |
| `legions.zig`, `fleets.zig`, `nego.zig` | legion and fleet menus and moves; audiences with foreign leaders |
| `battle.zig`, `naval.zig`, `race.zig`, `gladiators.zig`, `games.zig` | the action parts (overlays 2-5) and the end summary |
| `intro.zig`, `music.zig` | intro and credits; AdLib driver + OPL2 synthesiser |
| `plat_sdl.zig`, `sdl.zig`, `plat_headless.zig` | platform layers; `build_options.headless` picks one |

## How the game state is organised

- **The game state** is `globals.GameState` (`globals.globals.game`): everything a save game
  holds (records, talents, rank, popularity, prestige, turns, difficulty, the gladiator school,
  the games requests, the end-summary counters ...). Modules use it through
  `const game = &@import("globals.zig").globals.game;` (`game.talents`, `game.difficulty[i]`).
  `data.get_province(p)`, `get_legion(i)`, `get_fleet(f)`, `get_enemy(e)`, `get_commander(c)`
  return **pointers** to the live records: change fields in place, never keep a copy across a
  call that may change the record.
- **Save games** (`save.zig`): `save.read` fills the GameState from a save image (a save file or
  the new game, `newgame.lzw`), `save.write` makes the image. Both use one description of the
  file layout (`layout`), in the original's order and byte format (1780 bytes, starting with
  "10A\0"). A save written by OpenCent must stay byte-identical to one from before a change.
- At start, `data.initialState` reads the original's initial state from DGROUP (its save blocks,
  listed in `ds.SAVE_TABLE`) with the same parser, plus the records a save leaves out: legion
  `C.GARRISON` (12, the Rome garrison), fleet `C.ARMY_AT_SEA` (6, an enemy army crossing the sea)
  and the big cats (gladiators 10-12). These keep their values across a load, as in the original.
- **DGROUP** (`globals.globals.s_dg`) is a 64 KB copy of the original's data segment, loaded
  from `OVL0.OVL` at start. Everything that is not saved still lives there at its original
  address: menu layouts, fonts, the state of the battles and the race, read and written with
  `E.dsU8/dsU16/dsS16/dsW8/dsW16` and the names in `ds.zig`. Never put saved state back into it.
- Packed structs map the original byte layout bit for bit; `legion_struct` is an `extern struct`
  because it holds the name as `[6]u8` (packed structs cannot hold arrays).
- Locations 0-26 are provinces, 27-36 seas (`C.FIRST_SEA`). Only provinces have a province
  record; check the location before calling `get_province`. `C.NONE` (0xFF) marks empty slots
  and "no legion/fleet/commander"; check before using such a value as an index.

## Texts and translation

- `text.get_fixed_string(.some_id)` returns a text in the current language
  (`globals.globals.language`). Ids are the field names of `translations/static.zig`'s `Text`
  struct, whose defaults are the original English texts.
- A translation is a `static.Text` value that sets the fields it translates; missing fields
  stay English and a wrong id is a compile error. To add a language: copy `dutch.zig`, add the
  language to `Language` in `globals.zig` and a line in `get_fixed_string`.
- No text is read from DGROUP: do not add `E.dsStr` calls for game texts.
- Tables of texts (tactics, answers of an audience, event texts, credits ...) are arrays of ids in
  `constants.zig` (`C.TACTIC_NAMES`, `C.OUR_LINES` ...); show one with
  `text.get_fixed_string(C.X[i])`, or `get_optional_string` for `?Id` tables (null = no text).
- Menu titles and items come from `menu_texts.zig` (ids per menu struct address). Texts made at
  run time (ship counts, training prices, tactics, flag ships, answers, save slots, the level
  menu's title) are set with `E.menuSetText(menu, item, text)` (`E.MENU_TITLE_TEXT` for the
  title). The menu structs in DGROUP keep the layout, hotkeys and flags only.
- File names (`"coloseum.cbm"`, the sprite sets, songs) are plain literals or string arrays in
  `constants.zig` (`C.SONGS`, `C.NAVAL_SHIP_SETS` ...) and must never be translated.
- The name tables (locations, leaders, legions, fleets, commanders, gladiators, ranks, status,
  morale, courage, difficulty, Roman numerals) are string arrays in `constants.zig`
  (`C.LOCATION_NAMES[loc]`, `C.COMMANDER_NAMES[c]` ...), not translated. The `name_pointer`
  fields of the commander and gladiator records are kept only for the save format.

## Faithfulness rules

- Comments name the original code and data: `root 0x09BA`, `ovl5 0xB15A`, `DS:0x634A`. Keep
  them when refactoring.
- The original's 16-bit arithmetic is reproduced on purpose (`@truncate`, `+%`, `u16of`,
  `u8of`, signed bytes via `@bitCast`) inside its formulas (losses, loyalty, movement, RNG,
  coordinates, addresses). Do not "simplify" it into wider or checked arithmetic; results
  would change.
- Totals kept in the game state saturate instead (`+|`, `-|`, `std.math.lossyCast`): talents,
  the end-summary counters, turns, province years, gladiator records. In the original they
  wrap (65535 talents + 1 = 0); OpenCent deliberately stops at the maximum or at 0. Normal play
  never reaches these limits, so the regression hashes are the same.
- Known bugs of the original are kept and commented ("the original ..."). Where it read past a
  table (the tribute total reads province 27), the code still reads the same DGROUP byte.
- Use wide types (`u32`/`i32`) for sums of record fields; `u8`/`u16`/`i8` arithmetic overflows
  and panics in safe builds.

## Testing

- `tests/regress.py` runs every scenario in `tests/scenarios.txt` with the headless build in a
  temporary folder and compares FNV hashes of all frames and all audio with
  `tests/expected.txt`. Options: `--only NAME...`, `--frames`, `--update` (only for intended
  changes to output).
- `setup` plays a new game and saves slot 9 (`8.CSV`); the other scenarios `--load 8`.
- Scenarios are deterministic (`CENT_SEED=1`). Input is scripted with `CENT_EVENTS`
  (`t:kNN` key, `t:cX,Y` click, `t:rX,Y` right click, `t:hN` hold direction bits),
  `CENT_EXIT_AT` ends the run, `CENT_SHOT=t1,t2` writes screenshots, `CENT_RUN=end_summary`
  starts a part directly. See the header of `plat_headless.zig`.
- Test a ReleaseSafe build (`zig build headless -Doptimize=ReleaseSafe`): it catches overflows
  and out-of-range indexes. Debug and ReleaseFast must give the same hashes.
- A refactoring must keep all hashes identical. The tests do not reach every code path (storms,
  revolts, retreats ...), so review such changes against the previous code as well.
- With the language set to Dutch the hashes differ; run the tests in English.

## Code conventions

- Functions camelCase, types PascalCase, constants and DGROUP addresses UPPER_CASE; module
  state uses an `s_` prefix, the record structs and their accessors use snake_case.
- Ids and indexes of records are `i32` (as the game stores them, cast with `@intCast`), record
  field offsets `u32`, array slots `usize`.
- Prefer enums and packed structs for discrete values (`C.ProvinceStatus`, `E.Dirs` ...);
  enums read from game data are non-exhaustive (`_`) so any byte stays valid.
- No libc in the headless build; use `sys.zig` and the Zig std library.
- Comments in plain English; keep the `//!` header of each file up to date.
