# Animal Blast

The game, in [Odin](https://odin-lang.org) and drawn with [sokol](https://github.com/floooh/sokol-odin), as a web page and as a
Windows program.

```
npm run dev                  build the web page and serve it, also to phones on the same Wi-Fi
npm run build                only build it, in odin/out/web
npm run desktop              build the Windows program and play
npm run watch                the dev loop: a change rebuilds and relaunches the desktop game.
                             `npm run watch -- debug` opens it with the debug menu
npm run watch-web            the dev loop for the web: a change rebuilds and refreshes open pages
npm run watch-hot            the hot-reload loop for the desktop: a change swaps the game library
                             in the running window. `npm run watch-hot -- debug` opens the menu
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

Esc pauses. On desktop builds R starts over, left and right change the level, and S opens the
scenario list at any time; inside the panel, S walks back to the menu. The browser keeps R and the
arrows for a chosen level. Animation speed lives in the debug menu.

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
| `clay_ui.odin` | The scenario list's clay bridge: layout, scrolling and drawing |
| `progress.odin` | Stars and the unfinished board |
| `bots/`, `balance/` | Players that measure how hard the levels are |
| `design/` | Scores what might make the levels fun |
| `scenarios.txt`, `rules/flags.odin` | Test boards and taps for the boosters not in the game yet |
| `sheet/` | Draws every visual into one image: `node odin/build.mjs sheet` |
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
- **Scenarios** (`scenarios.txt`): boards and taps for the boosters behind feature flags, run both through the rules and
  through the animated board, each ending at a recorded hash. See `Feature flags` below.
- **Bots** (`bots/`, `balance/`): stronger bots have to win more, and no level may be close to impossible.

## Feature flags

Boosters that are not in the game yet each sit behind a flag in [rules/flags.odin](rules/flags.odin), and with all of
them off the rules play exactly as recorded. The names, and where each booster comes from, are at the top of that file.

Turn them on:

```
ANIMAL_BLAST_FEATURES=storm,egg npm run desktop    the game, when it starts
node odin/build.mjs balance --feature storm,egg    the balancer, or --feature all
```

Each flag has a scenario in [scenarios.txt](scenarios.txt), which the tests run twice: through the rules alone, and
through the animated board. The debug menu plays them on the real board too: its *scenarios* button lists them — a row
watches the scenario's taps and says whether the board ended the way the scenario says, and *play* starts the current
level with that scenario's boosters on it, four times the moves and no progress kept, to get a feel for them. A
scenario is a board, a few taps, and the status and hash the taps must end at; the file explains its own drawing.
After changing a rule on purpose, the hashes go stale: the test says which hash is now right.

## Debug menu

`npm run desktop debug`, or `?debug` in the browser, adds a small button at the top left. It opens any level or seed, undoes
moves, watches or continues a replay code, plays the test scenarios from `scenarios.txt`, unlocks or erases the progress, and
changes the animation speed. It also shows
whether the game so far can be replayed exactly. Type or paste into its text field; in the browser, tapping it asks for the
text, so it works on phones too. The list of scenarios is laid out with [clay](https://github.com/nicbarker/clay), through
[clay_ui.odin](clay_ui.odin), so it scrolls on the wheel or on a drag, and is cut to its window.

## Different from the older version

- **Text** is drawn with simple strokes: capitals, digits and a few signs. Accents and translations need a real font.
- **Progress** is in `%LOCALAPPDATA%\Animal Blast`, or in the browser under `animal-blast-odin`. The browser takes over the
  older version's progress the first time, if it was played at the same address.
- **Screen readers** can't read it, because everything is drawn on one canvas.
- **Feel:** a tap while tiles still fall is played as soon as they land, blasts shake the board (and the phone), and moves left over
  after a win become rockets. That last part is only a show: it changes neither the stars nor the replay code. People who asked their
  system for less motion don't get the shaking, rockets or confetti.

## Hot reload on the desktop

`npm run watch-hot` builds the game as a shared library and runs a thin host (`odin/host`) that
owns the window: a change rebuilds the library and swaps it in the running window, carrying the
board and the menu state across, so UI changes show without a restart. The dev build compiles with
`-o:minimal` so the swap lands in a fraction of a second; the shipping builds stay `-o:speed`. The
sokol parts are built
once as their own dylib, which the host and the library share, so the one copy holds the window
state. Set up for the Mac for now; the web cannot do it, because a wasm module cannot swap itself.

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
