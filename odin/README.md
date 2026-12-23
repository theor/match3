# Odin version

The whole game in [Odin](https://odin-lang.org), drawn with [sokol](https://github.com/floooh/sokol-odin), as a Windows
program and as a web page. It is going to replace the TypeScript game in `src/` and the Zig engine in `engine/`. Until
then both work, and share only the levels.

```
node odin/build.mjs run             build it and play
node odin/build.mjs run 17 7        level 17, seed 7: the same board as ?level=17&seed=7 on the web
node odin/build.mjs run CODE        watch a replay code, from either version
node odin/build.mjs web             a web page, in odin/out/web. It needs a web server
node odin/build.mjs test            see Tests
node odin/build.mjs balance         see Balancing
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
| `progress.odin` | Stars and the unfinished board | `src/progress.ts` |
| `bots/`, `balance/` | Players that measure how hard the levels are | `engine/bot.zig`, `engine/balance.zig` |
| `platform_*.odin`, `web/` | What differs between Windows and the browser | |

`shader.odin` is made from `shader.glsl` by [sokol-shdc](https://github.com/floooh/sokol-tools-bin). After a change, set
`SHDC` to that program and run `node odin/build.mjs shader`.

Levels are read from `engine/levels.txt`, so both versions always have the same ones. Everything else is a copy: a change
in `engine/` or `src/` has to be repeated here.

## Tests

- **Rules** (`check/`): plays thousands of random games on these rules and on `src/engine.wasm`, and compares the board and
  every event after each move. This is what finds a rules change that was only made on one side.
- **Game** (`game_test.odin`): plays whole games without a window, and checks that the animated board ends each move as
  the rules do. Also replays, saved progress and stars.

- **Bots** (`bots/`, `balance/`): stronger bots have to win more, and no level may be close to impossible.

## Balancing

Bots play each level many times. Their win rates show how hard the levels are compared with each other.

```
node odin/build.mjs balance                              greedy bot, all levels, 10,000 games each
node odin/build.mjs balance --mcts 300                   strongest bot, 500 games each, about a minute and a half
node odin/build.mjs balance 17 18 --mcts 300 --games 2000    only these levels, more games
node odin/build.mjs balance --target 87-75 7 8 9         suggest limits, sliding from 87% wins to 75%
node odin/build.mjs balance --target 87-75 7 8 9 --apply     also write them to engine/levels.txt
```

`--apply` also rebuilds the web game's engine, which needs Zig. The bots, the advice on choosing limits and the
suggestions measured so far are in [engine/BALANCING.md](../engine/BALANCING.md).

The greedy and planner bots play exactly like the Zig ones. The mcts bot is the same too, except that `ln` and `pow` round
their last digit differently here, which now and then decides between two moves that look equally good.

## Different from the web game

- **Text** is drawn with simple strokes: capitals, digits and a few signs. Accents and translations need a real font.
- **Progress** is kept apart from the web game's: in `%LOCALAPPDATA%\Animal Blast`, or in the browser under
  `animal-blast-odin`.
- **The debug menu** (`src/debug.ts`) is not ported.
- **Screen readers** can't read it, because everything is drawn on one canvas.

## Not tried yet

- **Phones**, and touch in general. The code is there, but only a mouse has been used.
- **Browsers** other than the one in the Claude app.
- **Mac and Linux.** `build.mjs` only knows how to build sokol for Windows. The system's setting for less motion isn't
  read there either.
