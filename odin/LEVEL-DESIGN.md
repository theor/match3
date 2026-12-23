# Scoring the levels

Bots play each level, and the way their games go is turned into scores for what might make it fun. This is the first part of a level design pipeline: a generator can only sift its own levels if the scores can be trusted.

**They have not been compared with anyone's opinion yet.** The five parts count equally only because nothing is known that says otherwise.

```
node odin/build.mjs score                      the levels in the game, about half a minute
node odin/build.mjs score --file my-levels.txt levels in another file, written as in levels.txt
node odin/build.mjs score --seed 1             other games, to see how much is luck
```

`--games N` and `--mcts N` change how many games the strong bot plays per level (200) and how well (300 try-outs per move). The simple bot plays ten times as many games.

## The scores

| Score | What is measured | 0 | 100 |
|---|---|---|---|
| skill | how many times as many moves the simple bot needs, which never plans ahead | 1x | 2.5x |
| tension | games that need within 2 moves of the fair limit | 0% | 50% |
| balance | the part of the game with only the last goal left | 60% | 10% |
| boosters | taps on touching boosters, per game | 0 | 4 |
| novelty | difference from the most similar level in the game: drawing, goals, number of animals | 0 | 0.5 |

The **fair limit** is the smallest one with which the strong bot wins 85% of its games. Tension uses it instead of the level's own limit, so that a generous limit doesn't make a level look dull.

## Flaws

An average hides a fatal flaw, so these levels are rejected whatever their total: often impossible to win, over in fewer than 6 moves, a limit with which the strong bot wins less than half of its games, a level that the simple bot nearly always wins, one goal that takes more than 60% of the game by itself, and copies.

## What to be careful with

- Totals differ by up to 6 points from one `--seed` to another, so levels that close together are equally good.
- Tension favours short levels: two moves are a bigger part of a short game.
- A level with a single goal always gets 100 for balance.
- The simple bot is bad at bringing chicks down, so levels with chicks always score high on skill.
- Bots aren't people. The scores compare levels, they don't predict what a player will feel.
