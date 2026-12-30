# Backlog

What is left to do. Check a task off when it is done.

## 1. Play the test scenarios from the debug menu — done

The scenarios in `odin/scenarios.txt` only run through `node odin/build.mjs test`:
once through the rules, once through the animated board. Nothing in the game can
show them. Let the debug menu start one: pick a scenario, watch its taps play on
the real board, and see whether the board ends the way the scenario says.

Why it is worth it:

- A scenario that fails becomes easy to look at, instead of a test name and a hash.
- The boosters that are not in the game yet (`odin/rules/flags.odin`) get their
  first look, because the scenarios already play them.

Where the pieces are:

- `odin/scenarios_test.odin` parses `scenarios.txt` and plays each scenario two
  ways. Reuse its parsing and its board checks instead of writing new ones.
- `odin/debug.odin` is the debug menu. Every action there starts a new game, so
  a scenario should do the same.