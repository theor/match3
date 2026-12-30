# Animal Blast

The game, in [Odin](https://odin-lang.org) and drawn with [sokol](https://github.com/floooh/sokol-odin), as a web page and as a
Windows program.

```
npm run dev                  build the web page and serve it, also to phones on the same Wi-Fi
npm run build                only build it, in odin/out/web
npm run desktop              build the Windows program and play
npm test                     see Tests
npm run balance              see BALANCING.md
npm run score                see LEVEL-DESIGN.md
```

`npm run desktop` can open something else than the level map:

```
npm run desktop 17 7         level 17, seed 7: the same board as ?level=17&seed=7 on the web
npm run desktop CODE         watch a replay code
npm run desktop debug        with the debug menu, see below
```
It needs Odin, plus Microsoft's C++ build tools for Windows or [Emscripten](https://emscripten.org) for the web.
[build.mjs](build.mjs) does all the work, and says where it looks for them. The first build downloads sokol.

Every push to `master` also builds the web page and puts it on GitHub Pages, see [pages.yml](../.github/workflows/pages.yml).

Esc pauses. After opening a chosen level, R starts over, left and right change the level, and S is slow motion.

## Files

| File | What it does |
|---|---|
| `rules/` | The rules, levels and replay codes |
| `main.odin` | Start, input, playing, watching, saving |
| `screens.odin` | Header, menus, level map |
| `board.odin` | Shows a board, animates each move, booster hints |
| `face.odin` | Blinks, poses and habits of the animals |
| `particles.odin` | Bits and sparkles |
| `shapes.odin` | Every shape and letter, built at the start |
| `draw.odin`, `shader.glsl` | Groups equal shapes, layers, light |
| `debug.odin` | The debug menu |
| `progress.odin` | Stars and the unfinished board |
| `bots/`, `balance/` | Players that measure how hard the levels are |
| `design/` | Scores what might make the levels fun |
| `platform_*.odin`, `web/` | What differs between Windows and the browser |

`shader.odin` is made from `shader.glsl` by [sokol-shdc](https://github.com/floooh/sokol-tools-bin). After a change, put
that program in `sokol-tools` in your home folder, or point `SHDC` to it, and run `node odin/build.mjs shader`.

The levels are in `levels.txt`.

The older version, in TypeScript with Three.js, is still in `src/` and runs with `npm run old`. Its rules were written in Zig.
That code is gone, so they can't change any more: `src/engine.wasm` is what is left of them.

## Tests

- **Rules** (`check/`): plays 3,600 random games and compares everything that happens with a recording, also as WebAssembly.
  The recording was made with the Zig engine. After changing a rule on purpose, raise `VERSION` in `rules/replay.odin`
  and run `node odin/build.mjs record`. Changing `levels.txt` doesn't affect it.
- **Game** (`game_test.odin`): plays whole games without a window, and checks that the animated board ends each move as
  the rules do. Also replays, saved progress and stars.
- **Bots** (`bots/`, `balance/`): stronger bots have to win more, and no level may be close to impossible.

## Debug menu

`npm run desktop debug`, or `?debug` in the browser, adds a small button at the top left. It opens any level or seed, undoes
moves, watches or continues a replay code, unlocks or erases the progress, and changes the animation speed. It also shows
whether the game so far can be replayed exactly. Type or paste into its text field; in the browser, tapping it asks for the
text, so it works on phones too.

## Different from the older version

- **Text** is drawn with simple strokes: capitals, digits and a few signs. Accents and translations need a real font.
- **Progress** is in `%LOCALAPPDATA%\Animal Blast`, or in the browser under `animal-blast-odin`. The browser takes over the
  older version's progress the first time, if it was played at the same address.
- **Screen readers** can't read it, because everything is drawn on one canvas.
- **Feel:** a tap while tiles still fall is played as soon as they land, blasts shake the board (and the phone), and moves left over
  after a win become rockets. That last part is only a show: it changes neither the stars nor the replay code. People who asked their
  system for less motion don't get the shaking, rockets or confetti.

## Mac

`build.mjs` only builds sokol for Windows, but [build_mac.sh](build_mac.sh) does the Mac: it builds the sokol parts the
game imports, with the Metal backend, then the game itself, into `out/animal-blast`.

```
sh build_mac.sh
./out/animal-blast
```

It needs Odin, where `build.mjs` looks for it, and the Xcode command line tools. Libraries already built are kept;
delete `sokol-odin` to build them again. The system's setting for less motion isn't read there yet.

## Not tried yet

- **Real phones.** Touch has only been simulated.
- **Browsers** other than Chromium ones, so not Safari or Firefox.
- **Linux.** Nothing here builds sokol for it yet, and the system's setting for less motion isn't read there either.
