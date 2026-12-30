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

## The first twenty levels, balanced 2026-12-30

The set was regenerated to exactly twenty levels. The six tutorial levels and
the twelve most distinct of the later ones were kept; the three interchangeable
crate goals (Hourglass, Two islands, Windows) were dropped, and two new boards
were drawn: Diamond, a crate outline that breaks from both sides, and Pebbles,
lone crates that each need their own match. First rescue and Ledge got one more
chick each, to stretch their games towards the slope.

Levels 7 to 20 were tuned to the 87 to 75% slope with the mcts bot:
`node odin/build.mjs balance --target 87-75 7 8 9 10 11 12 13 14 15 16 17 18 19 20 --games 2000 --apply`.
Levels 1 to 6 keep their generous limits, so the first games stay winnable while
people learn, and their replay codes are untouched.

Measured after, `--mcts 300 --games 2000`, the win rate at the shipped limit:

| Level | Limit | Wins | Level | Limit | Wins |
|---|---|---|---|---|---|
| 1 First steps | 16 | 100.0% | 11 Staircase | 16 | 87.2% |
| 2 Crate floor | 18 | 100.0% | 12 Vault | 13 | 87.8% |
| 3 Five friends | 24 | 99.9% | 13 First frost | 8 | 87.1% |
| 4 Double floor | 24 | 99.8% | 14 Icicles | 17 | 83.7% |
| 5 Corners | 26 | 99.6% | 15 Frozen lake | 18 | 82.3% |
| 6 Triple floor | 28 | 99.9% | 16 Snowflake | 15 | 83.8% |
| 7 Octagon | 15 | 89.5% | 17 Heart | 13 | 79.8% |
| 8 Ring | 15 | 87.7% | 18 First rescue | 8 | 76.5% |
| 9 Diamond | 16 | 86.1% | 19 Ledge | 14 | 75.0% |
| 10 Pebbles | 14 | 86.7% | 20 Two valleys | 18 | 78.5% |

Two limits were set by hand afterwards, where the split-half choice of
`--target` could not reach the slope: First rescue at 8 moves, which won 76.5%
of the whole sample while the half-sample rule picked 9 (88.4%), and Ledge at
14, between the 66.5% it won at 13 and the 84.1% at 15.

The curve is not perfectly smooth. Staircase, Vault and First frost sit on a
plateau near 87%, and Two valleys (78.5%) ends easier than Ledge (75.0%). On
the chick and ice levels the bot's win rate jumps in steps, and no limit lands
exactly on the slope between them.

**What these limits mean for people.** The mcts bot plays better than most
people, so a limit it wins 87% of is harder for a person than the old
planner-calibrated limits were. The earlier table from 2026-12-23, with the
same slope but the planner's calibration, was left unapplied for this reason.
Playtest with real people before shipping, and loosen by a move or two where a
level bites.

## The next twenty levels, balanced 2026-12-30

Twenty more levels were drawn and added, continuing the campaign from 78.5%
down to the sixties. They explore ground the first twenty do not: tall narrow
boards (Spire, Chick tower), stacked and perched chicks (Stacked, Perch,
Sentinels, Starlight), chicks delayed by crates and ice (Sled run, Deep well),
crate walls and lattices (Walls, Checkers, Gateposts, Frame, Atrium), a solid
crate Pyramid, and ice fields with a chimney (Blizzard, Glacier, Frozen
garden, Hoarfrost).

Levels 21 to 40 were tuned to a 76 to 65% slope with the mcts bot:
`node odin/build.mjs balance --target 76-65 21 22 ... 40 --games 2000 --apply`.
Five limits were then dropped one move by hand, where the split-half rule left
them a few points easy: Spire 12, Pyramid 21, Frame 13, Stacked 10, Atrium 16.
Flock was redrawn twice: first it scored as a copy of Stacked, and the redraw
with a bunny goal needed twenty-six moves to win, so it lost the bunny and
kept six chained rescues over ice at 22 moves.

Measured after, `--mcts 300 --games 2000`, the win rate at the shipped limit:

| Level | Limit | Wins | Level | Limit | Wins |
|---|---|---|---|---|---|
| 21 Gateposts | 19 | 79.1% | 31 Hoarfrost | 18 | 71.0% |
| 22 Checkers | 19 | 77.7% | 32 Blizzard | 16 | 72.6% |
| 23 Spire | 12 | 72.1% | 33 Chick tower | 16 | 72.1% |
| 24 Walls | 15 | 78.5% | 34 Stacked | 10 | 65.0% |
| 25 Crossfire | 18 | 75.0% | 35 Perch | 12 | 72.3% |
| 26 Pyramid | 21 | 70.3% | 36 Sentinels | 14 | 71.7% |
| 27 Frame | 13 | 71.7% | 37 Flock | 22 | 65.4% |
| 28 Sled run | 19 | 74.0% | 38 Atrium | 16 | 67.3% |
| 29 Frozen garden | 19 | 77.8% | 39 Starlight | 17 | 66.5% |
| 30 Glacier | 16 | 74.2% | 40 Deep well | 22 | 69.4% |

The slope is not perfectly smooth: Walls, Frozen garden and Perch sit a few
points above their neighbours, because on chick and ice levels the win rate
jumps in steps and no limit lands exactly on the slope. The scorer rejects
none of the forty: no level is impossible, too short, too easy, dragged by one
goal, or a copy.

## Before changing a limit

- A bot's win rate is not a person's win rate. It is good for comparing levels, not for predicting players.
- A new limit can break replay codes recorded on that level. Levels 1 to 6 have kept their limits so far for that reason.
- `node odin/build.mjs test` fails if the planner wins a level less than about 1 time in 5. That only catches mistakes.

## Booster value, measured 2026-12-30

`--feature NAME` plays the levels with one booster available, against the same
levels with none. Mean win rate over the 21 levels of the set before the
regeneration below, greedy bot 1000 games each:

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
