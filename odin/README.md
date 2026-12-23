# Odin version

The whole game in [Odin](https://odin-lang.org), drawn with [sokol](https://github.com/floooh/sokol-odin), as a Windows
program and as a web page. It is going to replace the TypeScript game in `src/` and the Zig engine in `engine/`. It needs
nothing from them.

```
node odin/build.mjs run             build it and play
node odin/build.mjs run 17 7        level 17, seed 7: the same board as ?level=17&seed=7 on the web
node odin/build.mjs run CODE        watch a replay code, from either version
node odin/build.mjs run debug       with the debug menu, see below
node odin/build.mjs web             a web page, in odin/out/web. It needs a web server
node odin/build.mjs test            see Tests
node odin/build.mjs balance         see BALANCING.md
```

It needs Odin, plus Microsoft's C++ build tools for Windows or [Emscripten](https://emscripten.org) for the web.
`build.mjs` says where it looks for them. The first build downloads sokol.

Esc pauses. After opening a chosen level, R starts over, left and right change the level, and S is slow motion.

## Files

| File | What it does | Ported from |
|---|---|---|
| `rules/` | The rules, levels and replay codes | `engine/rules.zig`, `engine/levels.zig`, `src/rules.ts` |
| `main.odin` | Start, input, playing, watching, saving | `src/main.ts` |
| `screens.odin` | Header, menus, level map | `src/main.ts`, `src/map.ts`, the styles |
| `board.odin` | Shows a board, animates each move, booster hints | `src/view.ts`, `src/hints.ts` |
| `face.odin` | Blinks, poses and habits of the animals | `src/animals.ts` |
| `particles.odin` | Bits and sparkles | `src/particles.ts` |
| `shapes.odin` | Every shape and letter, built at the start | `src/meshes.ts`, `src/parts.ts`, `src/animals.ts`, `src/ice.ts` |
| `draw.odin`, `shader.glsl` | Groups equal shapes, layers, light | what Three.js did |
| `debug.odin` | The debug menu | `src/debug.ts` |
| `progress.odin` | Stars and the unfinished board | `src/progress.ts` |
| `bots/`, `balance/` | Players that measure how hard the levels are | `engine/bot.zig`, `engine/balance.zig` |
| `platform_*.odin`, `web/` | What differs between Windows and the browser | |

`shader.odin` is made from `shader.glsl` by [sokol-shdc](https://github.com/floooh/sokol-tools-bin). After a change, set
`SHDC` to that program and run `node odin/build.mjs shader`.

The levels are in `levels.txt`. The web game still has its own copy in `engine/`: a change to one doesn't reach the other.

## Tests

- **Rules** (`check/`): plays 3,600 random games and compares everything that happens with a recording, also as WebAssembly.
  The recording was made with the Zig engine. After changing a rule on purpose, raise `VERSION` in `rules/replay.odin`
  and run `node odin/build.mjs record`. Changing `levels.txt` doesn't affect it.
- **Game** (`game_test.odin`): plays whole games without a window, and checks that the animated board ends each move as
  the rules do. Also replays, saved progress and stars.

- **Bots** (`bots/`, `balance/`): stronger bots have to win more, and no level may be close to impossible.

## Debug menu

`run debug` on the desktop, or `?debug` in the browser, adds a small button at the top left. It opens any level or seed, undoes
moves, watches or continues a replay code, unlocks or erases the progress, and changes the animation speed. It also shows
whether the game so far can be replayed exactly. Type or paste into its text field; in the browser, tapping it asks for the
text, so it works on phones too.

## Different from the web game

- **Text** is drawn with simple strokes: capitals, digits and a few signs. Accents and translations need a real font.
- **Progress** is kept apart from the web game's: in `%LOCALAPPDATA%\Animal Blast`, or in the browser under
  `animal-blast-odin`.
- **Screen readers** can't read it, because everything is drawn on one canvas.

## Not tried yet

- **Real phones.** Touch has only been simulated.
- **Browsers** other than Chromium ones, so not Safari or Firefox.
- **Mac and Linux.** `build.mjs` only knows how to build sokol for Windows. The system's setting for less motion isn't
  read there either.
