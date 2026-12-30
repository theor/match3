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

## The twenty levels, balanced 2026-12-30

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
