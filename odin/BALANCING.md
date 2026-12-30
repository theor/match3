# Balancing the levels

Bots play each level many times, using the same rules as the game. Their win rates show how hard the levels are compared with each other.

## Commands

```
node odin/build.mjs balance                                  greedy bot, all levels, 10,000 games each
node odin/build.mjs balance --mcts 300                       strongest bot, 500 games each, about a minute and a half
node odin/build.mjs balance 17 18 --mcts 300 --games 2000    only these levels, more games
node odin/build.mjs balance --target 75 17                   suggest the move limit for a 75% win rate
node odin/build.mjs balance --target 87-75 7 8 9             the target slides from the first level to the last
node odin/build.mjs balance --target 87-75 7 8 9 --apply     also write the limits to levels.txt
node odin/build.mjs balance --feature all                    measure with every new booster on, see rules/flags.odin
```

`--target` plays with `--mcts 300` unless told otherwise. It chooses the limit on half of the games and reports the win rate on the other half. Use at least 500 games: with 100, a suggestion can be off by 20 points.

Limits can also be changed by hand in [levels.txt](levels.txt). Either way, build the game again afterwards.

## The bots

None of them ever sees which tiles will really fall next.

| Bot | How it plays | Moves needed | Time per game |
|---|---|---|---|
| greedy (default) | clears the most goals right now | not measured here | under 1 ms |
| planner (`--smart`) | tries out each single tap with random refills | 14.9 | 35 ms |
| mcts (`--mcts N`) | explores series of taps with a search tree, N try-outs per move | N = 100: 13.7, N = 300: 12.4, N = 3000: 12.1 | 26, 86 and 764 ms |

Averages over levels 4, 6, 11, 14 and 17, on one thread. The runs had 300 to 800 games each, so small differences are noise. A lower N plays like a weaker player.

This was measured with the first version of the bots, written in Zig. The ones here play the same, but take about 15% longer. The mcts bot can choose differently between two moves that look equally good, because `ln` and `pow` round their last digit differently.

## Suggested limits, NOT applied

Measured on 2026-12-23, also with the Zig version: `--target 87-75 --games 1000 7 8 9 10 11 12 13 14 15 16 17 18`.

| Level | Current limit | Wins now | Target | Suggested limit | Wins at that limit |
|---|---|---|---|---|---|
| 7 Octagon | 17 | 96.2% | 87.0% | 15 | 87.4% |
| 8 Ring | 18 | 95.4% | 85.9% | 15 | 88.4% |
| 9 Hourglass | 20 | 96.4% | 84.8% | 17 | 87.8% |
| 10 Two islands | 20 | 92.1% | 83.7% | 18 | 84.8% |
| 11 Windows | 18 | 93.1% | 82.6% | 16 | 82.8% |
| 12 Heart | 22 | 94.0% | 81.5% | 19 | 83.2% |
| 13 Staircase | 17 | 91.2% | 80.5% | 16 | 88.8% |
| 14 Vault | 13 | 89.1% | 79.4% | 12 | 80.2% |
| 15 First frost | 8 | 87.1% | 78.3% | 8 | 86.4% |
| 16 Icicles | 18 | 88.5% | 77.2% | 16 | 74.8% |
| 17 Frozen lake | 21 | 92.5% | 76.1% | 18 | 82.4% |
| 18 Snowflake | 16 | 88.9% | 75.0% | 14 | 75.4% |

Heart has changed since: it now has two chicks instead of 25 cats, and 20 moves, so its row no longer applies.

**Why not applied:** the current limits were set for the same 87 to 75% slope, but with the weaker planner. The mcts bot probably plays better than most people, so these limits could feel unfair. Playtest with real people first, then choose.

## Before changing a limit

- A bot's win rate is not a person's win rate. It is good for comparing levels, not for predicting players.
- A new limit can break replay codes recorded on that level. Levels 1 to 6 have kept their limits so far for that reason.
- `node odin/build.mjs test` fails if the planner wins a level less than about 1 time in 5. That only catches mistakes.

## Booster value, measured 2026-12-30

`--feature NAME` plays the levels with one booster available, against the same
levels with none. Mean win rate over the 21 levels, greedy bot 1000 games each:

| feature  | mean delta | best level        |
|----------|-----------:|-------------------|
| base     |        —   |                   |
| blowtorch|      +0.2  | level 18, +6.3    |
| dynamite |      +0.6  | level 13, +6.9    |
| hourglass|      -0.9  | level 8, +0.0     |
| the rest |      +0.0  | —                 |

The rest sat at zero because nothing placed them: gift boxes and eggs only came
from & and + cells in a drawing, and no level has one, so the whole gift pool and
every merge stayed off the board. Blowtorch and dynamite, born from matches, win
points back on the ice and crate levels they were built for; hourglass measures
nothing here because the greedy bot will not spend a move on a tile that clears
nothing, and a human would.

Since then a group of 7 or 8 also leaves a gift box beside itself and a four that
touches no crates leaves an egg, both behind their flags. Measured again with the
mcts bot, 300 try-outs, 500 games each, mean win rate:

| feature        | mean   | delta |
|----------------|-------:|------:|
| base           |   95.1 |     — |
| gift           |   95.2 |  +0.0 |
| egg            |   94.7 |  -0.4 |
| all            |   94.3 |  -0.8 |

A gift box *replacing* the bomb of its group measured -4.1 here and -6.8 with the
greedy bot: a chance at the pool is worth less than a sure 3x3, and both bots
count an untapped box as dead weight. As a bonus beside the bomb it costs nothing
and opens the pool. The egg is neutral: a chick is free rescue progress where a
level wants rescues, and a column it cannot leave otherwise, so an egg only comes
from a four the crates do not reach.

What this says about value: blowtorch, dynamite and hourglass have niches the base
set does not cover (ice, crates, moves). The pool and the merges are reach problems,
not worth problems — their footprints differ from every base booster, and a gift box
now reaches a board from a match of seven or eight, but levels that want them felt
will still want & and + cells of their own when these flags ship.
